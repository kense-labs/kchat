#!/usr/bin/env bash
# Build & fail-closed audit a nab138/iloader + SideStore + LiveContainer ready iOS KChat .ipa.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
bash "$ROOT/scripts/ci/stage-kasr.sh" "$ROOT/build/kasr"
export KMOBILE_BUNDLE_FILE="$ROOT/build/kasr/zh.tzf"
cd "$ROOT"

K_BIN="${K_BIN:-/Volumes/GXF-Q-8T/kense/klang/build/k}"
if [ ! -x "$K_BIN" ]; then
    K_BIN="$(command -v k)"
fi
KMOBILE_BIN="${KMOBILE_BIN:-/Volumes/GXF-Q-8T/kense/kmobile/build/kmobile}"
if [ ! -x "$KMOBILE_BIN" ]; then
    KMOBILE_BIN="$(command -v kmobile)"
fi

VERSION="$(sed -n 's/^[[:space:]]*version_name[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' kmobile.kcl | head -n 1)"
VERSION_CODE="$(sed -n 's/^[[:space:]]*version_code[[:space:]]*=[[:space:]]*\([0-9]*\).*/\1/p' kmobile.kcl | head -n 1)"
VERSION="${VERSION:-0.2.19}"
VERSION_CODE="${VERSION_CODE:-219}"

OUT_DIR="$ROOT/dist"
mkdir -p "$OUT_DIR"
IPA_NAME="KChat-v${VERSION}-ios-iloader.ipa"
IPA_OUT="$OUT_DIR/$IPA_NAME"
SHA_OUT="$OUT_DIR/KChat-v${VERSION}-ios-iloader.sha256"
SOURCE_JSON="$OUT_DIR/kchat-iloader-source.json"

echo "[1/3] Building Pure-K arm64 iphoneos iloader IPA (KChat v${VERSION}, build ${VERSION_CODE})..."
export PATH="$(dirname "$K_BIN"):$PATH"
BUILD_OUT="$("$KMOBILE_BIN" build --dir "$ROOT" --target ios-device --release --version "$VERSION" --version-code "$VERSION_CODE")"
echo "$BUILD_OUT"

BUILT_IPA="$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d.get("ok"), d; print(d["artifact"])' "$BUILD_OUT")"
python3 -B "$ROOT/scripts/ci/check-kasr.py" "$BUILT_IPA"
cp -f "$BUILT_IPA" "$IPA_OUT"

SHA256="$(shasum -a 256 "$IPA_OUT" | awk '{print $1}')"
SIZE_BYTES="$(stat -f%z "$IPA_OUT" 2>/dev/null || stat -c%s "$IPA_OUT")"
DATE_ISO="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf '%s  %s\n' "$SHA256" "$IPA_NAME" > "$SHA_OUT"

echo "[2/3] Generating AltStore / SideStore / iloader JSON source manifest..."
python3 - "$SOURCE_JSON" "$VERSION" "$VERSION_CODE" "$IPA_NAME" "$SIZE_BYTES" "$SHA256" "$DATE_ISO" <<'PY'
import json, sys
out_path, ver, vcode, ipa_name, size_bytes, sha256, date_iso = sys.argv[1:8]
dl_url = f"https://github.com/kense-labs/kchat/releases/download/v{ver}/{ipa_name}"
icon_url = "https://raw.githubusercontent.com/kense-labs/kchat/main/assets/kchat-flat.png"
manifest = {
    "name": "KChat Official iOS Sideload Source",
    "identifier": "com.kenselabs.kchat.source",
    "subtitle": "Pure-K iOS Messenger ready for nab138/iloader, SideStore & LiveContainer",
    "description": "Zero-WebView, zero-extension (1 App ID) Pure-K iOS builds of KChat.",
    "website": "https://github.com/kense-labs/kchat",
    "iconURL": icon_url,
    "tintColor": "#1668DC",
    "apps": [
        {
            "name": "KChat",
            "bundleIdentifier": "com.kenselabs.kchat",
            "developerName": "Kense Labs",
            "subtitle": "Connecting Humans & Intelligence",
            "localizedDescription": "Pure-K native iOS messenger with end-to-end Web3 KChat Wallet auth, live translation, voice messages, RTL support, and zero App Extensions (consumes only 1 App ID under iloader / Free Apple ID).",
            "iconURL": icon_url,
            "tintColor": "#1668DC",
            "category": "social",
            "version": ver,
            "versionDate": date_iso,
            "versionDescription": f"KChat v{ver} (build {vcode}) — iloader-compatible arm64 iOS release.",
            "downloadURL": dl_url,
            "size": int(size_bytes),
            "sha256": sha256,
            "minOSVersion": "16.0",
            "versions": [
                {
                    "version": ver,
                    "buildVersion": str(vcode),
                    "date": date_iso,
                    "localizedDescription": f"KChat v{ver} (build {vcode}) — pure arm64 iOS 16+ iloader release.",
                    "downloadURL": dl_url,
                    "size": int(size_bytes),
                    "sha256": sha256,
                    "minOSVersion": "16.0",
                }
            ],
            "appPermissions": {
                "entitlements": [],
                "privacy": {
                    "NSCameraUsageDescription": "KChat needs Camera access to take and share photos.",
                    "NSPhotoLibraryUsageDescription": "KChat needs Photo Library access to share images.",
                    "NSMicrophoneUsageDescription": "KChat needs Microphone access for voice messages.",
                    "NSLocalNetworkUsageDescription": "KChat uses the local network to reach self-hosted gateways."
                }
            }
        }
    ],
    "news": []
}
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(manifest, f, indent=2, ensure_ascii=False)
    f.write("\n")
PY

echo "[3/3] Running fail-closed 11-gate iloader IPA verification..."
python3 "$ROOT/scripts/ci/verify-ios-iloader.py" "$IPA_OUT" \
    --version "$VERSION" \
    --source-json "$SOURCE_JSON" \
    --kmobile "$KMOBILE_BIN"

echo "Built & verified:"
echo "  IPA:    $IPA_OUT ($SIZE_BYTES bytes)"
echo "  SHA256: $SHA_OUT ($SHA256)"
echo "  Source: $SOURCE_JSON"
