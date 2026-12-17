#!/bin/bash
# Exact executable reuse from Git; incremental object reuse from local/CI cache.
set -euo pipefail
cd "$(dirname "$0")"
arch="${1:?architecture}"
lan="${2:?LAN object}"
out="${3:?output executable}"
case "$arch" in arm64|x86_64) ;; *) exit 2;; esac
target="$arch-apple-macos13.0"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
root="${OCP_SWIFT_WORK:-$HOME/Library/Caches/OpenClipboardPro/swift-build}"
jobs="${OCP_SWIFT_JOBS:-2}"
toolkey="$({ printf '%s\n' ocp-swift-incremental-v1 "$target" "$sdk" '-swift-version 5 -O -module-name OpenClipboardPro'; xcrun --sdk macosx swiftc --version; xcrun --sdk macosx --show-sdk-build-version; shasum -a 256 build-swift.sh lan/lan.h; } | shasum -a 256 | awk '{print $1}')"
key="$({ printf '%s\n' "$toolkey"; shasum -a 256 main.swift PhoneManager.swift; shasum -a 256 "$lan" | awk '{print $1}'; } | shasum -a 256 | awk '{print $1}')"
work="$root/$arch/$toolkey"
tracked="$PWD/build-reuse/swift/$arch"
exact="$work/exact"
if [[ "${OCP_STABLE_LOCAL_BUILD:-0}" == 1 ]]; then exact="$work/exact-by-key/$key"; fi
mkdir -p "$work" "$(dirname "$out")"
out="$(cd "$(dirname "$out")" && pwd)/$(basename "$out")"
lan="$(cd "$(dirname "$lan")" && pwd)/$(basename "$lan")"
work="$(cd "$work" && pwd)"
if [[ "${OCP_STABLE_LOCAL_BUILD:-0}" == 1 ]]; then exact="$work/exact-by-key/$key"; else exact="$work/exact"; fi
valid() {
  local d="$1"
  [[ -s "$d/clipboard" && -s "$d/sha256" && "$(cat "$d/key" 2>/dev/null || true)" == "$key" ]] &&
    [[ "$(shasum -a 256 "$d/clipboard" | awk '{print $1}')" == "$(cat "$d/sha256")" ]] &&
    lipo "$d/clipboard" -verify_arch "$arch" >/dev/null 2>&1
}
save_exact() {
  local d="$1"
  mkdir -p "$d"
  cp "$out" "$d/clipboard"
  chmod +x "$d/clipboard"
  printf '%s\n' "$key" > "$d/key"
  shasum -a 256 "$d/clipboard" | awk '{print $1}' > "$d/sha256"
}
if [[ "${OCP_STABLE_LOCAL_BUILD:-0}" == 1 ]] && valid "$exact"; then
  cp "$exact/clipboard" "$out"
  echo "CACHE HIT: Swift executable ($arch)"
elif valid "$tracked"; then
  cp "$tracked/clipboard" "$out"
  echo "SOURCE HIT: Swift executable ($arch)"
  if [[ "${OCP_STABLE_LOCAL_BUILD:-0}" == 1 ]]; then save_exact "$exact"; fi
elif valid "$exact"; then
  cp "$exact/clipboard" "$out"
  echo "CACHE HIT: Swift executable ($arch)"
else
  if [[ "${OCP_STABLE_LOCAL_BUILD:-0}" == 1 ]]; then
    source_dir="$work/stable-source"
    mkdir -p "$source_dir/lan"
    for name in main.swift PhoneManager.swift lan/lan.h; do
      if ! cmp -s "$name" "$source_dir/$name"; then
        cp "$name" "$source_dir/$name"
      else
        echo "CACHE HIT: unchanged source $name"
      fi
    done
    if ! cmp -s "$lan" "$source_dir/lan.o"; then cp "$lan" "$source_dir/lan.o"; fi
    lan="$source_dir/lan.o"
    cd "$source_dir"
  fi
  # Separate object/dependency files for each primary Swift source. The driver
  # decides which sources need recompiling; never reuse mismatched objects blindly.
  python3 - "$work" <<'PY'
import json,pathlib,sys
w=pathlib.Path(sys.argv[1]).resolve()
m={"":{"swift-dependencies":str(w/"master.swiftdeps")}}
for name in ("main.swift","PhoneManager.swift"):
    stem=pathlib.Path(name).stem
    m[name]={"object":str(w/(stem+".o")),"swift-dependencies":str(w/(stem+".swiftdeps"))}
(w/"output-map.json").write_text(json.dumps(m,sort_keys=True))
PY
  args=(-swift-version 5 -O -module-name OpenClipboardPro -sdk "$sdk" -target "$target"
        -import-objc-header lan/lan.h -module-cache-path "$work/modules" -j "$jobs"
        -framework AppKit -framework SwiftUI -framework Carbon -framework ApplicationServices
        -framework ServiceManagement -framework AVFoundation -framework ImageIO)
  echo "BUILD: Swift ($arch, incremental, jobs=$jobs)"
  had_objects=0
  if [[ -s "$work/main.o" && -s "$work/PhoneManager.o" ]]; then
    had_objects=1
    echo "CACHE READY: incremental Swift objects ($arch); compiler validates dependencies"
  fi
  if ! xcrun --sdk macosx swiftc "${args[@]}" -incremental -output-file-map "$work/output-map.json" -emit-executable main.swift PhoneManager.swift "$lan" -Xlinker -lc++ -o "$work/clipboard"; then
    if [[ "$had_objects" == 0 ]]; then exit 1; fi
    echo "Incremental compile failed with restored objects; retrying clean optimized compile ($arch)" >&2
    rm -f "$work/"*.o "$work/"*.swiftdeps "$work/"*.priors "$work/clipboard"
    xcrun --sdk macosx swiftc "${args[@]}" main.swift PhoneManager.swift "$lan" -Xlinker -lc++ -o "$work/clipboard"
  fi
  cp "$work/clipboard" "$out"
  lipo "$out" -verify_arch "$arch"
  save_exact "$exact"
fi
chmod +x "$out"
if [[ "${OCP_STAGE_REUSE:-0}" == 1 ]]; then save_exact "$tracked"; fi
