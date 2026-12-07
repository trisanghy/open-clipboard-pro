#!/bin/bash
set -Eeuo pipefail
repo=trisanghy/open-clipboard-pro
name=OpenClipboardPro-universal.dmg
log="$HOME/Library/Logs/OpenClipboardPro-preview.log"
mkdir -p "$(dirname "$log")"
exec > >(tee "$log") 2>&1
work=$(/usr/bin/mktemp -d "$TMPDIR/openclipboard.XXXXXX")
mounted=0; pid=''
cleanup(){
  rc=${1:-$?}; trap - EXIT
  if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi
  if [[ "$mounted" == 1 ]]; then /usr/bin/hdiutil detach "$work/mount" >/dev/null 2>&1 || { echo "Khong thao duoc DMG: $work/mount"; exit 1; }; fi
  rm -rf -- "$work"
  if [[ "$rc" != 0 ]]; then echo "Loi; nhat ky: $log"; /usr/bin/open -a TextEdit "$log" || true; fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT TERM
if /usr/bin/pgrep -x OpenClipboardPro >/dev/null; then echo 'Hay thoat Open Clipboard Pro dang chay roi mo lai.'; exit 1; fi
fetch(){ /usr/bin/curl -fsSL --connect-timeout 10 --max-time 45 --retry 1 -H 'Cache-Control: no-cache' "$1" -o "$2"; }
json(){ /usr/bin/osascript -l JavaScript - "$@"; }
# Preview only: no Release lookup, no old-repository fallback, no cached local DMG.
echo 'Nguon: trisanghy/open-clipboard-pro / CI preview-builds'
echo 'Tim ban macOS CI da dong goi moi nhat (khong can Release)...'
fetch "https://api.github.com/repos/$repo/git/ref/heads/preview-builds?ts=$(date +%s)" "$work/ref.json" || { echo 'Khong xac minh duoc nhanh CI; dung lai, khong mo ban cu.'; exit 1; }
tip=$(json "$work/ref.json" <<'JXA'
ObjC.import('Foundation');
function run(a){return JSON.parse(ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(a[0],$.NSUTF8StringEncoding,null))).object.sha;}
JXA
)
[[ "$tip" =~ ^[a-f0-9]{40}$ ]] || { echo 'CI ref khong hop le'; exit 1; }
base="https://raw.githubusercontent.com/$repo/$tip/macos"
fetch "$base/latest.json" "$work/latest.json"
result=$(json "$work/latest.json" <<'JXA'
ObjC.import('Foundation');
function run(a){var o=JSON.parse(ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(a[0],$.NSUTF8StringEncoding,null)));return [o.run_id,o.run_attempt,o.sha256,o.source_sha,o.build,o.version].join(' ');}
JXA
)
[[ "$result" =~ ^([0-9]+)[[:space:]]([0-9]+)[[:space:]]([a-f0-9]{64})[[:space:]]([a-f0-9]{40})[[:space:]]([0-9]+)[[:space:]]([0-9]+\.[0-9]+\.[0-9]+)$ ]] || { echo 'Thong tin build CI khong hop le'; exit 1; }
run=${BASH_REMATCH[1]}; attempt=${BASH_REMATCH[2]}; digest=${BASH_REMATCH[3]}; source=${BASH_REMATCH[4]}; expected_build=${BASH_REMATCH[5]}; expected_version=${BASH_REMATCH[6]}
url="$base/$name"
echo "Ban CI moi nhat da dong goi: v$expected_version - build $expected_build - ${source:0:7}"
echo "Build dang tai: $run/$attempt (ci)"
/usr/bin/curl -fL --connect-timeout 15 --max-time 180 --retry 2 "$url" -o "$work/$name"
actual=$(/usr/bin/shasum -a 256 "$work/$name" | /usr/bin/awk '{print $1}')
[[ "$actual" == "$digest" ]] || { echo 'SHA256 khong khop'; exit 1; }
mkdir "$work/mount"
/usr/bin/hdiutil attach "$work/$name" -readonly -nobrowse -mountpoint "$work/mount" >/dev/null
mounted=1
app="$work/Open Clipboard Pro.app"
/usr/bin/ditto "$work/mount/Open Clipboard Pro.app" "$app"
/usr/bin/hdiutil detach "$work/mount" >/dev/null
mounted=0
/usr/bin/codesign --verify --deep --strict "$app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist")
actual_source=$(/usr/libexec/PlistBuddy -c 'Print :OpenClipboardCommit' "$app/Contents/Info.plist")
[[ "$version" == "$expected_version" && "$build" == "$expected_build" && "$actual_source" == "${source:0:7}" ]] || { echo 'Phien ban trong DMG khong khop metadata CI'; exit 1; }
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
    if ! printf '%s\n' "$info" | grep -q '^Signature=adhoc
"$app/Contents/MacOS/OpenClipboardPro" --temporary &
pid=$!
sleep 3
if ! kill -0 "$pid" 2>/dev/null; then wait "$pid" || true; pid=''; echo 'App tu thoat khi khoi dong'; exit 1; fi
wait "$pid"; pid=''
; then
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
      if ! printf '%s\n' "$info" | grep -q '^Signature=adhoc
"$app/Contents/MacOS/OpenClipboardPro" --temporary &
pid=$!
sleep 3
if ! kill -0 "$pid" 2>/dev/null; then wait "$pid" || true; pid=''; echo 'App tu thoat khi khoi dong'; exit 1; fi
wait "$pid"; pid=''
; then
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

# Persistent mode is explicit: temporary mode remains disposable.
if [[ "${1:-}" == --persistent ]]; then
  export OCP_REQUIRE_PERSISTENT_SIGNING=1
  system="/Applications/Open Clipboard Pro.app"
  user="$HOME/Applications/Open Clipboard Pro.app"
  if [[ ( -e "$system" || -L "$system" ) && ( -e "$user" || -L "$user" ) ]]; then
    echo 'Duplicate installations; remove obsolete copy first.' >&2; exit 1
  elif [[ -e "$system" || -L "$system" ]]; then dest="$system"
  else mkdir -p "$HOME/Applications"; dest="$user"; fi
  [[ ! -L "$dest" && -w "$(dirname "$dest")" ]] || exit 1
  stage=$(mktemp -d "$(dirname "$dest")/.ocp-preview.XXXXXX")
  # Preserve the previous app on error, including interruption.
  persistent_cleanup() {
    rc=$?; trap - EXIT
    if [[ -d "$stage/previous.app" ]]; then
      if [[ "$rc" == 0 ]]; then rm -rf "$stage"
      else
        if [[ -e "$dest" ]]; then mv "$dest" "$stage/failed.app" || true; fi
        if [[ ! -e "$dest" ]]; then mv "$stage/previous.app" "$dest" || true; fi
        echo "Recovery files: $stage" >&2
      fi
    elif [[ "$rc" == 0 ]]; then rm -rf "$stage"; fi
    cleanup "$rc"
  }
  trap persistent_cleanup EXIT
  ditto "$app" "$stage/new.app"
  ocp_preserve_signing "$dest" "$stage/new.app" "$stage"
  if /usr/bin/pgrep -x OpenClipboardPro >/dev/null; then echo "Quit Open Clipboard Pro first." >&2; exit 1; fi
  if [[ -e "$dest" ]]; then mv "$dest" "$stage/previous.app"; fi
  mv "$stage/new.app" "$dest"
  codesign --verify --deep --strict "$dest"
  /usr/bin/open "$dest"
  sleep 4
  /usr/bin/pgrep -x OpenClipboardPro >/dev/null
  echo "Installed persistent Preview: $dest"
  exit 0
fi
echo 'Temporary mode: macOS permissions may not survive new builds. Use --persistent to retain an installed signing identity.'

echo "Dang mo v$version - build $build - $actual_source"
"$app/Contents/MacOS/OpenClipboardPro" --temporary &
pid=$!
sleep 3
if ! kill -0 "$pid" 2>/dev/null; then wait "$pid" || true; pid=''; echo 'App tu thoat khi khoi dong'; exit 1; fi
wait "$pid"; pid=''
