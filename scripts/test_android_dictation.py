"""Check offline Android KASR from the finished AAC recording to the draft.

Run after make stage-kasr with K_BIN, KMOBILE_BIN, KCHAT_TEST_EMULATOR
and KCHAT_DISPOSABLE_EMULATOR=1, on a fresh emulator in airplane mode.
No gateway, microphone, actual user profile, or Firebase project is needed.
"""
import hashlib
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time

from live_fixtures import k, require, root, run
from test_android_alerts import PACKAGE, build, offline_emulator


SAMPLE_SHA256 = "a1bd32dc78493c123f9625a66deee562aed2895f53fbc39f2cca3be7e6f4f20f"


def instrument(project, env):
    entry = project / "mobile_main.k"
    source = entry.read_text()
    print("Production entry SHA256", hashlib.sha256(source.encode()).hexdigest())
    anchor = "    pump_runtime();\n    return g_ui.frame_no;"
    require(source.count(anchor) == 1, "Review Android test hook placement")
    source = source.replace(anchor, "    android_probe_start();\n    pump_runtime();\n"
                                    "    android_probe_check();\n    return g_ui.frame_no;")
    source += "\n" + (root / "tests/interfaces/android_dictation.k").read_text()
    entry.write_text(source)
    print("Disposable test entry SHA256", hashlib.sha256(source.encode()).hexdigest())
    run([k, "--version"], env=env)
    run([k, "check", "--locked", "--offline", "mobile_main.k"], cwd=project, env=env)
    proof = run([k, "verify", "--locked", "--offline", "mobile_main.k", "--solver", "builtin",
                 "--stats", "--no-cache", "--timeout", "30000"], cwd=project, env=env,
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout
    for name in ("android_dictation_complete", "mobile_dictation::deliver", "dictation::valid_size"):
        block = proof.split("fn " + name + " (", 1)
        require(len(block) == 2 and "[SMT-Verified (builtin)] ensures" in block[1].split("\nfn ", 1)[0],
                "Missing proof for " + name)
        print("PASS builtin", name)
    print(*proof.splitlines()[-2:], sep="\n")
    require(re.search(r"stats: functions=[1-9]\d* obligations=[1-9]\d* solver=builtin", proof) and
            re.search(r"smt_verified=[1-9]\d* cached=0 counterexamples=0 vacuous=0 weak_spec=0 unknown=0 failed=0", proof),
            "Incomplete native verification")


def exercise():
    serial, env, adb, preflight, unused = offline_emulator()
    avd = preflight()
    unused()
    wav = Path(os.getenv("KASR_PUBLIC_WAV") or root.parent / "kchat-asr-lab/build/audio/public.wav")
    require(hashlib.sha256(wav.read_bytes()).hexdigest() == SAMPLE_SHA256, "Unexpected public audio fixture")
    with tempfile.TemporaryDirectory(prefix="kchat-android-voice-") as tmp:
        folder = Path(tmp)
        recording = folder / "probe.m4a"
        run(["afconvert", "-f", "m4af", "-d", "aac@24000", "-c", "1", wav, recording], env=env)
        payload = recording.read_bytes()
        require(bool(payload), "Empty AAC input")
        apk = build(folder, env, dictation_probe=instrument) / "debug/app-debug.apk"
        require(preflight() == avd, "Emulator changed during build")
        unused()
        require("Success" in adb("install", "-t", apk), "Could not install probe")
        try:
            run(["adb", "-s", serial, "shell", "-T",
                 f"run-as {PACKAGE} sh -c 'mkdir -p files && cat > files/probe.m4a'"], env=env, input=payload)
            digest = adb("shell", "run-as", PACKAGE, "sha256sum", "files/probe.m4a").split()[0]
            require(digest == hashlib.sha256(payload).hexdigest(), "AAC fixture transfer failed")
            print("PASS AAC 24 kHz mono, SHA256", digest)
            start = time.monotonic()
            adb("shell", "am", "start", "-W", "-n", f"{PACKAGE}/.KMobileActivity")
            previous = ""
            while time.monotonic() - start < 100:
                report = adb("shell", f"run-as {PACKAGE} sh -c 'if [ -f files/probe.status ]; then cat files/probe.status; fi'")
                if report != previous:
                    print("Android dictation", report, round(time.monotonic() - start, 2), "s")
                    previous = report
                require(report in ("", "transcribing", "passed_dictation"), "Android dictation failed")
                if report == "passed_dictation":
                    break
                require(adb("shell", "pidof", PACKAGE), "Probe process exited")
                time.sleep(0.4)
            else:
                raise SystemExit("Android dictation timed out")
            require(preflight() == avd, "Emulator or offline status changed")
            adb("shell", f"run-as {PACKAGE} sh -c 'test ! -e files/probe.m4a && test ! -e files/probe.m4a.wav'")
            print("PASS offline Android KASR, exact Chinese draft, empty outbox, AAC/WAV removed")
        finally:
            if adb("emu", "avd", "name").splitlines()[0] == avd:
                require("Success" in adb("uninstall", PACKAGE), "Could not remove test app")
        unused()


if __name__ == "__main__":
    os.umask(0o077)
    exercise()
