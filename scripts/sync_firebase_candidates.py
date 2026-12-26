"""Keep legacy candidate copies identical to canonical firebase/ files.
Default is read-only verification. Does not deploy, touch reference exports or data.
"""
import argparse
from pathlib import Path
root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument('--write', action='store_true')
args = parser.parse_args()
mapping = {
    'firebase/firestore.rules': ['firestore.rules', 'firestore.production-candidate.rules',
        'apps/mobile-flutter/firestore.rules', 'apps/mobile-flutter/firestore.production-candidate.rules'],
    'firebase/firestore.indexes.json': ['firestore.indexes.json', 'apps/mobile-flutter/firestore.indexes.json'],
}
different = []
for source, targets in mapping.items():
    content = (root / source).read_bytes()
    for target in targets:
        path = root / target
        if not path.exists() or path.read_bytes() != content:
            if args.write: path.write_bytes(content)
            else: different.append(target)
if different: raise SystemExit('Out of sync: ' + ', '.join(different))
print('Canonical Firebase candidates synchronized' if args.write else 'Canonical Firebase candidate copies match')
