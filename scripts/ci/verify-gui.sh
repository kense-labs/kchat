#!/usr/bin/env bash
# Check the shipped client, including builds that reuse cached SDL archives.
# These dynamic lookup names are specific to the pinned SDL backends. This
# rejects backend-free builds but cannot establish driver support at runtime.
set -euo pipefail
export LC_ALL=C

check_client() {
  local target=$1 client=$2
  test -s "$client" || { echo "Missing client: $client" >&2; return 1; }
  case "$target" in
    win32-*)
      if grep -aFq D3D12CreateDevice "$client" && grep -aFq D3D12SerializeRootSignature "$client"; then
        return 0
      fi
      ;;
    linux-*)
      if ! grep -aEq 'XOpenDisplay|wl_display_connect' "$client"; then
        echo "$target: missing X11/Wayland window backend" >&2
        return 1
      fi
      ;;
    *) echo "Unknown GUI target: $target" >&2; return 1 ;;
  esac
  if ! grep -aFq vkCreateGraphicsPipelines "$client" || ! grep -aFq vkCmdDraw "$client"; then
    echo "$target: missing SDL GPU backend, rebuild native libraries before packaging" >&2
    return 1
  fi
}

if [[ ${BASH_SOURCE[0]} != "$0" ]]; then return 0; fi
dist=${1:?dist directory required}
version=${2:?version required}
targets=${3:?targets required}
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
IFS=, read -ra list <<< "$targets"
for target in "${list[@]}"; do
  base="KChat-v$version-$target"
  case "$target" in
    win32-x64|win32-arm64)
      seven=$(command -v 7zz || command -v 7z)
      "$seven" x -so "$dist/$base-setup.exe" kchat.exe > "$tmp/installed"
      unzip -p "$dist/$base.zip" "$base/kchat.exe" > "$tmp/portable"
      ;;
    linux-x64|linux-arm64)
      arch=${target#linux-}
      if [[ $arch == x64 ]]; then arch=amd64; fi
      dpkg-deb --fsys-tarfile "$dist/kchat_${version}_$arch.deb" |
        tar -xOf - ./usr/bin/kchat > "$tmp/installed"
      tar -xOf "$dist/$base.tar.gz" "kchat-v$version-$target/kchat" > "$tmp/portable"
      ;;
    darwin-arm64|darwin-x64) continue ;;
    *) echo "Unknown GUI target: $target" >&2; exit 1 ;;
  esac
  cmp "$tmp/installed" "$tmp/portable"
  check_client "$target" "$tmp/installed"
  echo "$target: identical installed and portable GUI clients, backend markers present"
done
