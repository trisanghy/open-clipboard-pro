#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo 'This app requires macOS.'; exit 1; fi
if ! xcrun --find swiftc >/dev/null 2>&1; then xcode-select --install || true; echo 'Install Command Line Tools, then run this installer again.'; exit 1; fi
version="$(sw_vers -productVersion | cut -d. -f1)"
if (( version < 13 )); then echo 'macOS 13 or newer is required.'; exit 1; fi
work="$(mktemp -d "${TMPDIR:-/tmp}/openclipboard-build.XXXXXX")"
trap 'rm -rf "$work"' EXIT
# The app uses StateObject-backed view state, not the SwiftUI State macro.
arch="$(uname -m)"
target="${arch}-apple-macos13.0"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
echo "SwiftUI toolchain: $(xcrun --sdk macosx --find swiftc)"
echo "macOS SDK: $sdk"
app="$work/Open Clipboard Pro.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/AppIcon.iconset"
cp Info.plist "$app/Contents/Info.plist"
if [[ -n "${OCP_AUTO_INSTALL_SHA:-}" ]]; then
  [[ "$OCP_AUTO_INSTALL_SHA" =~ ^[0-9a-f]{40}$ && "$(git rev-parse HEAD)" == "$OCP_AUTO_INSTALL_SHA" && "$(git branch --show-current)" == experiment/self-optimize && -z "$(git status --porcelain)" ]] || { echo 'Auto-install requires the exact clean experimental checkout.' >&2; exit 1; }
  /usr/libexec/PlistBuddy -c "Set :OpenClipboardCommit ${OCP_AUTO_INSTALL_SHA:0:7}" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :OCPInstalledSourceSHA string $OCP_AUTO_INSTALL_SHA" "$app/Contents/Info.plist"
  export OCP_REQUIRE_PERSISTENT_SIGNING=1
fi
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" AppIcon.png --out "$work/AppIcon.iconset/icon_${n}x${n}.png" >/dev/null
  sips -z "$((n*2))" "$((n*2))" AppIcon.png --out "$work/AppIcon.iconset/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$work/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
echo "Building Open Clipboard Pro for $arch..."
xcrun --sdk macosx clang++ -std=c++17 -O2 -isysroot "$sdk" -target "$target" -c lan/lan.cpp -o "$work/lan.o"
xcrun --sdk macosx swiftc -swift-version 5 -O -sdk "$sdk" -target "$target" -import-objc-header lan/lan.h "$work/lan.o" -Xlinker -lc++ main.swift -o "$app/Contents/MacOS/OpenClipboardPro" -framework AppKit -framework SwiftUI -framework Carbon -framework ApplicationServices -framework ServiceManagement
codesign --force --sign - "$app"
codesign --verify --strict "$app"
# Preserve the location of an existing installation.
system="/Applications/Open Clipboard Pro.app"
user="$HOME/Applications/Open Clipboard Pro.app"
if [[ ( -e "$system" || -L "$system" ) && ( -e "$user" || -L "$user" ) ]]; then
  echo 'Two installations exist; remove the obsolete duplicate before updating.' >&2; exit 1
elif [[ -e "$system" || -L "$system" ]]; then
  dest="$system"
else
  mkdir -p "$HOME/Applications"
  dest="$user"
fi
[[ -w "$(dirname "$dest")" && ! -L "$dest" ]] || { echo 'Installation location is not writable or is a symlink.' >&2; exit 1; }
# Keep macOS privacy identity across updates without modifying TCC or Keychain.
# All incoming artifacts must be independently verified before calling this.
ocp_preserve_signing() {
  local old="$1" new="$2" scratch="$3"
  local identity="${OCP_SIGN_IDENTITY:-}" prior="" prior_dr="" new_dr="" info="" identities=""
  local plist=/usr/libexec/PlistBuddy
  local bundle=com.openclipboardpro.mac
  [[ -d "$new" && ! -L "$new" ]] || return 1
  [[ "$("$plist" -c 'Print :CFBundleIdentifier' "$new/Contents/Info.plist")" == "$bundle" ]] || return 1
  /usr/bin/codesign --verify --deep --strict "$new" || return 1
  if [[ -e "$old" || -L "$old" ]]; then
    [[ -d "$old" && ! -L "$old" ]] || return 1
    [[ "$("$plist" -c 'Print :CFBundleIdentifier' "$old/Contents/Info.plist")" == "$bundle" ]] || return 1
    /usr/bin/codesign --verify --deep --strict "$old" || return 1
    info=$(/usr/bin/codesign -dv --verbose=4 "$old" 2>&1) || return 1
    if ! printf '%s\n' "$info" | grep -q '^Signature=adhoc$'; then
      prior_dr=$(/usr/bin/codesign -d -r- "$old" 2>&1 | sed -n 's/^designated => //p')
      [[ -n "$prior_dr" ]] || { echo 'Cannot read previous designated requirement.' >&2; return 1; }
      # A distribution-signed replacement may already share the old identity.
      if [[ -z "$identity" ]] && /usr/bin/codesign --verify --strict -R="$prior_dr" "$new" 2>/dev/null; then
        new_dr=$(/usr/bin/codesign -d -r- "$new" 2>&1 | sed -n 's/^designated => //p')
        if [[ -n "$new_dr" ]] && /usr/bin/codesign --verify --strict -R="$new_dr" "$old" 2>/dev/null; then
          echo 'OCP_SIGNING_IDENTITY_PRESERVED (compatible existing signature)'
          return 0
        fi
      fi
      /usr/bin/codesign -d --extract-certificates="$scratch/ocp-prior-cert-" "$old" >/dev/null 2>&1 || return 1
      [[ -s "$scratch/ocp-prior-cert-0" ]] || { echo 'Cannot read previous signing certificate.' >&2; return 1; }
      prior=$(/usr/bin/shasum -a 1 "$scratch/ocp-prior-cert-0" | awk '{print toupper($1)}')
      [[ "$prior" =~ ^[0-9A-F]{40}$ ]] || return 1
      if [[ -n "$identity" && "$(printf '%s' "$identity" | tr '[:lower:]' '[:upper:]')" != "$prior" ]]; then
        echo 'Refusing to change an existing persistent signing identity.' >&2; return 1
      fi
      identity="$prior"
      # Never replace an unrelated certificate-signed app with a locally
      # re-signed foreign package. Our current CI artifacts are ad-hoc.
      info=$(/usr/bin/codesign -dv --verbose=4 "$new" 2>&1) || return 1
      if ! printf '%s\n' "$info" | grep -q '^Signature=adhoc$'; then
        echo 'Incoming certificate-signed package does not match the existing identity.' >&2; return 1
      fi
    fi
  fi
  if [[ -z "$identity" ]]; then
    if [[ "${OCP_REQUIRE_PERSISTENT_SIGNING:-0}" == 1 ]]; then
      echo 'Persistent signing requires a valid local code-signing identity (OCP_SIGN_IDENTITY); existing app retained.' >&2
      /usr/bin/security find-identity -v -p codesigning >&2 || true
      return 1
    fi
    echo 'No persistent local identity requested. Ad-hoc builds may require privacy permissions again.'
    echo 'For first migration, set OCP_SIGN_IDENTITY to your own valid code-signing certificate SHA-1.'
    return 0
  fi
  [[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]] || { echo 'OCP_SIGN_IDENTITY must be a 40-character certificate SHA-1.' >&2; return 1; }
  identity=$(printf '%s' "$identity" | tr '[:lower:]' '[:upper:]')
  identities=$(/usr/bin/security find-identity -v -p codesigning) || return 1
  printf '%s\n' "$identities" | awk -v wanted="$identity" '$2==wanted{found=1} END{exit !found}' || {
    echo 'Signing identity unavailable; existing application retained. No ad-hoc downgrade.' >&2; return 1;
  }
  # OCP is a single executable bundle; no nested executable frameworks.
  /usr/bin/codesign --force --sign "$identity" "$new" || return 1
  /usr/bin/codesign --verify --deep --strict "$new" || return 1
  new_dr=$(/usr/bin/codesign -d -r- "$new" 2>&1 | sed -n 's/^designated => //p')
  [[ -n "$new_dr" ]] || return 1
  if [[ -n "$prior_dr" ]]; then
    /usr/bin/codesign --verify --strict -R="$prior_dr" "$new" || return 1
    /usr/bin/codesign --verify --strict -R="$new_dr" "$old" || return 1
    echo 'OCP_SIGNING_IDENTITY_PRESERVED (mutually compatible designated requirements)'
  else
    echo 'OCP_PERSISTENT_SIGNING_ENABLED; macOS may request consent once for the new identity.'
  fi
}
# Stage on the installation volume; never delete the old app on interruption.
stage=$(mktemp -d "$(dirname "$dest")/.ocp-build.XXXXXX")
committed=0; moved_new=0
finish() {
  local rc=$?
  trap - EXIT INT TERM
  if [[ "$committed" == 1 ]]; then
    rm -rf "$stage" "$work"
  else
    if [[ "$moved_new" == 1 && -d "$dest" ]]; then
      if /usr/bin/pgrep -x OpenClipboardPro >/dev/null; then
        echo "Quit the replacement; recovery files retained in $stage" >&2
        rm -rf "$work"; exit 1
      fi
      mv "$dest" "$stage/failed.app" || true
    fi
    if [[ -d "$stage/Previous.app" && ! -e "$dest" ]]; then
      mv "$stage/Previous.app" "$dest" || true
    fi
    if [[ -d "$stage/Previous.app" || -d "$stage/failed.app" ]]; then
      echo "Recovery files: $stage" >&2
    else rm -rf "$stage"; fi
    rm -rf "$work"
  fi
  exit "$rc"
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
ditto "$app" "$stage/new.app"
ocp_preserve_signing "$dest" "$stage/new.app" "$stage"
if [[ -n "${OCP_AUTO_INSTALL_SHA:-}" ]]; then
  # Never replace the installed app with a superseded build or a lower version.
  tip=$(/usr/bin/perl -e 'alarm shift; exec @ARGV or die "exec: $!"' 20 /usr/bin/git ls-remote --exit-code https://github.com/trisanghy/open-clipboard-pro.git refs/heads/experiment/self-optimize | /usr/bin/awk '{print $1}')
  [[ "$tip" == "$OCP_AUTO_INSTALL_SHA" ]] || { echo 'Auto-install deferred: remote HEAD changed.' >&2; exit 46; }
  if [[ -d "$dest" ]]; then
    oldversion=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$dest/Contents/Info.plist")
    newversion=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$stage/new.app/Contents/Info.plist")
    python3 - "$oldversion" "$newversion" <<'PY'
import re,sys
a,b=sys.argv[1:]
assert all(re.fullmatch(r"\d+(?:\.\d+){1,3}",v) for v in (a,b)), "Unexpected version format"
def version(v):return tuple((list(map(int,v.split(".")))+[0]*4)[:4])
assert version(b)>=version(a), "Refusing automatic downgrade"
PY
  fi
fi
if [[ -d "$dest" ]]; then
  osascript -e 'if application id "com.openclipboardpro.mac" is running then tell application id "com.openclipboardpro.mac" to quit' >/dev/null 2>&1 || true
  for ((i=0;i<50;i++)); do
    if ! /usr/bin/pgrep -x OpenClipboardPro >/dev/null; then break; fi
    sleep .2
  done
fi
if /usr/bin/pgrep -x OpenClipboardPro >/dev/null; then echo 'Quit Open Clipboard Pro before updating.' >&2; exit 1; fi
if [[ -d "$dest" ]]; then mv "$dest" "$stage/Previous.app"; fi
mv "$stage/new.app" "$dest"
moved_new=1
/usr/bin/codesign --verify --deep --strict "$dest"
if [[ -n "${OCP_AUTO_INSTALL_SHA:-}" ]]; then /usr/bin/open -g "$dest"; else /usr/bin/open "$dest"; fi
sleep 4
/usr/bin/pgrep -x OpenClipboardPro >/dev/null || { echo "App exited; restoring previous version." >&2; exit 1; }
committed=1
echo "Installed and process detected: $dest"
