#!/bin/bash
# Reuse only an exact first-party object with a matching source, SDK, compiler and checksum.
set -euo pipefail
cd "$(dirname "$0")"
arch="${1:?architecture required}"
out="${2:?output path required}"
case "$arch" in arm64|x86_64) ;; *) exit 2;; esac
target="$arch-apple-macos13.0"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
key="$({ printf '%s\n' ocp-lan-v1 "$target" "$sdk" '-std=c++17 -O2'; xcrun --sdk macosx clang++ --version; xcrun --sdk macosx --show-sdk-build-version; shasum -a 256 lan/lan.cpp lan/lan.h build-lan.sh; } | shasum -a 256 | awk '{print $1}')"
tracked="build-reuse/lan/$arch"
cache="${OCP_LAN_CACHE:-$HOME/Library/Caches/OpenClipboardPro/lan}/$arch/$key"
valid() {
  local dir="$1"
  [[ -s "$dir/lan.o" && -s "$dir/sha256" && "$(cat "$dir/key" 2>/dev/null || true)" == "$key" ]] &&
    [[ "$(shasum -a 256 "$dir/lan.o" | awk '{print $1}')" == "$(cat "$dir/sha256")" ]] &&
    lipo "$dir/lan.o" -verify_arch "$arch" >/dev/null 2>&1
}
mkdir -p "$(dirname "$out")"
if valid "$cache"; then
  cp "$cache/lan.o" "$out"
  echo "CACHE HIT: native LAN bridge ($arch)"
elif valid "$tracked"; then
  cp "$tracked/lan.o" "$out"
  echo "SOURCE HIT: native LAN bridge ($arch)"
  mkdir -p "$cache"
  cp "$out" "$cache/lan.o"
  printf '%s\n' "$key" > "$cache/key"
  shasum -a 256 "$out" | awk '{print $1}' > "$cache/sha256"
else
  echo "BUILD: native LAN bridge ($arch)"
  xcrun --sdk macosx clang++ -std=c++17 -O2 -isysroot "$sdk" -target "$target" -c lan/lan.cpp -o "$out"
  lipo "$out" -verify_arch "$arch"
  mkdir -p "$cache"
  cp "$out" "$cache/lan.o"
  printf '%s\n' "$key" > "$cache/key"
  shasum -a 256 "$out" | awk '{print $1}' > "$cache/sha256"
fi
if [[ "${OCP_STAGE_REUSE:-0}" == 1 ]]; then
  mkdir -p "$tracked"
  cp "$out" "$tracked/lan.o"
  printf '%s\n' "$key" > "$tracked/key"
  shasum -a 256 "$out" | awk '{print $1}' > "$tracked/sha256"
fi
