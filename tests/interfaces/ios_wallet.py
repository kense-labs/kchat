#!/usr/bin/env python3
"""Run in-app K wallet and dictation probes on a fresh, private iOS Simulator.

From kchat, first build build/kchat-server. Then run
K_BIN=../klang/build/k KMOBILE_BIN=../kmobile/build/kmobile python3 tests/interfaces/ios_wallet.py
Requires build/kasr/zh.tzf and ../kchat-asr-lab/build/audio/public.wav.
The app invokes KChat's touch, IME, document result and recording worker paths.
This does not automate the keyboard, Files picker, microphone or physical devices.
"""
import hashlib
import http.client
import json
import os
from pathlib import Path
import plistlib
import re
import secrets
import shutil
import socket
import sqlite3
import subprocess
import tempfile
import time
from contextlib import contextmanager

ROOT = Path(__file__).resolve().parents[2]
BUNDLE = "com.kenselabs.kchat"
K = Path(os.environ.get("K_BIN", ROOT.parent / "klang/build/k")).resolve()
KMOBILE = Path(os.environ.get("KMOBILE_BIN", ROOT.parent / "kmobile/build/kmobile")).resolve()
PATH = os.pathsep.join((str(K.parent), os.environ["PATH"]))
LEGACY_COMMIT = "1084a18e1dda918cbf7116294b12a100abc335ad"  # v0.2.28
PUBLIC_WAV = Path(os.environ.get("KASR_PUBLIC_WAV") or ROOT.parent / "kchat-asr-lab/build/audio/public.wav").resolve()
PUBLIC_WAV_SHA256 = "a1bd32dc78493c123f9625a66deee562aed2895f53fbc39f2cca3be7e6f4f20f"


def run(args, *, cwd=ROOT, env=None, timeout=120, report=False):
    result = subprocess.run(args, cwd=cwd, env=env, timeout=timeout, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if result.returncode:
        if report:
            print(result.stdout[-1800:], flush=True)
        raise RuntimeError(f"{Path(args[0]).name} {args[1]} exited {result.returncode}")
    return result.stdout.strip()


def prepare_project(work, *, system_ui=False, release_feed=None, legacy=False):
    project = work / "client"
    project.mkdir()
    if legacy:
        if not system_ui or release_feed:
            raise ValueError("use the unmodified historical release metadata for migration")
        archive = subprocess.check_output(
            ["git", "archive", LEGACY_COMMIT, "--", "k.kcl", "k.lock", "kmobile.kcl", "src", "assets",
             "server/domain/eth_wallet.k", "mobile_main.k"], cwd=ROOT)
        subprocess.run(["tar", "-x", "-C", project], input=archive, check=True)
        source = (project / "mobile_main.k").read_text()
        print("Historical source and lockfile", LEGACY_COMMIT)
    else:
        for name in ("k.kcl", "k.lock", "kmobile.kcl"):
            shutil.copyfile(ROOT / name, project / name)
        for name in ("src", "assets"):
            shutil.copytree(ROOT / name, project / name)
        (project / "server/domain").mkdir(parents=True)
        shutil.copyfile(ROOT / "server/domain/eth_wallet.k", project / "server/domain/eth_wallet.k")
        source = (ROOT / "mobile_main.k").read_text()
    if release_feed:
        if not system_ui or not re.fullmatch(r"http://127\.0\.0\.1:\d+/releases/latest", release_feed):
            raise ValueError("the update test requires the isolated loopback feed")
        # Test the current updater installed under an older version number.
        # Keep the production parser, platform detection and verifier intact.
        release = project / "src/domain/release_info.k"
        text = release.read_text()
        for name, value in (("APP_VERSION", "0.0.1"), ("DEFAULT_API_URL", release_feed)):
            text, count = re.subn(rf'^const {name} +\= "[^"]+";', f'const {name} = "{value}";', text, flags=re.M)
            if count != 1:
                raise RuntimeError("release metadata fixture did not match " + name)
        release.write_text(text)
        print("Test release metadata SHA256", hashlib.sha256(text.encode()).hexdigest(), flush=True)
    print("Production entry SHA256", hashlib.sha256(source.encode()).hexdigest(), flush=True)
    # No changes to the original checkout or the authentication/recovery code.
    # Disable scheduled release polling so the only network endpoint is local.
    hooks = (
        ("    boot_mobile(false);\n    return s.len as! i32;",
         '    ios_start();\n    boot_mobile(false);\n    assert(starts_with(g_st.in_server[..], "http://127.0.0.1:"));\n'
         '    g_st.update_next_auto_ms = 0;\n    return s.len as! i32;'),
        ("    pump_runtime();\n    return g_ui.frame_no;",
         "    pump_runtime();\n    ios_wallet_step();\n    return g_ui.frame_no;"),
    )
    if system_ui:
        # XCUITest drives every action through the OS. No probe callbacks.
        hooks = (("    g_st.update_next_auto_ms = ws_client::mono_ms() + MOBILE_AUTO_UPDATE_DELAY_MS;",
                  "    g_st.update_next_auto_ms = 0;"),)
    for anchor, replacement in hooks:
        if source.count(anchor) != 1:
            raise RuntimeError("mobile entry changed, review test hook placement")
        source = source.replace(anchor, replacement)
    if not system_ui:
        source += "\n" + Path(__file__).with_suffix(".k").read_text()
    (project / "mobile_main.k").write_text(source)
    print("Test entry SHA256", hashlib.sha256(source.encode()).hexdigest(), flush=True)
    env = {"HOME": os.environ["HOME"], "PATH": PATH, "K_OFFLINE": "1", "TMPDIR": str(work)}
    if not legacy:
        env["KMOBILE_BUNDLE_FILE"] = str(ROOT / "build/kasr/zh.tzf")
    print(run([K, "--version"], env=env), flush=True)
    run([K, "check", "--locked", "--offline", "mobile_main.k"], cwd=project, env=env, report=True)
    proof = run([K, "verify", "--locked", "--offline", "mobile_main.k", "--solver", "builtin",
                 "--stats", "--no-cache", "--timeout", "30000"], cwd=project, env=env, report=True)
    properties = ["device_vault::valid_record"] if legacy else ["mobile_recovery::eligible", "device_vault::use_legacy_scope"]
    if not system_ui:
        properties.extend(["ios_session_matches", "ios_import_rejected", "ios_dictation_ready",
                           "mobile_dictation::deliver", "dictation::valid_size"])
    for name in properties:
        start = proof.index("fn " + name + " (")
        block = proof[start:].split("\nfn ", 1)[0]
        if "[SMT-Verified (builtin)] ensures" not in block:
            raise RuntimeError(f"missing proof for {name}")
        print("PASS builtin", name, flush=True)
    if not re.search(r"stats: functions=[1-9]\d* obligations=[1-9]\d* solver=builtin", proof) or not re.search(
            r"smt_verified=[1-9]\d* cached=0 counterexamples=0 vacuous=0 weak_spec=0 unknown=0 failed=0", proof):
        raise RuntimeError("incomplete native verification")
    print(*proof.splitlines()[-2:], sep="\n", flush=True)
    # The test has no production identity, provisioning profile or publication.
    options = ["--version", "0.0.1", "--version-code", "1"] if release_feed else []
    result = run([KMOBILE, "build", "--dir", ".", "--target", "ios-sim", "--release",
                  "--sign-identity", "-", *options], cwd=project, env=env, timeout=360, report=True)
    if not json.loads(result).get("ok"):
        raise RuntimeError("simulator build failed")
    app = project / "build/mobile/ios-sim/KChat.app"
    if not legacy:
        run(["python3", "-B", ROOT / "scripts/ci/check-kasr.py", app], report=True)
    run(["codesign", "--verify", "--deep", "--strict", app])
    if "Signature=adhoc" not in run(["codesign", "-dv", app]) or "platform IOSSIMULATOR" not in run(
            ["xcrun", "vtool", "-show-build", app / "KChat"]):
        raise RuntimeError("unexpected iOS artifact")
    print("PASS ad hoc simulator build", "without app hooks" if system_ui else "with frame probe", flush=True)
    return app


def check_installed(sim, expected):
    bundle = Path(sim("get_app_container", BUNDLE, "app"))
    observed = plistlib.loads((bundle / "Info.plist").read_bytes())
    target = plistlib.loads((expected / "Info.plist").read_bytes())
    if (observed["CFBundleIdentifier"] != BUNDLE
            or observed["CFBundleShortVersionString"] != target["CFBundleShortVersionString"]
            or (bundle / "KChat").read_bytes() != (expected / "KChat").read_bytes()):
        raise RuntimeError("unexpected installed simulator app")
    print("PASS installed executable and version", observed["CFBundleShortVersionString"])


def available_ports():
    reservations = []
    try:
        for _ in range(7):
            sock = socket.socket()
            sock.bind(("127.0.0.1", 0))
            reservations.append(sock)
        return [sock.getsockname()[1] for sock in reservations]
    finally:
        for sock in reservations:
            sock.close()


@contextmanager
def gateway(work):
    services = work / "services"
    (services / "build").mkdir(parents=True)
    (services / "gateway").mkdir()
    shutil.copy2(ROOT / "build/kchat-server", services / "build/kchat-server")
    if (ROOT / "build/wallet").is_dir():
        (services / "build/wallet").symlink_to(ROOT / "build/wallet")
    ports = available_ports()
    control = str(ports[6])
    mapping = {str(9000 + i): str(ports[i]) for i in range(6)}
    for name in ("kact.kcl", "gateway/kchat.acl"):
        config = (ROOT / name).read_text()
        config = re.sub(r"\b900[0-5]\b", lambda m: mapping[m[0]], config)
        config = config.replace("0.0.0.0:", "127.0.0.1:")
        (services / name).write_text(config)
    db = services / "kchat.db"
    host = f"127.0.0.1:{ports[0]}"
    origin = "http://" + host
    env = {"PATH": PATH, "HOME": str(services), "TMPDIR": str(work), "K_OFFLINE": "1",
           "KCHAT_PUBLIC_HOST": host, "KCHAT_PUBLIC_URL": origin,
           "KCHAT_STORAGE_BACKEND": "local", "KCHAT_STORAGE_DIR": str(services / "objects"),
           "KCHAT_DATABASE_URL": str(db), "KCHAT_ADMIN_INITIAL_PASSWORD": secrets.token_urlsafe(24)}
    args = ["kact", "up", "--no-stream", "--port", control, "--arg", f"db_path={db}"]
    proc = subprocess.Popen(args, cwd=services, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                            stderr=subprocess.STDOUT, start_new_session=True)
    try:
        time.sleep(2)
        if proc.poll() is not None:
            raise RuntimeError("isolated service supervisor stopped")
        run(["kact", "wait", "--port", control, "--timeout", "90"], cwd=services, env=env, timeout=100)
        if not db.is_file() or not db.stat().st_size:
            raise RuntimeError("no private test database")
        if proc.poll() is not None:
            raise RuntimeError("lost isolated service supervisor")
        # Default workspace metadata can advertise the development port 9000.
        # Verify this isolated gateway's advertised destination before login.
        probe = http.client.HTTPConnection("127.0.0.1", ports[0], timeout=5)
        try:
            probe.request("GET", "/kchat/v1/serverinfos?no=100001")
            data = json.loads(probe.getresponse().read())["data"]
            if json.loads(data["server_info_plain"])["ws_servers"] != [host]:
                raise RuntimeError("wrong WebSocket destination")
        finally:
            probe.close()
        print("PASS isolated kact and kfik listen on", origin, flush=True)
        yield origin, db
    finally:
        if proc.poll() is None:
            try:
                run(["kact", "down", "--port", control], cwd=services, env=env, timeout=20)
                proc.wait(timeout=12)
            except (RuntimeError, subprocess.TimeoutExpired):
                proc.terminate()
                proc.wait(timeout=12)


@contextmanager
def simulator(work, app, *, system_ui=False):
    base = ["xcrun", "simctl"]
    # xcodebuild targets a device in the default set. Always create our own.
    if not system_ui:
        devices = work / "devices"
        devices.mkdir()
        base.extend(["--set", devices])
    runtimes = json.loads(run(base + ["list", "runtimes", "-j"]))["runtimes"]
    ios = [r for r in runtimes if r["isAvailable"] and r["name"].startswith("iOS ")]
    runtime = max(ios, key=lambda r: tuple(map(int, r["version"].split("."))))
    model = "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"
    udid = run(base + ["create", "Isolated KChat iOS wallet " + secrets.token_hex(4), model, runtime["identifier"]])
    if not re.fullmatch(r"[a-fA-F0-9-]{36}", udid):
        raise RuntimeError("unexpected simulator identifier")

    def sim(command, *args):
        return run(base + [command, udid, *args])

    try:
        sim("bootstatus", "-b")
        sim("install", app)
        print("PASS fresh iPhone 17 Pro simulator", runtime["name"], flush=True)
        yield sim, udid
    finally:
        try:
            sim("shutdown")
        finally:
            sim("delete")
        print("PASS deleted private simulator", flush=True)


def profile(devices, sim, origin, device):
    docs = Path(sim("get_app_container", BUNDLE, "data")).resolve() / "Documents"
    if not docs.is_relative_to(devices.resolve()) or not docs.is_dir():
        raise RuntimeError("unexpected private simulator app directory")
    if (docs / "desktop.json").exists() or (docs / "session.json").exists():
        raise RuntimeError("expected an empty temporary profile")
    (docs / "desktop.json").write_text(json.dumps({"version": 1, "accent": 0, "intro_seen": True,
        "device_id": device, "reduced_motion": True, "server_url": origin}))
    return docs


def prepare_recording(work):
    if hashlib.sha256(PUBLIC_WAV.read_bytes()).hexdigest() != PUBLIC_WAV_SHA256:
        raise RuntimeError("unexpected public KASR test sample")
    # Match the iOS recorder's channel count, AAC format and 24 kHz rate.
    recording = work / "probe.m4a"
    run(["afconvert", "-f", "m4af", "-d", "aac@24000", "-c", "1", PUBLIC_WAV, recording], report=True)
    if not recording.stat().st_size:
        raise RuntimeError("empty AAC test recording")
    return recording


def run_case(work, sim, docs, case, db):
    if case == "create":
        shutil.copyfile(work / "probe.m4a", docs / "probe.m4a")
    (docs / "probe.case").write_text(case)
    marker = docs / "probe.status"
    marker.unlink(missing_ok=True)
    sim("launch", BUNDLE)
    deadline = time.monotonic() + (125 if case == "create" else 65)
    last = ""
    try:
        while time.monotonic() < deadline:
            if marker.exists():
                value = marker.read_text()
                if value != last and re.fullmatch("[a-z_]{1,48}", value):
                    print("  ", case, value, flush=True)
                    last = value
                if value.startswith("failed"):
                    raise RuntimeError(f"failed iOS probe in {case}")
                if value == ("passed_dictation" if case == "create" else "passed"):
                    break
            time.sleep(0.12)
        else:
            raise RuntimeError(f"timeout in {case} after {last}")
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            with sqlite3.connect(f"file:{db}?mode=ro", uri=True) as con:
                n, accounts, devices, active, valid = con.execute(
                    "SELECT COUNT(*), COUNT(DISTINCT user_id), COUNT(DISTINCT device_id), "
                    "SUM(revoked=0), SUM(platform='ios' AND label='KChat iOS') FROM user_sessions"
                ).fetchone()
                if case == "create" and con.execute(
                    "SELECT COUNT(*) FROM messages WHERE sender_id IN (SELECT user_id FROM user_sessions)"
                ).fetchone()[0]:
                    raise RuntimeError("dictation sent a message")
            expected = {"create": 1, "recover": 1, "unlock": 2, "import": 3}[case]
            if (n, accounts, devices, active, valid) == (expected, 1, 2 if case == "import" else 1,
                                                         1 if case == "create" else 0, expected):
                if case == "create":
                    if any(os.path.lexists(docs / name) for name in ("probe.m4a", "probe.m4a.wav")):
                        raise RuntimeError("temporary dictation files still present")
                    print("PASS iOS AAC to KASR exact draft, no message sent, recording and WAV removed", flush=True)
                print(f"PASS {case} real gateway, WebSocket, persisted account and iOS device record", flush=True)
                return
            time.sleep(0.15)
        raise RuntimeError(f"unexpected session lifecycle in {case}: {n, accounts, devices, active, valid}")
    finally:
        sim("terminate", BUNDLE)


def main():
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="kchat-ios-wallet-", dir="/tmp") as tmp:
        work = Path(tmp)
        prepare_recording(work)
        app = prepare_project(work)
        with simulator(work, app) as (sim, _), gateway(work) as (origin, db):
            docs = profile(work / "devices", sim, origin, "ios-fixture-original")
            password = secrets.token_hex(16)
            (docs / "probe.password").write_text(password)
            run_case(work, sim, docs, "create", db)
            backup = (docs / "probe.kcb").read_bytes()
            if len(backup) != 148 or backup[:4] != b"KCB1":
                raise RuntimeError("malformed test backup")
            run_case(work, sim, docs, "recover", db)
            run_case(work, sim, docs, "unlock", db)
            sim("uninstall", BUNDLE)
            sim("install", app)
            clean = profile(work / "devices", sim, origin, "ios-fixture-restored")
            (clean / "probe.password").write_text(password)
            (clean / "probe.kcb").write_bytes(backup)
            run_case(work, sim, clean, "import", db)
    print("PASS iOS simulator app-internal probe. Temporary identity, profile and services removed.")
    print("System touch injection, microphone capture, Files, share sheet, Keychain, APNs and hardware were not tested.")


if __name__ == "__main__":
    main()
