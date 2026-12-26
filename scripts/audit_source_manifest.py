"""Read-only source inventory; excludes secrets, dependencies and model/data artifacts.

This is a filesystem provenance record, never a substitute for a Git commit.
Writes only .tooling/report-audit/source-manifest.json in the official workspace.
"""
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCOPES = [
    'apps/mobile-flutter/lib', 'apps/mobile-flutter/test',
    'apps/admin-web/src', 'services/application-api',
    'services/video-fingerprint', 'services/recsys/src',
    'firebase', 'scripts',
]
EXCLUDED = {'node_modules', '.git', '.venv', '__pycache__', 'build', 'dist',
            'data', 'datasets', 'checkpoints', 'artifacts', 'logs',
            'coverage', '.dart_tool'}
EXTENSIONS = {'.dart', '.ts', '.tsx', '.cjs', '.py', '.ps1', '.rules', '.json'}


def main():
    records = []
    for scope in SCOPES:
        for path in sorted((ROOT / scope).rglob('*')):
            relative = path.relative_to(ROOT)
            if (not path.is_file() or set(relative.parts) & EXCLUDED
                    or path.suffix not in EXTENSIONS
                    or path.name.startswith('.env')
                    or any(s in path.name.lower() for s in
                           ['credential', 'secret', 'service-account', 'serviceaccount',
                            'adminsdk', 'application_default'])
                    or path.name.endswith('lock.json')):
                continue
            body = path.read_bytes()
            records.append({'path': relative.as_posix(), 'bytes': len(body),
                            'sha256': hashlib.sha256(body).hexdigest()})
    output = ROOT / '.tooling/report-audit/source-manifest.json'
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps({
        'recordedAtUtc': datetime.now(timezone.utc).isoformat(),
        'root': str(ROOT), 'gitPresent': (ROOT / '.git').exists(),
        'claim': 'Filesystem source inventory only; HEAD and uncommitted diff unknown',
        'files': records,
    }, indent=2) + '\n', encoding='utf-8')
    print(f'{len(records)} source files recorded; no source, model, report or production data modified.')


if __name__ == '__main__':
    main()
