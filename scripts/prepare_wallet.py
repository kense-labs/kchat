"""Fetch only the pinned browser distribution. Set KCHAT_ETHERS_ARCHIVE for offline builds."""
from pathlib import Path
import base64
import hashlib
import io
import os
import tarfile
import urllib.request

VERSION = "6.18.0"
DIGEST = "8h6PNqxNls7A0cUxA3hjJrAYj01L/BKYueh4GHHS2nFB1NeNuMkf+9pBNoNsE84i/Tf5xqHy9SMn66A08zmlrQ=="
out = Path("build/wallet")
out.mkdir(exist_ok=True, parents=True)
archive = Path(os.getenv("KCHAT_ETHERS_ARCHIVE", out / ("ethers-" + VERSION + ".tgz")))
if archive.exists():
    raw = archive.read_bytes()
else:
    with urllib.request.urlopen(f"https://registry.npmjs.org/ethers/-/ethers-{VERSION}.tgz", timeout=90) as response:
        raw = response.read(10000000)
if base64.b64encode(hashlib.sha512(raw).digest()).decode() != DIGEST:
    raise SystemExit("Unexpected ethers archive digest")
if not archive.exists():
    archive.write_bytes(raw)
with tarfile.open(fileobj=io.BytesIO(raw), mode="r:gz") as tar:
    for source, name in [("LICENSE.md", "LICENSE.md"), ("dist/ethers.umd.min.js", "ethers.js")]:
        payload = tar.extractfile("package/" + source).read()
        tmp = out / (name + "." + str(os.getpid()))
        tmp.write_bytes(payload)
        tmp.replace(out / name)
print("sha384-" + base64.b64encode(hashlib.sha384(payload).digest()).decode())
