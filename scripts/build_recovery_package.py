"""Create a review-only change bundle against the Downloads snapshot; never deploy."""
from pathlib import Path
import difflib
import hashlib
import json
import zipfile

root = Path(__file__).resolve().parents[1]
evidence = root / 'docs/recovery-evidence'
baseline = json.loads((evidence / 'baseline-manifest.json').read_text(encoding='utf8'))
include = ['firebase.json', 'package.json', '.gitignore', 'README.md', 'firebase', 'services/application-api',
           'firestore.rules', 'firestore.production-candidate.rules', 'firestore.indexes.json',
           'apps/mobile-flutter/firestore.rules', 'apps/mobile-flutter/firestore.production-candidate.rules', 'apps/mobile-flutter/firestore.indexes.json',
           'apps/mobile-flutter/lib', 'apps/mobile-flutter/firebase.json', 'apps/mobile-flutter/pubspec.lock',
           'apps/mobile-flutter/test', 'apps/mobile-flutter/config', 'apps/mobile-flutter/.run', 'apps/mobile-flutter/android/app/src/debug', 'apps/admin-web/src',
           'apps/admin-web/vite.config.ts', 'apps/admin-web/package.json', 'apps/admin-web/package-lock.json',
           'docs/VIFARM_DATABASE_AND_FUNCTIONAL_RECOVERY.md', 'docs/VIFARM_OUTLINE_ACCEPTANCE.md', 'docs/REPORT_UPDATE_FACTS.md', 'docs/application-recovery', 'scripts/run_recovery_checks.ps1', 'scripts/build_recovery_package.py', 'scripts/run_vifarm.ps1', 'scripts/start_vifarm_host.ps1', 'scripts/run_production_inventory.ps1', 'scripts/production_access_check.ps1', 'services/application-api/.env.example', 'apps/admin-web/.env.example']
excluded = {'node_modules', '.tooling', '.npm-cache', 'build', 'dist'}
files = set()
for name in include:
    path = root / name
    if path.is_file(): files.add(path)
    elif path.is_dir(): files.update(p for p in path.rglob('*') if p.is_file() and not excluded.intersection(p.relative_to(root).parts))
# Never ship local environment secrets alongside the review source.
files = {p for p in files if not (p.name.startswith('.env') and p.name != '.env.example')
         and p.suffix.lower() not in {'.pem', '.key', '.p12', '.pfx'}
         and p.name != 'application_default_credentials.json'}
changes = []
for path in sorted(files):
    name = path.relative_to(root).as_posix()
    sha = hashlib.sha256(path.read_bytes()).hexdigest()
    if baseline.get(str(path.relative_to(root))) != sha:
        changes.append({'path': name, 'sha256': sha, 'beforeSha256': baseline.get(str(path.relative_to(root)))})
with zipfile.ZipFile(evidence / 'source-before.zip') as snapshot:
    diff = []
    for entry in changes:
        name = entry['path']
        try: before = snapshot.read(name).decode('utf8-sig').splitlines(keepends=True)
        except KeyError: before = []
        except UnicodeDecodeError: continue
        try: after = (root / name).read_text(encoding='utf8-sig').splitlines(keepends=True)
        except UnicodeDecodeError: continue
        diff.extend(difflib.unified_diff(before, after, fromfile='before/' + name, tofile='after/' + name))
    (evidence / 'recovery.patch').write_text(''.join(diff), encoding='utf8')
manifest = {'status': 'BLOCKED_NOT_FOR_PRODUCTION_DEPLOYMENT', 'source': str(root),
            'baseline': 'Downloads snapshot source-before.zip; no D-drive source used',
            'canonicalConfig': 'firebase.json', 'changes': changes,
            'gate': 'Full analyzer/tests, production SDK integration, Android build, real account UI and live read-only verification required before approval'}
(evidence / 'change-manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf8')
with zipfile.ZipFile(evidence / 'VIFARM_NHOM32_REVIEW_ONLY.zip', 'w', zipfile.ZIP_DEFLATED) as bundle:
    for entry in changes: bundle.write(root / entry['path'], entry['path'])
    for name in ['change-manifest.json', 'recovery.patch', 'emulator-results.json', 'emulator-run.log', 'backend-unit.log', 'admin-build.log', 'admin-typecheck.log', 'flutter-analyze.log', 'flutter-analyze-lib.log', 'flutter-test.log', 'flutter-recovery-tests.log', 'flutter-feed-regression.log', 'flutter-build-web.log', 'flutter-build-android.log', 'android-gradle-offline.log', 'preservation-check.json', 'production-access-check.json', 'admin-sdk-install.json', 'admin-sdk-emulator-smoke.log']:
        path = evidence / name
        if path.exists(): bundle.write(path, 'evidence/' + name)
print(json.dumps({'changedFiles': len(changes), 'bundle': str(evidence / 'VIFARM_NHOM32_REVIEW_ONLY.zip'), 'status': manifest['status']}, ensure_ascii=False))
