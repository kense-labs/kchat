#!/usr/bin/env bash
# Install a verified application resource at build time. No runtime downloads.
set -euo pipefail
[[ $# == 1 && -n "$1" ]] || { echo "usage: stage-kasr.sh output-directory" >&2; exit 2; }
root=$(cd "$(dirname "$0")/../.." && pwd)
python3 -B - "$root" "$1" <<'PY'
import hashlib
import os
from pathlib import Path
import shutil
import sys
import tempfile

root, folder = map(Path, sys.argv[1:])
digest = '77e634e6b16298862169df056b9f279dc9d4fd13f982eccc4f690c86a35e1bdd'
source = os.environ.get('KCHAT_KASR_MODEL') or os.environ.get('KASR_MODEL')
destination = folder / 'zh.tzf'
options = [Path(source)] if source else [
    root / 'build/kasr/zh.tzf', root.parent / 'kchat-asr-lab/build/models/zh.tzf',
    destination,
]

def verified(path):
    if not path.is_file() or path.stat().st_size != 49852403:
        return False
    sha = hashlib.sha256()
    with path.open('rb') as model:
        for chunk in iter(lambda: model.read(1024 * 1024), b''):
            sha.update(chunk)
    return sha.hexdigest() == digest

model = next((path for path in options if verified(path)), None)
if model is None:
    sys.exit("Missing or invalid KASR weights. Set KCHAT_KASR_MODEL to the verified zh.tzf for this build.")
if not destination.is_symlink() and not (model == destination or verified(destination)):
    folder.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=folder) as tmp:
        staged = Path(tmp) / destination.name
        shutil.copyfile(model, staged)
        if not verified(staged):
            sys.exit("KASR resource changed during packaging")
        staged.chmod(0o644)
        staged.replace(destination)
if destination.is_symlink() or not verified(destination):
    sys.exit("Invalid packaged KASR resource")
print("KASR zh.tzf verified", digest)
PY
