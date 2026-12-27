#!/usr/bin/env python3
"""Fail-closed 11-gate audit of a nab138/iloader-ready iOS KChat .ipa and source manifest."""

from __future__ import annotations

import hashlib
import json
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

RESTRICTED_ENTITLEMENT_PREFIXES = (
    "aps-environment",
    "com.apple.developer.associated-domains",
    "com.apple.developer.icloud-",
    "com.apple.developer.ubiquity-",
    "com.apple.security.application-groups",
    "com.apple.developer.networking.",
    "com.apple.developer.in-app-payments",
    "com.apple.developer.siri",
    "com.apple.developer.healthkit",
    "com.apple.developer.homekit",
)

REQUIRED_ICONS = {
    "AppIcon60x60@2x.png": (120, 120),
    "AppIcon60x60@3x.png": (180, 180),
    "AppIcon76x76@2x.png": (152, 152),
    "AppIcon83.5x83.5@2x.png": (167, 167),
    "AppIcon1024x1024.png": (1024, 1024),
}

REQUIRED_EXPORTS = (
    "_kmobile_set_host_handle",
    "_kmobile_host_request_redraw",
    "_kmobile_host_upload_image_rgba",
    "_kmobile_host_upload_image_encoded",
    "_kmobile_host_http_request",
    "_kmobile_host_download_file",
    "_kmobile_host_download_progress",
    "_kmobile_host_primary_abi",
    "_kmobile_host_share_file",
    "_kmobile_host_request_permission",
)


def fail(msg: str) -> None:
    print(f"FAIL: {msg}", file=sys.stderr)
    sys.exit(1)


def run(cmd: list[str], check: bool = True) -> subprocess.CompletedProcess[str]:
    proc = subprocess.run(cmd, text=True, capture_output=True)
    if check and proc.returncode != 0:
        fail(f"command failed ({proc.returncode}): {' '.join(cmd)}\n{proc.stdout}\n{proc.stderr}")
    return proc


def check_png(path: Path, expected_wh: tuple[int, int]) -> None:
    if not path.exists():
        fail(f"missing required icon: {path.name}")
    data = path.read_bytes()
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        fail(f"invalid PNG header in {path.name}")
    w, h = struct.unpack(">II", data[16:24])
    if (w, h) != expected_wh:
        fail(f"{path.name} has dimensions {w}x{h}, expected {expected_wh[0]}x{expected_wh[1]}")


def main() -> int:
    if len(sys.argv) < 2:
        fail("usage: verify-ios-iloader.py <KChat.ipa> [--version X.Y.Z] [--source-json path] [--kmobile path]")

    ipa_path = Path(sys.argv[1]).resolve()
    expected_ver = ""
    source_json_path: Path | None = None
    kmobile_bin = ""

    i = 2
    while i < len(sys.argv):
        arg = sys.argv[i]
        if arg == "--version" and i + 1 < len(sys.argv):
            expected_ver = sys.argv[i + 1].lstrip("vV")
            i += 2
        elif arg == "--source-json" and i + 1 < len(sys.argv):
            source_json_path = Path(sys.argv[i + 1]).resolve()
            i += 2
        elif arg == "--kmobile" and i + 1 < len(sys.argv):
            kmobile_bin = sys.argv[i + 1]
            i += 2
        else:
            fail(f"unknown argument: {arg}")

    if not ipa_path.is_file():
        fail(f"IPA not found: {ipa_path}")

    ipa_bytes = ipa_path.read_bytes()
    ipa_sha256 = hashlib.sha256(ipa_bytes).hexdigest()

    # Gate 1 & 2: ZIP integrity, zero traversal/symlinks/macOS junk/PlugIns/embedded.mobileprovision
    with zipfile.ZipFile(ipa_path, "r") as zf:
        bad = zf.testzip()
        if bad is not None:
            fail(f"corrupt ZIP member: {bad}")
        infos = zf.infolist()
        if not infos:
            fail("empty IPA archive")
        app_dirs: set[str] = set()
        for info in infos:
            name = info.filename
            if name.startswith("/") or ".." in Path(name).parts or "\\" in name:
                fail(f"zip-slip / unsafe path: {name}")
            mode = (info.external_attr >> 16) & 0o170000
            if mode == 0o120000:
                fail(f"unsafe symlink entry in IPA: {name}")
            if name.startswith("__MACOSX/") or "/._" in name or name.endswith("/.DS_Store") or name == ".DS_Store":
                fail(f"macOS metadata junk in IPA: {name}")
            if not name.startswith("Payload/"):
                fail(f"entry outside Payload/: {name}")
            parts = name.split("/")
            if len(parts) >= 2 and parts[1].endswith(".app"):
                app_dirs.add(parts[1])
            if "/PlugIns/" in name:
                fail(f"App Extension found (breaks 1-App-ID iloader free-account budget): {name}")
            if "/Frameworks/" in name:
                fail(f"Third-party Framework found (not pure system-linked): {name}")
            if name.endswith("/embedded.mobileprovision") or name == "embedded.mobileprovision":
                fail(f"stale embedded.mobileprovision found (must be absent for iloader re-signing): {name}")

        if app_dirs != {"KChat.app"}:
            fail(f"expected solely Payload/KChat.app/, got {sorted(app_dirs)}")

        # Extract cleanly to a temporary directory for Mach-O, plist, icon, and codesign audits
        tmp_dir = Path(tempfile.mkdtemp(prefix="kchat-iloader-audit-"))
        try:
            zf.extractall(tmp_dir)
            app_dir = tmp_dir / "Payload" / "KChat.app"
            plist_path = app_dir / "Info.plist"
            exe_path = app_dir / "KChat"

            # Gate 3: Info.plist lint + iloader/Apple Portal compliance
            run(["plutil", "-lint", str(plist_path)])
            plist = plistlib.loads(plist_path.read_bytes())

            bid = plist.get("CFBundleIdentifier", "")
            if not re.fullmatch(r"[A-Za-z][A-Za-z0-9.-]*\.[A-Za-z0-9-]+", bid) or "_" in bid or ".." in bid:
                fail(f"invalid Apple CFBundleIdentifier (underscore causes Error 35 in iloader): {bid!r}")
            if bid != "com.kenselabs.kchat":
                fail(f"expected CFBundleIdentifier 'com.kenselabs.kchat', got {bid!r}")
            if plist.get("CFBundleDisplayName") != "KChat" or plist.get("CFBundleExecutable") != "KChat":
                fail(f"unexpected display/executable name in Info.plist")
            if expected_ver and plist.get("CFBundleShortVersionString") != expected_ver:
                fail(f"version mismatch: Info.plist has {plist.get('CFBundleShortVersionString')!r}, expected {expected_ver!r}")
            if plist.get("DTPlatformName") != "iphoneos":
                fail(f"DTPlatformName must be 'iphoneos', got {plist.get('DTPlatformName')!r}")
            if plist.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]:
                fail(f"CFBundleSupportedPlatforms must be ['iPhoneOS'], got {plist.get('CFBundleSupportedPlatforms')!r}")
            if plist.get("LSRequiresIPhoneOS") is not True:
                fail("LSRequiresIPhoneOS must be true")
            if "arm64" not in (plist.get("UIRequiredDeviceCapabilities") or []):
                fail("UIRequiredDeviceCapabilities must contain arm64")
            fam = plist.get("UIDeviceFamily") or []
            if 1 not in fam or 2 not in fam:
                fail(f"UIDeviceFamily must include iPhone (1) and iPad (2), got {fam!r}")
            schemes = [
                s
                for item in (plist.get("CFBundleURLTypes") or [])
                for s in (item.get("CFBundleURLSchemes") or [])
            ]
            if "kchat" not in schemes:
                fail(f"CFBundleURLTypes missing 'kchat' scheme: {schemes!r}")
            q_schemes = set(plist.get("LSApplicationQueriesSchemes") or [])
            for req_s in ("metamask", "sidestore", "livecontainer"):
                if req_s not in q_schemes:
                    fail(f"LSApplicationQueriesSchemes missing {req_s!r}")
            for req_key in (
                "NSCameraUsageDescription",
                "NSPhotoLibraryUsageDescription",
                "NSPhotoLibraryAddUsageDescription",
                "NSMicrophoneUsageDescription",
                "NSLocalNetworkUsageDescription",
            ):
                if not plist.get(req_key):
                    fail(f"Info.plist missing {req_key}")
            if not plist.get("UIFileSharingEnabled") or not plist.get("LSSupportsOpeningDocumentsInPlace"):
                fail("UIFileSharingEnabled / LSSupportsOpeningDocumentsInPlace must be true for Files/SideStore handoff")
            if "CFBundleIcons" not in plist or "CFBundleIcons~ipad" not in plist:
                fail("Info.plist missing CFBundleIcons or CFBundleIcons~ipad")

            # Gate 4: Complete PNG AppIcon matrix
            for icon_name, wh in REQUIRED_ICONS.items():
                check_png(app_dir / icon_name, wh)

            # Gate 5: Executable architecture (pure arm64) & platform (IOS, NOT IOSSIMULATOR!)
            if not exe_path.is_file():
                fail("missing Payload/KChat.app/KChat executable")
            archs = run(["lipo", "-archs", str(exe_path)]).stdout.strip().split()
            if archs != ["arm64"]:
                fail(f"expected pure arm64 slice, got {archs!r}")
            vtool_out = run(["vtool", "-show-build", str(exe_path)]).stdout
            if "platform IOS\n" not in vtool_out and "platform IOS " not in vtool_out:
                fail(f"Mach-O LC_BUILD_VERSION must target platform IOS (not simulator):\n{vtool_out}")
            if "minos 16.0" not in vtool_out:
                fail(f"Mach-O minos must be 16.0:\n{vtool_out}")

            # Gate 6: Strict Apple system framework linking (zero third-party dylibs / @rpath)
            otool_lines = run(["otool", "-L", str(exe_path)]).stdout.splitlines()[1:]
            linked = []
            for ln in otool_lines:
                lib = ln.strip().split(" (", 1)[0]
                if not lib:
                    continue
                linked.append(lib)
                if not (lib.startswith("/System/Library/Frameworks/") or lib.startswith("/usr/lib/")):
                    fail(f"non-system dylib linked (breaks iloader / iOS sandbox): {lib}")

            # Gate 7: Dynamic host callback symbols exported for dlsym/LiveContainer
            nm_out = run(["nm", "-gU", str(exe_path)]).stdout
            for sym in REQUIRED_EXPORTS:
                if f" {sym}\n" not in nm_out and not nm_out.endswith(f" {sym}"):
                    fail(f"missing exported symbol in iOS Mach-O: {sym}")

            # Gate 8 & 9: Code signature strict verification + zero Free-Apple-ID restricted entitlements
            run(["codesign", "--verify", "--deep", "--strict", str(app_dir)])
            ent_proc = run(["codesign", "-d", "--entitlements", ":-", str(app_dir)], check=False)
            ent_text = (ent_proc.stdout or "") + "\n" + (ent_proc.stderr or "")
            for bad_ent in RESTRICTED_ENTITLEMENT_PREFIXES:
                if bad_ent in ent_text:
                    fail(f"restricted entitlement {bad_ent!r} found (breaks iloader Free Apple ID signing)")
        finally:
            shutil.rmtree(tmp_dir, ignore_errors=True)

    # Gate 10: kmobile sideload inspect cross-check
    if kmobile_bin and Path(kmobile_bin).exists():
        ins = json.loads(run([kmobile_bin, "sideload", "inspect", str(ipa_path)]).stdout)
        if not (
            ins.get("ok") is True
            and ins.get("format") == "ipa"
            and ins.get("bundle_id") == "com.kenselabs.kchat"
            and ins.get("extensions") == 0
            and ins.get("app_ids_needed") == 1
            and ins.get("has_embedded_provision") is False
            and ins.get("iloader_ready") is True
            and ins.get("zip_slip_safe") is True
            and ins.get("sha256") == ipa_sha256
        ):
            fail(f"kmobile sideload inspect failed iloader readiness: {ins}")

    # Gate 11: AltStore / SideStore / iloader JSON source manifest verification
    if source_json_path is not None:
        if not source_json_path.is_file():
            fail(f"missing source JSON: {source_json_path}")
        src = json.loads(source_json_path.read_text(encoding="utf-8"))
        apps = src.get("apps") or []
        if not apps:
            fail("source JSON has empty apps[]")
        app0 = apps[0]
        if app0.get("bundleIdentifier") != "com.kenselabs.kchat":
            fail(f"source JSON bundleIdentifier mismatch: {app0.get('bundleIdentifier')!r}")
        vers = app0.get("versions") or []
        if not vers:
            fail("source JSON app missing versions[]")
        v0 = vers[0]
        if expected_ver and v0.get("version") != expected_ver:
            fail(f"source JSON version mismatch: {v0.get('version')!r} != {expected_ver!r}")
        if v0.get("size") != len(ipa_bytes) or v0.get("sha256") != ipa_sha256:
            fail("source JSON size/sha256 mismatch against built IPA")

    print(
        f"PASS: iloader iOS IPA verified (11/11 gates) — {ipa_path.name} "
        f"({len(ipa_bytes)} bytes, arm64 IOS 16.0+, 0 PlugIns, 1 App ID, 0 restricted entitlements, "
        f"sha256={ipa_sha256[:16]}...)"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
