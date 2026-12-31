"""Require the verified single-file model at the native host's exact asset path."""
import hashlib
from pathlib import Path
import sys
from zipfile import ZipFile

EXPECTED = "77e634e6b16298862169df056b9f279dc9d4fd13f982eccc4f690c86a35e1bdd"
ASSET = "kmobile/zh.tzf"
PATHS = {".ipa": "Payload/KChat.app/", ".apk": "assets/", ".aab": "base/assets/"}


def verify(stream):
    digest = hashlib.sha256()
    for chunk in iter(lambda: stream.read(1024 * 1024), b""):
        digest.update(chunk)
    if digest.hexdigest() != EXPECTED:
        raise SystemExit("Invalid bundled KASR weights")


def check(path):
    if path.suffix == ".app":
        with (path / ASSET).open("rb") as stream:
            verify(stream)
    else:
        member = PATHS[path.suffix] + ASSET
        with ZipFile(path) as package:
            if package.namelist().count(member) != 1:
                raise SystemExit(f"Expected exactly one {member} in {path}")
            with package.open(member) as stream:
                verify(stream)
    print("PASS bundled KASR", path.name, EXPECTED)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("usage: check-kasr.py file [file ...]")
    for arg in sys.argv[1:]:
        check(Path(arg))
