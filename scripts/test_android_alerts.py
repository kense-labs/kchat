"""Exercise KMobile's Firebase service and the real Android notification tray offline."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

from live_fixtures import base, k, require, root, run


PACKAGE = "com.kense_labs.kchat"
PERMISSION = "android.permission.POST_NOTIFICATIONS"
CONFIG = {
    "project_info": {"project_number": "100000000000", "project_id": "kchat-offline-test"},
    "client": [{
        "client_info": {
            "mobilesdk_app_id": "1:100000000000:android:1234567890abcdef",
            "android_client_info": {"package_name": PACKAGE},
        },
        "api_key": [{"current_key": "offline-fixture-only"}],
    }],
}


def build(folder, env, *, dictation_probe=None):
    builder = os.getenv("KMOBILE_BIN", str(root.parent / "kmobile/build/kmobile"))
    project = folder / "kchat"
    project.mkdir()
    for name in ("k.kcl", "k.lock", "kmobile.kcl", "mobile_main.k"):
        shutil.copyfile(root / name, project / name)
    for name in ("src", "server", "assets"):
        shutil.copytree(root / name, project / name)
    native_env = dict(env)
    tasks = ["assembleDebug"]
    if dictation_probe is None:
        config = folder / "google-services.json"
        config.write_text(json.dumps(CONFIG))
        native_env["KMOBILE_FCM_CONFIG"] = str(config)
        tasks = ["-I", root.parent / "kmobile/tests/android-push/alerts.gradle", *tasks, "assembleDebugAndroidTest"]
    else:
        dictation_probe(project, native_env)
    result = run([builder, "build", "--dir", project, "--target", "android-so"],
                 env=native_env, timeout=300,
                 stdout=subprocess.PIPE, text=True)
    require("Android NDK Bionic ABI" in result.stdout, "The Android NDK is required")
    host = project / "build/mobile/android"
    run(["gradle", "--offline", "-p", host, *tasks], env=env, timeout=300)
    apks = host / "app/build/outputs/apk"
    run([sys.executable, "-B", root / "scripts/ci/check-kasr.py", apks / "debug/app-debug.apk"], env=env)
    return apks


def offline_emulator():
    serial = os.getenv("KCHAT_TEST_EMULATOR", "")
    require(re.fullmatch("emulator-[0-9]+", serial) and os.getenv("KCHAT_DISPOSABLE_EMULATOR") == "1",
            "Select a disposable emulator with KCHAT_TEST_EMULATOR and KCHAT_DISPOSABLE_EMULATOR=1")
    sdk = Path(os.getenv("ANDROID_HOME") or os.getenv("ANDROID_SDK_ROOT") or Path.home() / "Library/Android/sdk")
    env = dict(base, K_OFFLINE="1", ANDROID_HOME=str(sdk))
    env.setdefault("KMOBILE_BUNDLE_FILE", str(root / "build/kasr/zh.tzf"))
    env.pop("KMOBILE_FCM_CONFIG", None)
    env["PATH"] = os.pathsep.join([str(Path(k).parent), str(sdk / "platform-tools"), env["PATH"]])
    if not env.get("JAVA_HOME") and Path("/opt/homebrew/opt/openjdk@21").is_dir():
        env["JAVA_HOME"] = "/opt/homebrew/opt/openjdk@21"

    def adb(*args):
        return run(["adb", "-s", serial, *args], env=env, text=True, stdout=subprocess.PIPE).stdout.strip()

    def preflight():
        require(adb("shell", "getprop", "ro.kernel.qemu") == "1" and
                adb("shell", "getprop", "sys.boot_completed") == "1" and
                int(adb("shell", "getprop", "ro.build.version.sdk")) >= 33,
                "Requires a booted API 33+ Android emulator")
        require(adb("shell", "cmd", "connectivity", "airplane-mode") == "enabled" and
                not adb("shell", "ip", "route") and not adb("shell", "ip", "-6", "route", "show", "default"),
                "Use a disposable emulator in airplane mode with Wi-Fi and cellular data off")
        return adb("emu", "avd", "name").splitlines()[0]

    def unused():
        require(not adb("shell", "pm", "list", "packages", "-u", PACKAGE),
                "Use a fresh emulator without KChat or its test package")

    return serial, env, adb, preflight, unused


def exercise():
    _, env, adb, preflight, unused = offline_emulator()
    avd = preflight()
    unused()
    with tempfile.TemporaryDirectory(prefix="kchat-alerts-") as tmp:
        apks = build(Path(tmp), env)
        require(preflight() == avd, "Emulator changed during build")
        unused()
        installed = []
        try:
            for package, apk in [(PACKAGE, "debug/app-debug.apk"),
                                 (PACKAGE + ".test", "androidTest/debug/app-debug-androidTest.apk")]:
                require("Success" in adb("install", "-t", apks / apk), "Could not install the test package")
                installed.append(package)
            for phase in ("denied", "accepted", "replay", "revoked", "restored"):
                require(preflight() == avd, "Emulator changed during the notification test")
                adb("shell", "am", "force-stop", PACKAGE)
                if phase in ("accepted", "restored", "revoked"):
                    adb("shell", "pm", "revoke" if phase == "revoked" else "grant", PACKAGE, PERMISSION)
                report = adb("shell", "am", "instrument", "-w", "-r", "-e", "phase", phase,
                             PACKAGE + ".test/dev.kense.alertprobe.NotificationProbe")
                print(report, flush=True)
                require(f"notifications={phase} passed" in report and "INSTRUMENTATION_CODE: -1" in report,
                        f"Android notification phase failed: {phase}")
        finally:
            if installed and adb("emu", "avd", "name").splitlines()[0] == avd:
                for package in reversed(installed):
                    require("Success" in adb("uninstall", package), f"Failed to remove test package {package}")
        unused()
    print("PASS offline Firebase SDK callback, Android notification tray, permission changes and restart replay")


if __name__ == "__main__":
    os.umask(0o077)
    exercise()
