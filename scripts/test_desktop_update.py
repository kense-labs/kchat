"""Drive update_e2e's optional standalone desktop upgrade on loopback only."""
import hashlib
from http.server import BaseHTTPRequestHandler
import io
import json
import os
import plistlib
import shutil
from pathlib import Path
from socketserver import TCPServer
import subprocess
import sys
import tarfile
import tempfile
import threading


ROOT = Path(__file__).resolve().parents[1]
RUNNER = ROOT / "build/update_e2e"
PROGRAMS = ("kchat", "kchat-server")


def programs(version):
    return {name: f"#!/bin/sh\necho {name}-mock-v{version}\n".encode() for name in PROGRAMS}


def package(files):
    stream = io.BytesIO()
    with tarfile.open(fileobj=stream, mode="w:gz", compresslevel=1) as archive:
        for name, data in files.items():
            item = tarfile.TarInfo(name)
            item.mode, item.size = (0o755 if name in PROGRAMS else 0o644), len(data)
            archive.addfile(item, io.BytesIO(data))
    return stream.getvalue()


def releases(origin, payload):
    # Shell fixtures are architecture independent. Let the real updater pick
    # the archive for its own platform, including translated x64 processes.
    names = [f"KChat-v0.2.2-{system}-{arch}.tar.gz"
             for system in ("darwin", "linux") for arch in ("arm64", "x64")]
    routes = {}
    for channel in ("bad", "good"):
        path = "/" + channel
        digest = hashlib.sha256(payload if channel == "good" else b"wrong archive").hexdigest()
        sums = "".join(f"{digest}  {name}\n" for name in names).encode()
        assets = [{"name": "SHA256SUMS", "browser_download_url": origin + path + "/SHA256SUMS"}]
        assets.extend({"name": name, "browser_download_url": origin + path + "/archive.tar.gz",
                       "size": len(payload)} for name in names)
        feed = {"tag_name": "v0.2.2", "draft": False, "prerelease": False,
                "body": "## KChat v0.2.2\n" + "- **桌面更新** and [notes](#notes)\n" * 80,
                "assets": assets}
        routes[path + "/latest.json"] = json.dumps(feed, ensure_ascii=False).encode()
        routes[path + "/SHA256SUMS"] = sums
        routes[path + "/archive.tar.gz"] = payload
    return routes


def bundle_fixtures(folder):
    bundle = folder / "KChat.app"
    binary = bundle / "Contents/MacOS/kchat"
    binary.parent.mkdir(parents=True)
    shutil.copy2(RUNNER, binary)
    (bundle / "Contents/Info.plist").write_bytes(plistlib.dumps({
        "CFBundleExecutable": "kchat", "CFBundleIdentifier": "dev.kense.test.kchat-updater",
        "CFBundleVersion": "1", "CFBundlePackageType": "APPL"}))
    for name in ("unsigned", "signed"):
        if name == "signed":
            subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", str(bundle)], check=True)
        with tarfile.open(folder / f"{name}.tar.gz", mode="w:gz") as archive:
            archive.add(bundle, arcname="KChat.app")


def run(folder):
    install = folder / "mock install"
    install.mkdir()
    old, new = programs("0.2.1"), programs("0.2.2")
    subprocess.run(["bash", str(ROOT / "scripts/ci/stage-kasr.sh"), str(folder / "kasr")],
                   check=True)
    model = folder / "kasr/zh.tzf"
    new["kasr/zh.tzf"] = model.read_bytes()
    for name, data in old.items():
        (install / name).write_bytes(data)
        (install / name).chmod(0o755)
    requests, snapshots = [], []

    class Feed(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            requests.append(self.path)
            if self.path == "/good/latest.json":
                # First check follows the failed checksum. The second follows
                # replacement and execution of both installed programs.
                snapshots.append({p.relative_to(install).as_posix(): p.read_bytes()
                                  for p in install.rglob("*") if p.is_file()})
            body = routes.get(self.path)
            if body is None:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    with TCPServer(("127.0.0.1", 0), Feed) as server:
        origin = f"http://127.0.0.1:{server.server_address[1]}"
        routes = releases(origin, package(new))
        good = origin + "/good/latest.json"
        # Never inherit live-test flags, proxies, credentials or install paths.
        # An explicit KCHAT_UPDATE_URL also disables the GitHub fallback.
        env = dict(PATH="/usr/bin:/bin", HOME=str(folder), TMPDIR=str(folder),
                   KCHAT_TEST_WEIGHTS=str(model),
                   KCHAT_UPDATE_URL=good, KCHAT_MOCK_UPDATE_URL=good,
                   KCHAT_MOCK_BAD_URL=origin + "/bad/latest.json",
                   KCHAT_INSTALL_TARGET=str(install / "kchat"), KCHAT_MOCK_BIN=str(install / "kchat"),
                   KCHAT_MOCK_SRV=str(install / "kchat-server"))
        if sys.platform == "darwin":
            bundle_fixtures(folder)
            env["KCHAT_TEST_APP_FIXTURES"] = str(folder)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            result = subprocess.run([RUNNER], env=env, cwd=folder, timeout=45,
                                    stdout=subprocess.PIPE, text=True)
        finally:
            server.shutdown()
            thread.join()
    print(result.stdout, end="")
    result.check_returncode()
    if sys.platform == "darwin" and "PASS macOS bundle signature check" not in result.stdout:
        raise SystemExit("Missing macOS bundle replacement checks")
    if "PASS standalone KASR checksum" not in result.stdout:
        raise SystemExit("Missing KASR resource and rollback checks")
    expected = [f"/{channel}/{file}" for channel in ("bad", "good")
                for file in ("latest.json", "SHA256SUMS", "archive.tar.gz")]
    if requests != expected + ["/good/latest.json"] or "[2/3]" not in result.stdout:
        raise SystemExit(f"Missing desktop update checks or unexpected request sequence: {requests}")
    if snapshots != [old, new]:
        raise SystemExit("Unexpected client/server files after rejection or replacement")
    print("PASS desktop update on loopback, both executables preserved then upgraded with KASR")


if __name__ == "__main__":
    if sys.platform not in ("darwin", "linux"):
        raise SystemExit("This standalone tar and shell fixture requires macOS or Linux")
    if not os.access(RUNNER, os.X_OK):
        raise SystemExit(f"Missing executable {RUNNER}")
    with tempfile.TemporaryDirectory(prefix="kchat-upgrade-", dir="/tmp") as tmp:
        run(Path(tmp))
