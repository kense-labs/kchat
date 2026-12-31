#!/usr/bin/env python3
"""Exercise KChat's iOS release flow on loopback. No distribution or real device."""
from contextlib import contextmanager, ExitStack
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import ssl
from tempfile import TemporaryDirectory
from threading import Thread

from ios_system import expect_sessions, ui_runner
from ios_wallet import BUNDLE, K, KMOBILE, PATH, ROOT, check_installed, gateway, prepare_project, profile, run, simulator


def build_ipa(work):
    project = work / "device"
    (project / "scripts/ci").mkdir(parents=True)
    for name in ("k.kcl", "k.lock", "kmobile.kcl", "mobile_main.k", "scripts/ci/verify-ios-iloader.py",
                 "scripts/ci/stage-kasr.sh", "scripts/ci/check-kasr.py"):
        shutil.copyfile(ROOT / name, project / name)
    for name in ("src", "assets", "server"):
        shutil.copytree(ROOT / name, project / name)
    script = Path("scripts/ci/build-ios-iloader.sh")
    build = (ROOT / script).read_text()
    anchor = "--target ios-device --release "
    if build.count(anchor) != 1:
        raise RuntimeError("review ad hoc IPA build arguments")
    (project / script).write_text(build.replace(anchor, anchor + "--sign-identity - "))
    env = {"HOME": os.environ["HOME"], "PATH": PATH, "K_OFFLINE": "1", "TMPDIR": str(work),
           "K_BIN": str(K), "KMOBILE_BIN": str(KMOBILE),
           "KCHAT_KASR_MODEL": str(ROOT / "build/kasr/zh.tzf")}
    log = run(["bash", script], cwd=project, env=env, report=True, timeout=420)
    if "11/11 gates" not in log:
        raise RuntimeError("incomplete device IPA verification")
    ipa, = (project / "dist").glob("KChat-v*-ios-iloader.ipa")
    print("PASS ad hoc device IPA, 11/11 gates", ipa.name, ipa.stat().st_size)
    return ipa


def tls_context(work):
    # Only this disposable simulator will trust the temporary test certificate.
    def openssl(*args):
        run(["openssl", *args], cwd=work)

    openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1", "-subj", "/CN=KChat UI fixture",
            "-keyout", "test-ca.key", "-out", "test-ca.pem", "-addext", "basicConstraints=critical,CA:TRUE",
            "-addext", "keyUsage=critical,keyCertSign,cRLSign")
    openssl("req", "-new", "-newkey", "rsa:2048", "-nodes", "-subj", "/CN=127.0.0.1",
            "-keyout", "server.key", "-out", "server.csr")
    (work / "server.ext").write_text("basicConstraints=critical,CA:FALSE\nsubjectAltName=IP:127.0.0.1\n"
                                     "keyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\n")
    openssl("x509", "-req", "-in", "server.csr", "-days", "1", "-CA", "test-ca.pem", "-CAkey", "test-ca.key",
            "-CAcreateserial", "-out", "server.pem", "-extfile", "server.ext")
    openssl("x509", "-in", "test-ca.pem", "-outform", "der", "-out", "test-ca.cer")
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(work / "server.pem", work / "server.key")
    return context


@contextmanager
def release_server(work, ipa):
    payload = ipa.read_bytes()
    digest = hashlib.sha256(payload).hexdigest()
    version = re.fullmatch(r"KChat-(v\d+\.\d+\.\d+)-ios-iloader\.ipa", ipa.name)[1]
    events = []

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def do_GET(self):
            if self.headers.get("Authorization"):
                events.append("unexpected authorization")
                self.send_error(400)
                return
            if self.server is feed and self.path == "/releases/latest":
                # Offer an incompatible platform first, then the correct IPA.
                assets = [{"name": "KChat-android-arm64.apk", "size": 100, "browser_download_url": origin + "/wrong"}]
                if events:
                    assets += [{"name": "SHA256SUMS", "browser_download_url": origin + "/SHA256SUMS"},
                               {"name": ipa.name, "size": len(payload), "browser_download_url": url}]
                body = json.dumps({"tag_name": version, "draft": False, "prerelease": False,
                                   "html_url": origin, "assets": assets}).encode()
                events.append("feed")
            elif self.server is feed and self.path == "/SHA256SUMS":
                checksum = digest if "bad digest" in events else "0" * 64
                events.append("digest" if checksum == digest else "bad digest")
                body = f"{checksum}  {ipa.name}\n".encode()
            elif self.server is download and self.path == "/" + ipa.name:
                if not self.headers.get("User-Agent", "").startswith("KChat-Mobile/"):
                    events.append("unexpected downloader")
                    self.send_error(400)
                    return
                events.append("native HTTPS")
                body = payload
            else:
                events.append("unexpected request")
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Content-Type", "application/octet-stream" if self.server is download else "application/json")
            self.end_headers()
            self.wfile.write(body)

    with ExitStack() as stack:
        feed = stack.enter_context(ThreadingHTTPServer(("127.0.0.1", 0), Handler))
        download = stack.enter_context(ThreadingHTTPServer(("127.0.0.1", 0), Handler))
        download.socket = tls_context(work).wrap_socket(download.socket, server_side=True)
        origin = f"http://127.0.0.1:{feed.server_port}"
        url = f"https://127.0.0.1:{download.server_port}/{ipa.name}"
        for server in (feed, download):
            worker = Thread(target=server.serve_forever, daemon=True)
            worker.start()
            stack.callback(worker.join, 10)
            stack.callback(server.shutdown)
        try:
            yield origin + "/releases/latest", events
        finally:
            print("Loopback release requests", events)


def exercise_update(work, app, replacement, ipa, sim, device_id, events):
    exercise = ui_runner(work, device_id)
    device = Path.home() / "Library/Developer/CoreSimulator/Devices" / device_id / "data"
    apps = device / "Containers/Data/Application"
    check_installed(sim, app)
    sim("keychain", "add-root-cert", work / "test-ca.cer")
    with gateway(work) as (origin, db):
        docs = profile(apps, sim, origin, "ios-system-upgrade")
        sim("launch", BUNDLE)
        exercise("Creation")
        expect_sessions(db, docs, 1, 1, 1)
        exercise("MissingPackage")
        if events != ["feed"]:
            raise RuntimeError("wrong-platform release should not be downloaded")
        exercise("RejectPackage")
        staged = docs / "updates" / ipa.name
        rejected = ["feed", "feed", "bad digest", "native HTTPS"]
        if events != rejected or staged.exists():
            raise RuntimeError("bad digest was not rejected and cleaned up")
        check_installed(sim, app)
        expect_sessions(db, docs, 1, 1, 1)
        print("PASS digest rejection removed download and preserved installed version and session")
        exercise("DownloadPackage")
        downloaded = rejected + ["feed", "digest", "native HTTPS"]
        if events != downloaded or staged.read_bytes() != ipa.read_bytes():
            raise RuntimeError("verified retry did not stage the expected IPA")
        exercise("ExportPackage")
        exports = device / "Containers/Shared/AppGroup"
        saved, = exports.glob("*/File Provider Storage/" + ipa.name)
        if events != downloaded + ["feed", "digest"] or saved.read_bytes() != ipa.read_bytes():
            raise RuntimeError("manifest recheck, cache reuse or Files export failed")
        print("PASS verified cache rechecked without downloading again, exported IPA SHA256",
              hashlib.sha256(saved.read_bytes()).hexdigest())
        sim("terminate", BUNDLE)
        # A device IPA cannot run on Simulator. Replace with the matching
        # simulator build and verify the installed wallet and session survive.
        sim("install", replacement)
        check_installed(sim, replacement)
        restored = Path(sim("get_app_container", BUNDLE, "data")).resolve() / "Documents"
        if not restored.is_relative_to(apps.resolve()):
            raise RuntimeError("unexpected simulator data path")
        expect_sessions(db, restored, 1, 1, 1)
        sim("launch", BUNDLE)
        exercise("AfterReplacement")
        expect_sessions(db, restored, 2, 1, 0)


def main():
    os.umask(0o077)
    print(run(["xcodebuild", "-version"]))
    with TemporaryDirectory(prefix="kchat-ios-update-", dir="/tmp") as tmp:
        work = Path(tmp)
        ipa = build_ipa(work)
        with release_server(work, ipa) as (feed, events):
            first = work / "first"
            current = work / "current"
            first.mkdir()
            current.mkdir()
            app = prepare_project(first, system_ui=True, release_feed=feed)
            replacement = prepare_project(current, system_ui=True)
            versions = [plistlib.loads((item / "Info.plist").read_bytes())["CFBundleShortVersionString"]
                        for item in (app, replacement)]
            if versions[0] != "0.0.1" or ipa.name != f"KChat-v{versions[1]}-ios-iloader.ipa":
                raise RuntimeError(f"unexpected test versions {versions}")
            with simulator(work, app, system_ui=True) as (sim, device_id):
                exercise_update(work, app, replacement, ipa, sim, device_id, events)
    print("PASS simulator update, native HTTPS download, digest rejection, Files export and app replacement")


if __name__ == "__main__":
    main()
