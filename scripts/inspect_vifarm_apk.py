"""Read an actual local APK; never install, upload, extract, or edit it."""
import hashlib
import json
from pathlib import Path
import sys
import zipfile

root = Path(__file__).resolve().parent.parent
apk = Path(sys.argv[1]).resolve()
mode = sys.argv[2]
allowed_root = (root / 'apps/mobile-flutter/build/app/outputs/flutter-apk').resolve()
if mode not in ('debug', 'release') or not apk.is_relative_to(allowed_root) or not apk.is_file():
    raise SystemExit('Expected an existing app APK in the Flutter output directory')
forbidden_paths = ('.tooling/', '/fixtures/', '/integration_test/', '/.env', 'service_account', 'production-test-registry', 'chrome-acceptance')
markers = ('[TEST ViFarm]', '[VIFARM TEST]', 'ViFarm TEST', 'TEST ViFarm', 'VIFARM_TEST', 'vifarm_test_campaign_integration_a', 'vf_admin_pass_1', 'vf_viewer_pass_1')
registry_path = root / '.tooling/chrome-acceptance/clean-release-registered-paths.json'
registered_ids = {row['resource'].rsplit('/', 1)[-1] for row in json.loads(registry_path.read_text(encoding='utf-8'))}
markers += tuple(value for value in registered_ids if len(value) >= 18)
findings = []
with zipfile.ZipFile(apk) as archive:
    names = archive.namelist()
    for item in archive.infolist():
        if item.filename.startswith('/') or '..' in Path(item.filename).parts:
            findings.append({'entry': item.filename, 'issue': 'unsafe archive path'})
        if any(pattern in item.filename.lower() for pattern in forbidden_paths):
            findings.append({'entry': item.filename, 'issue': 'development/secret file'})
        if item.file_size > 250 * 1024 * 1024:
            raise SystemExit('Unexpected oversized archive member; inspection stopped')
        if item.is_dir() or item.filename.endswith(('NOTICES', 'NOTICES.Z')):
            continue
        data = archive.read(item)
        for marker in markers:
            if marker.encode() in data or marker.encode('utf-16-le') in data:
                findings.append({'entry': item.filename, 'marker': marker})
    has_manifest = 'AndroidManifest.xml' in names
    has_flutter = any('/libflutter.so' in n for n in names)
    has_app = any('/libapp.so' in n for n in names) if mode == 'release' else any('flutter_assets/kernel_blob.bin' in n for n in names)
with apk.open('rb') as stream:
    artifact_hash = hashlib.file_digest(stream, 'sha256').hexdigest()
result = {
    'status': 'APK_INSPECTED' if has_manifest and has_flutter and has_app and not findings else 'APK_REQUIRES_REVIEW',
    'path': str(apk), 'mode': mode, 'bytes': apk.stat().st_size,
    'sha256': artifact_hash,
    'entries': len(names), 'findings': findings, 'hasManifest': has_manifest,
    'hasFlutterEngine': has_flutter, 'hasApplication': has_app,
    'deliveryEligible': False,
    'limits': ['Build content inspection is not Android runtime acceptance',
               'Existing Gradle release configuration uses the debug signing identity; no production key was changed',
               'Release API requires a real HTTPS configuration; local debug transport is not production transport',
               'No claim that this APK is a final release deliverable'],
}
output = root / '.tooling/chrome-acceptance/android-apk-inspection.json'
output.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps(result, ensure_ascii=False))
if result['status'] != 'APK_INSPECTED':
    raise SystemExit(1)
