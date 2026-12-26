"""Local serving transport only; no model fitting, Firebase or media requests."""
import concurrent.futures
import os
import threading
import time
import unittest
from unittest.mock import patch

from fastapi.testclient import TestClient
from src.api.app import create_app
from src.api.auth import ApiAuth
from src.api.firebase_bridge import _http_json


class MetadataEngine:
    def health(self):
        return {'status':'ok', 'models_available':['conalign']}
    def recommend(self, user_id, **kwargs):
        return [], 'conalign', False, None


class LocalServingTransport(unittest.TestCase):
    def test_adc_is_not_forwarded_to_an_untrusted_database_host(self):
        with patch.dict(os.environ,{'RECSYS_USE_ADC':'true'}), patch('src.api.firebase_bridge.RTDB_URL','https://unapproved.invalid/'):
            with self.assertRaises(ValueError):
                _http_json('https://unapproved.invalid/Notifications.json')

    def test_exact_cors_and_project_identity(self):
        with patch.dict(os.environ, {'RECSYS_ALLOWED_ORIGINS':'http://localhost:63686'}):
            client=TestClient(create_app(engine=MetadataEngine(),auth=ApiAuth('firebase',verify=lambda _: 'owner')))
        result=client.get('/health').json()
        self.assertEqual(result['service'],'vifarm-recsys-api')
        self.assertEqual(result['auth_mode'],'firebase')
        headers={'Origin':'http://localhost:63686','Access-Control-Request-Method':'POST',
                 'Access-Control-Request-Headers':'Authorization,Content-Type'}
        self.assertEqual(client.options('/api/v1/recommend',headers=headers).headers['access-control-allow-origin'],headers['Origin'])
        headers['Origin']='https://unapproved.invalid'
        self.assertNotIn('access-control-allow-origin',client.options('/api/v1/recommend',headers=headers).headers)

    def test_authenticated_identity_and_no_unauthenticated_interaction_write(self):
        client=TestClient(create_app(engine=MetadataEngine(),auth=ApiAuth('firebase',verify=lambda _: 'owner')))
        self.assertEqual(client.post('/api/v1/interaction',json={'user_id':'owner','video_id':'isolated'}).status_code,401)
        self.assertEqual(client.post('/api/v1/recommend',headers={'Authorization':'Bearer isolated'},
            json={'user_id':'other'}).status_code,403)
        result=client.post('/api/v1/recommend',headers={'Authorization':'Bearer isolated'},json={'user_id':'owner'})
        self.assertEqual(result.status_code,200)
        self.assertEqual(result.json()['user_id'],'owner')

    def test_initialization_is_shared_between_concurrent_health_requests(self):
        count=0
        lock=threading.Lock()
        def build():
            nonlocal count
            with lock: count+=1
            time.sleep(.03)
            return MetadataEngine()
        with patch('src.api.app.build_engine_from_env',side_effect=build):
            client=TestClient(create_app(auth=ApiAuth('firebase',verify=lambda _: 'owner')))
            with concurrent.futures.ThreadPoolExecutor(max_workers=3) as executor:
                codes=list(executor.map(lambda _:client.get('/health').status_code,range(3)))
        self.assertEqual(codes,[200,200,200])
        self.assertEqual(count,1)


if __name__=='__main__':
    unittest.main()
