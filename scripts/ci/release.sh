#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
if [ -z "${KACT_BIN:-}" ]; then
  if [ -x "$ROOT/../kact/build/kact" ]; then
    KACT_BIN="$ROOT/../kact/build/kact"
  else
    KACT_BIN="$(command -v kact || echo /Volumes/GXF-Q-8T/kense/kact/build/kact)"
  fi
fi
KACT_CONCURRENCY="${KACT_CONCURRENCY:-1}"
export KACT_BIN
if [ -z "${K_BIN:-}" ]; then
  if [ -x "$ROOT/../klang/build/k" ]; then
    K_BIN="$ROOT/../klang/build/k"
  else
    K_BIN="k"
  fi
fi
export K_BIN
VM_NAME="${KCHAT_LINUX_RUNNER:-krun-arm64}"

BUMP_VER=""
DRY_RUN=0
SKIP_TESTS=0
KEEP_VM=0
PUBLISH=0
INCLUDE_ANDROID=0
TARGETS="darwin-arm64,darwin-x64,linux-arm64,linux-x64,win32-arm64,win32-x64"

usage() {
  cat <<'EOF'
Usage: scripts/ci/release.sh [options]
  --bump X.Y.Z      Bump version across all KChat manifests/scripts + `k lock`
  --targets CSV     Comma-separated targets (default: all 6 arches)
  --dry-run         Validate kact DAG, version consistency & signing without building
  --skip-tests      Skip checks for a local build only
  --android         Build and attach signed Android APK/AAB artifacts
  --keep-vm         Leave krun-arm64 running after build completes
  --publish         Commit, tag vX.Y.Z, push origin/main & create GitHub Release
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --bump) BUMP_VER="${2:?missing version}"; shift 2 ;;
    --targets) TARGETS="${2:?missing targets}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --skip-tests) SKIP_TESTS=1; shift ;;
    --android) INCLUDE_ANDROID=1; shift ;;
    --keep-vm) KEEP_VM=1; shift ;;
    --publish) PUBLISH=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

if [ "$PUBLISH" = 1 ] && [ "$SKIP_TESTS" = 1 ]; then
  echo "[release] --publish requires all release checks" >&2
  exit 2
fi

cd "$ROOT"
T_START=$(date +%s)

bump_version() {
  local new_v="$1"
  if ! printf '%s' "$new_v" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'; then
    echo "[release] ERROR: invalid SemVer: $new_v" >&2
    exit 1
  fi
  local cur_v
  cur_v="$(sed -n 's/^[[:space:]]*version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/k.kcl" | head -n 1)"
  if [ "$cur_v" = "$new_v" ]; then
    echo "[release] version already $new_v"
    return 0
  fi
  python3 - "$ROOT" "$new_v" <<'PY'
import re, sys, pathlib
root = pathlib.Path(sys.argv[1])
v = sys.argv[2]
rules = [
    ("k.kcl", r'(?m)^([ \t]+version\s*=\s*")[^"]+(")', rf'\g<1>{v}\2'),
    ("assets/Info.plist", r'(<key>CFBundle(?:ShortVersionString|Version)</key><string>)[^<]+(</string>)', rf'\g<1>{v}\2'),
    ("server/domain/types.k", r'(const KCHAT_VERSION\s*=\s*")[^"]+(")', rf'\g<1>{v}\2'),
    ("server/interfaces/connect_gateway.k", r'(\\"version\\":\\")[^\\]+(\\")', rf'\g<1>{v}\2'),
    ("src/domain/release_info.k", r'(const APP_VERSION\s*=\s*")[^"]+(")', rf'\g<1>{v}\2'),
    ("kmobile.kcl", r'(?m)^([ \t]+version_name\s*=\s*")[^"]+(")', rf'\g<1>{v}\2'),
    ("scripts/ci/build-android.sh", r'(VERSION="\$\{VERSION:-)[^}]+(\}")', rf'\g<1>{v}\2'),
    ("scripts/ci/build-linux.sh", r'(VERSION="\$\{VERSION:-)[^}]+(\}")', rf'\g<1>{v}\2'),
    ("scripts/ci/build-macos.sh", r'(VERSION="\$\{VERSION:-)[^}]+(\}")', rf'\g<1>{v}\2'),
    ("scripts/ci/build-windows.sh", r'(VERSION="\$\{VERSION:-)[^}]+(\}")', rf'\g<1>{v}\2'),
    ("scripts/ci/verify-pull.sh", r'(VERSION="\$\{VERSION:-)[^}]+(\}")', rf'\g<1>{v}\2'),
]
for rel, pat, rep in rules:
    p = root / rel
    txt = p.read_text(encoding="utf-8")
    nxt, n = re.subn(pat, rep, txt)
    assert n >= 1, f"version pattern not matched in {rel}"
    p.write_text(nxt, encoding="utf-8")
parts = [int(x) for x in v.split("-")[0].split(".")[:3]]
vcode = parts[0] * 10000 + parts[1] * 100 + parts[2]
km_p = root / "kmobile.kcl"
km_txt = km_p.read_text(encoding="utf-8")
km_nxt, km_n = re.subn(r'(?m)^([ \t]+version_code\s*=\s*)[0-9]+', rf'\g<1>{vcode}', km_txt)
assert km_n >= 1, "version_code pattern not matched in kmobile.kcl"
km_p.write_text(km_nxt, encoding="utf-8")
PY
  "$K_BIN" lock
  echo "[release] bumped version $cur_v -> $new_v"
}

if [ -n "$BUMP_VER" ]; then
  bump_version "$BUMP_VER"
fi

VERSION="$(sed -n 's/^[[:space:]]*version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/k.kcl" | head -n 1)"
[ -n "$VERSION" ] || { echo "[release] ERROR: could not read version from k.kcl" >&2; exit 1; }
echo "[release] KChat v${VERSION} targets=${TARGETS} dry_run=${DRY_RUN} publish=${PUBLISH}"

# Preflight checks
[ -x "$KACT_BIN" ] || { echo "[release] ERROR: kact binary not found: $KACT_BIN" >&2; exit 1; }
if [ "$PUBLISH" = "1" ] && ! command -v gh >/dev/null 2>&1; then
  echo "[release] ERROR: gh CLI required for --publish" >&2
  exit 1
fi
if [ "$INCLUDE_ANDROID" = "1" ]; then
  KMOBILE_BIN="${KMOBILE_BIN:-$ROOT/../kmobile/build/kmobile}"
  ANDROID_SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
  BUILD_TOOLS_DIR="${ANDROID_BUILD_TOOLS:-$(ls -d "$ANDROID_SDK"/build-tools/* 2>/dev/null | sort -V | tail -n 1)}"
  JDK21_HOME="${JDK21_HOME:-/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home}"
  [ -x "$KMOBILE_BIN" ] || { echo "[release] ERROR: kmobile binary not found: $KMOBILE_BIN" >&2; exit 1; }
  [ -d "$BUILD_TOOLS_DIR" ] || { echo "[release] ERROR: Android SDK build-tools not found under $ANDROID_SDK" >&2; exit 1; }
  [ -x "$JDK21_HOME/bin/java" ] || { echo "[release] ERROR: OpenJDK 21 not found at $JDK21_HOME" >&2; exit 1; }
fi
if printf '%s' "$TARGETS" | grep -q 'darwin-' && [ "${REQUIRE_MACOS_SIGNED:-1}" = "1" ]; then
  if [ -f "$HOME/.config/kense-signing/env.sh" ]; then
    # shellcheck disable=SC1091
    source "$HOME/.config/kense-signing/env.sh"
  fi
  SIGN_ID="${MACOS_SIGN_IDENTITY:-${APPLE_SIGNING_IDENTITY:-Developer ID Application: Lijin Zhu (5L9P7TS6DM)}}"
  security find-identity -v -p codesigning 2>/dev/null | grep -Fq "$SIGN_ID" || {
    echo "[release] ERROR: missing macOS signing identity: $SIGN_ID" >&2
    exit 1
  }
fi

T_TEST_0=$(date +%s)
if [ "$SKIP_TESTS" = "0" ]; then
  if [ "$PUBLISH" = 1 ]; then
    make K="$K_BIN" K_BIN="$K_BIN" release-check
    python3 -B scripts/test_desktop_update.py
    python3 -B -u scripts/test_admin_browser.py
    if [ "$INCLUDE_ANDROID" = 1 ]; then
      make K="$K_BIN" K_BIN="$K_BIN" KMOBILE="$KMOBILE_BIN" android-live
    fi
  else
    make K="$K_BIN" check
    make K="$K_BIN" test
  fi
fi
T_TEST_1=$(date +%s)

if [ "$DRY_RUN" = "1" ]; then
  "$KACT_BIN" build --project kchat --release-version "$VERSION" --mode signed --targets "$TARGETS" --concurrency "$KACT_CONCURRENCY" --dir "$ROOT" --dry-run --wait
  echo "[release] DRY-RUN PASS (elapsed $(( $(date +%s) - T_START ))s)"
  exit 0
fi

# Pin a verified local resource for all build runners and archive checks.
bash "$ROOT/scripts/ci/stage-kasr.sh" "$ROOT/build/kasr"
export KCHAT_KASR_MODEL="$ROOT/build/kasr/zh.tzf"

NEED_VM=0
if printf '%s' "$TARGETS" | grep -qE 'linux-|win32-'; then
  NEED_VM=1
fi

VM_STARTED_BY_US=0
cleanup() {
  if [ "$VM_STARTED_BY_US" = "1" ] && [ "$KEEP_VM" = "0" ]; then
    echo "[release] stopping $VM_NAME ..."
    "$KACT_BIN" vm stop "$VM_NAME" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

T_VM_0=$(date +%s)
if [ "$NEED_VM" = "1" ]; then
  VM_READY=0
  if "$KACT_BIN" vm probe "$VM_NAME" 2>/dev/null | grep -qE '"sshTcpReachable":true|"sshReady":true'; then
    VM_READY=1
  else
    VM_STARTED_BY_US=1
  fi
  if [ "$VM_READY" = "0" ]; then
    "$KACT_BIN" vm start "$VM_NAME" --ram auto --wait
  fi
  "$KACT_BIN" vm ssh "$VM_NAME" -- 'if [ ! -f /swapfile ]; then fallocate -l 16G /swapfile && chmod 600 /swapfile && mkswap /swapfile; fi; swapon /swapfile >/dev/null 2>&1 || true; ip link set eth0 up; if ! ip -4 addr show eth0 | grep -q "inet "; then dhcpcd -4 -w --timeout 20 eth0; fi; getent hosts www.sqlite.org >/dev/null'
  bash scripts/ci/stage-c.sh
elif printf '%s' "$TARGETS" | grep -q 'darwin-x64'; then
  STAGE_LOCAL_ONLY=1 bash scripts/ci/stage-c.sh
fi
T_VM_1=$(date +%s)

T_BUILD_0=$(date +%s)
"$KACT_BIN" build --project kchat --release-version "$VERSION" --mode signed --targets "$TARGETS" --concurrency "$KACT_CONCURRENCY" --dir "$ROOT" --wait
T_BUILD_1=$(date +%s)

T_ANDROID_0=$(date +%s)
if [ "$INCLUDE_ANDROID" = "1" ]; then
  VERSION="$VERSION" K_BIN="$K_BIN" KMOBILE_BIN="$KMOBILE_BIN" \
    ANDROID_HOME="$ANDROID_SDK" ANDROID_BUILD_TOOLS="$BUILD_TOOLS_DIR" JDK21_HOME="$JDK21_HOME" \
    bash scripts/ci/build-android.sh
fi
T_ANDROID_1=$(date +%s)

# Verify artifacts & generate SHA256SUMS
bash "$ROOT/scripts/ci/verify-gui.sh" "$ROOT/dist" "$VERSION" "$TARGETS"
DIST="$ROOT/dist"
# Verify the delivered bytes before writing checksums or publishing. A
# previously cached installer can contain the right executable but no model.
IFS=, read -ra desktop_targets <<<"$TARGETS"
for target in "${desktop_targets[@]}"; do
  base="KChat-v$VERSION-$target"
  case "$target" in
    darwin-*)
      tar -xzOf "$DIST/$base.tar.gz" KChat.app/Contents/Resources/kasr/zh.tzf | cmp - "$KCHAT_KASR_MODEL"
      ;;
    linux-*)
      deb_arch="${target#linux-}"
      if [ "$deb_arch" = x64 ]; then deb_arch=amd64; fi
      dpkg-deb --fsys-tarfile "$DIST/kchat_${VERSION}_$deb_arch.deb" |
        tar -xOf - ./usr/share/kchat/kasr/zh.tzf | cmp - "$KCHAT_KASR_MODEL"
      tar -xzOf "$DIST/$base.tar.gz" "kchat-v$VERSION-$target/kasr/zh.tzf" | cmp - "$KCHAT_KASR_MODEL"
      ;;
    win32-*)
      seven="$(command -v 7zz || command -v 7z)"
      "$seven" x -so "$DIST/$base-setup.exe" kasr/zh.tzf | cmp - "$KCHAT_KASR_MODEL"
      unzip -p "$DIST/$base.zip" "$base/kasr/zh.tzf" | cmp - "$KCHAT_KASR_MODEL"
      ;;
    *) echo "[release] unexpected desktop target: $target" >&2; exit 1 ;;
  esac
  echo "[release] $target bundled KASR weights verified"
done
FILES=()
printf '%s' "$TARGETS" | grep -q 'darwin-arm64' && FILES+=("KChat-v${VERSION}-darwin-arm64.dmg" "KChat-v${VERSION}-darwin-arm64.tar.gz")
printf '%s' "$TARGETS" | grep -q 'darwin-x64'   && FILES+=("KChat-v${VERSION}-darwin-x64.dmg" "KChat-v${VERSION}-darwin-x64.tar.gz")
printf '%s' "$TARGETS" | grep -q 'linux-arm64'  && FILES+=("kchat_${VERSION}_arm64.deb" "KChat-v${VERSION}-linux-arm64.tar.gz")
printf '%s' "$TARGETS" | grep -q 'linux-x64'    && FILES+=("kchat_${VERSION}_amd64.deb" "KChat-v${VERSION}-linux-x64.tar.gz")
printf '%s' "$TARGETS" | grep -q 'win32-arm64'  && FILES+=("KChat-v${VERSION}-win32-arm64-setup.exe" "KChat-v${VERSION}-win32-arm64.zip")
printf '%s' "$TARGETS" | grep -q 'win32-x64'    && FILES+=("KChat-v${VERSION}-win32-x64-setup.exe" "KChat-v${VERSION}-win32-x64.zip")
if [ "$INCLUDE_ANDROID" = "1" ]; then
  FILES+=("KChat-v${VERSION}-android-universal.apk" "KChat-v${VERSION}-android-arm64.apk" "KChat-v${VERSION}-android.aab" "KChat-v${VERSION}-android.sha256")
fi

(
  cd "$DIST"
  for f in "${FILES[@]}"; do
    test -s "$f" || { echo "[release] ERROR: missing artifact dist/$f" >&2; exit 1; }
  done
  shasum -a 256 "${FILES[@]}" > SHA256SUMS
  shasum -a 256 -c SHA256SUMS
)

T_PUB_0=$(date +%s)
if [ "$PUBLISH" = "1" ]; then
  if [ -n "$(git status --porcelain)" ]; then
    git add -A
    git commit -m "release(v${VERSION}): cross-platform 6-arch release"
  fi
  git fetch origin main
  # A post-build rebase can tag code that was never tested or packaged.
  # On a feature branch, the local main ref may also be behind the build.
  git merge-base --is-ancestor origin/main HEAD || {
    echo "[release] origin/main advanced. Integrate it and rebuild before publishing." >&2
    exit 1
  }
  git tag -a "v${VERSION}" -m "KChat v${VERSION}"
  git push --atomic origin HEAD:refs/heads/main "refs/tags/v${VERSION}"
  UPLOAD_ARGS=()
  for f in "${FILES[@]}"; do UPLOAD_ARGS+=("$DIST/$f"); done
  UPLOAD_ARGS+=("$DIST/SHA256SUMS")
  gh release create "v${VERSION}" --verify-tag --repo kense-labs/kchat \
    --title "KChat v${VERSION}" --generate-notes "${UPLOAD_ARGS[@]}"
fi
T_END=$(date +%s)

echo "[release] DONE v${VERSION}: check/test=$((T_TEST_1 - T_TEST_0))s | vm+stage=$((T_VM_1 - T_VM_0))s | build=$((T_BUILD_1 - T_BUILD_0))s | android=$((T_ANDROID_1 - T_ANDROID_0))s | publish=$((T_END - T_PUB_0))s | total=$((T_END - T_START))s"
