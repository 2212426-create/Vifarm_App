from pathlib import Path
import re,json
root=Path(__file__).resolve().parents[1]
p=root/'apps/admin-web/src/components/auth-provider.tsx'
s=p.read_text(encoding='utf-8')
s="import { applicationApi } from '../lib/applicationApi';\n"+s
s=s.replace("export type AuthMode", "const allowLocalDemo = import.meta.env.DEV && import.meta.env.VITE_ENABLE_LOCAL_DEMO === 'true';\n\nexport type AuthMode")
s=s.replace('if (savedToken) {','if (allowLocalDemo && savedToken) {')
s=s.replace("let role: UserRole = 'user';", "const verified = await applicationApi<{ role: UserRole }>('/v1/admin/session');\n            let role: UserRole = verified.role;")
s=s.replace("role = userDoc.data().role || 'user';", "role = verified.role;")
s=s.replace("(role !== 'admin' && role !== 'moderator')", "!['admin', 'moderator', 'viewer'].includes(role)")
s=s.replace("['admin', 'moderator'].includes(account.role)", "['admin', 'moderator', 'viewer'].includes(account.role)")
s=s.replace("['admin', 'moderator'].includes(role)", "['admin', 'moderator', 'viewer'].includes(role)")
s=s.replace("const role = account?.role ?? 'user';", "const verified = await applicationApi<{ role: UserRole }>('/v1/admin/session');\n      const role = verified.role;")
s=s.replace('const res = await loginLocalDemo(username, password);', "if (!allowLocalDemo) throw new Error('Local demo is disabled in this build.');\n      const res = await loginLocalDemo(username, password);")
p.write_text(s,encoding='utf-8')
p=root/'apps/admin-web/src/App.tsx';s=p.read_text(encoding='utf-8')
s=s.replace('return <Users />;', "return user.role === 'admin' ? <Users /> : <Dashboard onNavigate={setCurrentTab} />;")
s=s.replace('return <Reports />;', "return ['admin', 'moderator'].includes(user.role) ? <Reports /> : <Dashboard onNavigate={setCurrentTab} />;")
p.write_text(s,encoding='utf-8')
p=root/'apps/admin-web/src/pages/Dashboard.tsx';s=p.read_text(encoding='utf-8')
s=re.sub(r'<svg className="absolute bottom-0 w-full h-full".*?</svg>', '', s, flags=re.S)
s=re.sub(r'\s*<Area type="monotone" name="resolvedReports"[^>]*/>', '', s)
p.write_text(s,encoding='utf-8')
p=root/'apps/mobile-flutter/lib/features/video_upload/layouts/video_description_screen.dart';s=p.read_text(encoding='utf-8')
s=s.replace("? [_productIdController.text.trim()]", "? _productIdController.text.split(',').map((id) => id.trim()).where((id) => id.isNotEmpty).toSet().toList()")
p.write_text(s,encoding='utf-8')
p=root/'services/application-api/test/emulator.cjs';s=p.read_text(encoding='utf-8')
s=s.replace("assert.equal(Object.keys(notifications).length, 1);", "assert.equal(Object.keys(notifications).filter(k => k === 'test_delivery').length, 1);\n      assert.ok(Object.values(notifications).some(n => n.action === 'order')); ")
p.write_text(s,encoding='utf-8')
p=root/'firebase/firestore.indexes.json';d=json.loads(p.read_text())
for fields in [[('status','ASCENDING'),('moderationStatus','ASCENDING'),('category','ASCENDING')],[('status','ASCENDING'),('moderationStatus','ASCENDING'),('searchPrefixes','CONTAINS'),('__name__','ASCENDING')]]:
    index={'collectionGroup':'products','queryScope':'COLLECTION','fields':[{'fieldPath':f,('arrayConfig' if v=='CONTAINS' else 'order'):v} for f,v in fields]}
    if index not in d['indexes']:d['indexes'].append(index)
p.write_text(json.dumps(d,indent=2)+'\n')
