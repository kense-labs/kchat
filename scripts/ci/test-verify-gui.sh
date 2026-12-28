#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/verify-gui.sh"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

expect_client() {
  local expected=$1 target=$2 actual=reject
  printf '%s\0' "${@:3}" > "$tmp/client"
  if check_client "$target" "$tmp/client" 2>"$tmp/diagnostic"; then actual=accept; fi
  if [[ $actual != "$expected" ]]; then
    cat "$tmp/diagnostic" >&2
    echo "Expected $expected, got $actual for $*" >&2
    exit 1
  fi
}

vulkan=(vkCreateGraphicsPipelines vkCmdDraw)
expect_client reject win32-x64 SDL_CreateGPUDevice D3D12CreateDevice
expect_client reject win32-x64 SDL_CreateGPUDevice vkCreateInstance
expect_client accept win32-x64 D3D12CreateDevice D3D12SerializeRootSignature
expect_client accept win32-arm64 "${vulkan[@]}"
expect_client reject linux-x64 XOpenDisplay vkCreateInstance
expect_client reject linux-x64 "${vulkan[@]}"
expect_client accept linux-x64 XOpenDisplay "${vulkan[@]}"
expect_client accept linux-arm64 wl_display_connect "${vulkan[@]}"
echo "GUI backend guard: 8 cases passed"
