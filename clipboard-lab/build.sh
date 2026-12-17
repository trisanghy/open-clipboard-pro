#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo 'This app requires macOS.'; exit 1; fi
if ! xcrun --find swiftc >/dev/null 2>&1; then xcode-select --install || true; echo 'Install Command Line Tools, then run this installer again.'; exit 1; fi
version="$(sw_vers -productVersion | cut -d. -f1)"
if (( version < 13 )); then echo 'macOS 13 or newer is required.'; exit 1; fi
cache_root="$HOME/Library/Caches/OpenClipboardPro"
mkdir -p "$cache_root"
chmod 700 "$cache_root"
lock="$cache_root/local-build.lock"
if ! mkdir "$lock" 2>/dev/null; then
  echo "Another local build is active (or left a lock): $lock" >&2
  echo 'Only remove the lock after confirming no build is running.' >&2
  exit 1
fi
work=""
trap 'if [[ -n "$work" ]]; then rm -rf "$work"; fi; rmdir "$lock"' EXIT
work="$(mktemp -d "${TMPDIR:-/tmp}/openclipboard-build.XXXXXX")"
export OCP_STABLE_LOCAL_BUILD=1
export OCP_SWIFT_WORK="${OCP_SWIFT_WORK:-$cache_root/swift-build}"
export OCP_LAN_CACHE="${OCP_LAN_CACHE:-$cache_root/lan}"
echo "Local build cache: $cache_root"
# The app uses StateObject-backed view state, not the SwiftUI State macro.
arch="$(uname -m)"
target="${arch}-apple-macos13.0"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
echo "SwiftUI toolchain: $(xcrun --sdk macosx --find swiftc)"
echo "macOS SDK: $sdk"
app="$work/Open Clipboard Pro.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/AppIcon.iconset"
cp Info.plist "$app/Contents/Info.plist"
icon_key="$({ shasum -a 256 AppIcon.png; xcrun --sdk macosx --show-sdk-build-version; sw_vers -buildVersion; } | shasum -a 256 | awk '{print $1}')"
icon_cache="$cache_root/icons/$icon_key"
icon_source_key="$(shasum -a 256 AppIcon.png | awk '{print $1}')"
icon_out="$app/Contents/Resources/AppIcon.icns"
if [[ -s "$icon_cache/AppIcon.icns" && -s "$icon_cache/sha256" && "$(shasum -a 256 "$icon_cache/AppIcon.icns" | awk '{print $1}')" == "$(cat "$icon_cache/sha256")" ]]; then
  cp "$icon_cache/AppIcon.icns" "$icon_out"
  echo 'CACHE HIT: application icon'
elif [[ -s AppIcon.icns && "$(cat AppIcon.icns.source-sha256 2>/dev/null || true)" == "$icon_source_key" ]]; then
  cp AppIcon.icns "$icon_out"
  echo 'SOURCE HIT: application icon'
else
  echo 'BUILD: application icon'
  for n in 16 32 128 256 512; do
    sips -z "$n" "$n" AppIcon.png --out "$work/AppIcon.iconset/icon_${n}x${n}.png" >/dev/null
    sips -z "$((n*2))" "$((n*2))" AppIcon.png --out "$work/AppIcon.iconset/icon_${n}x${n}@2x.png" >/dev/null
  done
  iconutil -c icns "$work/AppIcon.iconset" -o "$icon_out"
fi
mkdir -p "$icon_cache"
cp "$icon_out" "$icon_cache/AppIcon.icns"
shasum -a 256 "$icon_cache/AppIcon.icns" | awk '{print $1}' > "$icon_cache/sha256"
# Local builds use source-vendored archives if present; never silently download at launch.
if [[ -d vendor/cloudflared/2026.12.0 ]] && (cd vendor/cloudflared/2026.12.0 && shasum -a 256 -c SHA256SUMS.txt); then
  mkdir -p "$app/Contents/Resources/cloudflared"
  cp -R vendor/cloudflared/2026.12.0 "$app/Contents/Resources/cloudflared/"
  echo "SOURCE HIT: verified Cloudflared archives"
fi
echo "Building Open Clipboard Pro for $arch..."
bash build-lan.sh "$arch" "$work/lan.o"
bash build-swift.sh "$arch" "$work/lan.o" "$app/Contents/MacOS/OpenClipboardPro"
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
        if [[ "$new_dr" == "$prior_dr" ]] && /usr/bin/codesign --verify --strict -R="$new_dr" "$old" 2>/dev/null; then
          info=$(/usr/bin/codesign -dv --verbose=4 "$new" 2>&1) || return 1
          if printf '%s\n' "$info" | grep -q '^Authority=' && ! printf '%s\n' "$info" | grep -q '^Signature=adhoc$'; then
            echo 'OCP_SIGNING_IDENTITY_PRESERVED (same designated requirement)'
            return 0
          fi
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
    # For first installation or one-time migration, use a unique valid Apple
    # development/distribution identity already present in the user's Keychain.
    # Never create trust settings, access private key bytes, or modify TCC.
    identities=$(/usr/bin/security find-identity -v -p codesigning) || return 1
    local candidates="" count=0
    candidates=$(printf '%s\n' "$identities" | awk '/"(Apple Development|Developer ID Application|Apple Distribution|Mac Developer): / && $2 ~ /^[0-9A-Fa-f]+$/ && length($2)==40 {print toupper($2)}' | sort -u)
    count=$(printf '%s\n' "$candidates" | awk 'NF{n++} END{print n+0}')
    if [[ "$count" == 1 ]]; then
      identity="$candidates"
      echo "OCP_SELECTED_EXISTING_APPLE_SIGNING_IDENTITY"
    elif [[ "$count" -gt 1 ]]; then
      echo 'Multiple valid Apple signing identities. Set OCP_SIGN_IDENTITY to the fingerprint of your preferred certificate. Existing app retained.' >&2
      return 1
    else
      echo 'No valid Apple code-signing identity found. Installation stopped; no ad-hoc application will be installed.' >&2
      return 1
    fi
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
  info=$(/usr/bin/codesign -dv --verbose=4 "$new" 2>&1) || return 1
  if printf '%s\n' "$info" | grep -q '^Signature=adhoc$' || ! printf '%s\n' "$info" | grep -q '^Authority='; then
    echo 'Refusing non-certificate-signed installation.' >&2; return 1
  fi
  new_dr=$(/usr/bin/codesign -d -r- "$new" 2>&1 | sed -n 's/^designated => //p')
  [[ -n "$new_dr" ]] || return 1
  if [[ -n "$prior_dr" ]]; then
    [[ "$prior_dr" == "$new_dr" ]] || { echo 'Designated requirement changed; refusing update.' >&2; return 1; }
    /usr/bin/codesign --verify --strict -R="$prior_dr" "$new" || return 1
    /usr/bin/codesign --verify --strict -R="$new_dr" "$old" || return 1
    echo 'OCP_SIGNING_IDENTITY_PRESERVED (mutually compatible designated requirements)'
  else
    echo 'OCP_PERSISTENT_SIGNING_ENABLED; macOS may request consent once for the new identity.'
  fi
}
# Match only the executable inside this installation, owned by the current user.
ocp_target_pids() {
  local executable="$1/Contents/MacOS/OpenClipboardPro" owner
  owner=$(/usr/bin/id -u)
  /bin/ps -axww -o pid=,uid=,comm= | /usr/bin/awk -v owner="$owner" -v executable="$executable" '{
    pid=$1; uid=$2; sub(/^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+/,"")
    if(uid==owner && $0==executable) print pid
  }'
}
ocp_stop_for_update() {
  local target="$1" only_pid="${2:-}" pid signal i helper_pid
  local pids
  pids=$(ocp_target_pids "$target") || return 1
  if [[ -n "$only_pid" ]]; then
    pids=$(printf '%s\n' "$pids" | /usr/bin/awk -v pid="$only_pid" '$0==pid')
  fi
  [[ -n "$pids" ]] || return 0
  # Request a normal quit through AppKit, not Apple Events (no Automation prompt).
  if [[ -z "$only_pid" ]]; then
    /usr/bin/osascript -l JavaScript - "$target" <<'JXA' >/dev/null 2>&1 &
ObjC.import('AppKit');
function run(a) {
  const apps=$.NSRunningApplication.runningApplicationsWithBundleIdentifier('com.openclipboardpro.mac');
  for(let i=0;i<Number(apps.count);i++){
    const app=apps.objectAtIndex(i);
    if(ObjC.unwrap(app.bundleURL.path)===a[0]) app.terminate;
  }
}
JXA
    helper_pid=$!
  fi
  for ((i=0;i<40;i++)); do
    local remaining
    remaining=$(ocp_target_pids "$target") || return 1
    if [[ -n "$only_pid" ]]; then remaining=$(printf '%s\n' "$remaining" | /usr/bin/awk -v pid="$only_pid" '$0==pid'); fi
    if [[ -z "$remaining" ]]; then
      if [[ -n "${helper_pid:-}" ]]; then /bin/kill "$helper_pid" 2>/dev/null || true; wait "$helper_pid" 2>/dev/null || true; fi
      return 0
    fi
    /bin/sleep .2
  done
  if [[ -n "${helper_pid:-}" ]]; then /bin/kill "$helper_pid" 2>/dev/null || true; wait "$helper_pid" 2>/dev/null || true; fi
  for signal in TERM KILL; do
    echo "Open Clipboard Pro did not quit; stopping the installed process ($signal)."
    for pid in $pids; do
      # Revalidate owner and executable immediately before signaling.
      if ocp_target_pids "$target" | /usr/bin/grep -Fxq "$pid"; then /bin/kill "-$signal" "$pid" 2>/dev/null || true; fi
    done
    for ((i=0;i<25;i++)); do
      local remaining
      remaining=$(ocp_target_pids "$target") || return 1
      if [[ -n "$only_pid" ]]; then remaining=$(printf '%s\n' "$remaining" | /usr/bin/awk -v pid="$only_pid" '$0==pid'); fi
      [[ -n "$remaining" ]] || return 0
      /bin/sleep .2
    done
  done
  return 1
}
ocp_preserve_signing "$dest" "$app" "$work"
if [[ -d "$dest" ]]; then
  ocp_stop_for_update "$dest" || { echo 'Could not stop installed app; existing app retained.' >&2; exit 1; }
  if /usr/bin/pgrep -u "$(/usr/bin/id -u)" -x OpenClipboardPro >/dev/null; then echo 'Another instance is running.' >&2; exit 1; fi
  mv "$dest" "$work/Previous.app"
fi
if ! ditto "$app" "$dest" || ! /usr/bin/codesign --verify --deep --strict "$dest"; then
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
  if ! kill -0 "$pid" 2>/dev/null; then
    wait "$pid" || true
    echo 'Application did not remain running.' >&2
    if [[ -d "$work/Previous.app" ]]; then
      rm -rf "$dest"; mv "$work/Previous.app" "$dest"; /usr/bin/open "$dest" || true
    fi
    exit 1
  fi
fi
/usr/bin/open "$dest"
echo "Installed and process detected: $dest"
