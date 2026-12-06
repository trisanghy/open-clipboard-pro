#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo 'This app requires macOS.'; exit 1; fi
if ! xcrun --find swiftc >/dev/null 2>&1; then xcode-select --install || true; echo 'Install Command Line Tools, then run this installer again.'; exit 1; fi
version="$(sw_vers -productVersion | cut -d. -f1)"
if (( version < 13 )); then echo 'macOS 13 or newer is required.'; exit 1; fi
work="$(mktemp -d "${TMPDIR:-/tmp}/openclipboard-build.XXXXXX")"
trap 'rm -rf "$work"' EXIT
# Verify the SwiftUI macro toolchain before doing the expensive build.
# Newer SDKs implement @State as a macro; standalone CLT may lack its plugin.
arch="$(uname -m)"
target="$arch-apple-macos13.0"
cat > "$work/SwiftUIProbe.swift" <<'SWIFT'
import SwiftUI
struct SwiftUIProbe: View {
    @State private var count = 0
    var body: some View { Button("Probe") { count += 1 } }
}
SWIFT
probe_swiftui() {
  xcrun --sdk macosx swiftc -swift-version 5 -sdk "$sdk" -target "$target" "$@" -typecheck "$work/SwiftUIProbe.swift" >"$work/swiftui-probe.log" 2>&1
}
select_toolchain() {
  sdk="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)" || return 1
  plugin=""
  if probe_swiftui; then return 0; fi
  local developer candidate
  developer="$(xcode-select -p 2>/dev/null)" || return 1
  for candidate in "$developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" "$developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib"; do
    [[ -f "$candidate" ]] || continue
    if probe_swiftui -Xfrontend -load-plugin-library -Xfrontend "$candidate"; then
      plugin="$candidate"
      return 0
    fi
  done
  return 1
}
if ! select_toolchain; then
  selected=0
  for developer in /Applications/Xcode*.app/Contents/Developer "$HOME"/Applications/Xcode*.app/Contents/Developer; do
    [[ -d "$developer" ]] || continue
    export DEVELOPER_DIR="$developer"
    if select_toolchain; then selected=1; break; fi
  done
  if [[ "$selected" != 1 ]]; then
    echo 'SwiftUI compiler preflight failed. Select a compatible full Xcode installation and retry.' >&2
    echo 'Standalone Command Line Tools may be missing SwiftUIMacros on newer macOS SDKs.' >&2
    echo 'If Xcode is already installed, open it once to finish setup.' >&2
    if [[ -f "$work/swiftui-probe.log" ]]; then cat "$work/swiftui-probe.log" >&2; fi
    exit 1
  fi
fi
echo "SwiftUI toolchain: $(xcrun --sdk macosx --find swiftc)"
echo "macOS SDK: $sdk"
app="$work/Open Clipboard Pro.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/AppIcon.iconset"
cp Info.plist "$app/Contents/Info.plist"
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" AppIcon.png --out "$work/AppIcon.iconset/icon_${n}x${n}.png" >/dev/null
  sips -z "$((n*2))" "$((n*2))" AppIcon.png --out "$work/AppIcon.iconset/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$work/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
echo "Building Open Clipboard Pro for $arch..."
xcrun --sdk macosx clang++ -std=c++17 -O2 -isysroot "$sdk" -target "$target" -c lan/lan.cpp -o "$work/lan.o"
set --
if [[ -n "$plugin" ]]; then set -- -Xfrontend -load-plugin-library -Xfrontend "$plugin"; fi
xcrun --sdk macosx swiftc -swift-version 5 -O -sdk "$sdk" -target "$target" "$@" -import-objc-header lan/lan.h "$work/lan.o" -Xlinker -lc++ main.swift -o "$app/Contents/MacOS/OpenClipboardPro" -framework AppKit -framework SwiftUI -framework Carbon -framework ApplicationServices -framework ServiceManagement
codesign --force --sign - "$app"
codesign --verify --strict "$app"
mkdir -p "$HOME/Applications"
dest="$HOME/Applications/Open Clipboard Pro.app"
if [[ -d "$dest" ]]; then
  osascript -e 'if application id "com.openclipboardpro.mac" is running then tell application id "com.openclipboardpro.mac" to quit' >/dev/null 2>&1 || true
  sleep 1
  mv "$dest" "$work/Previous.app"
fi
if ! ditto "$app" "$dest"; then
  if [[ -d "$work/Previous.app" ]]; then rm -rf "$dest"; mv "$work/Previous.app" "$dest"; fi
  exit 1
fi
/usr/bin/open "$dest"
sleep 3
if ! /usr/bin/pgrep -x OpenClipboardPro >/dev/null; then
  echo 'Application exited after launch. Starting executable directly to capture the error…'
  "$dest/Contents/MacOS/OpenClipboardPro" &
  pid=$!
  sleep 3
  if ! kill -0 "$pid" 2>/dev/null; then wait "$pid" || true; echo 'Application did not remain running.'; exit 1; fi
fi
/usr/bin/open "$dest"
echo "Installed and process detected: $dest"
