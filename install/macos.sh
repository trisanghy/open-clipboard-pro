#!/bin/bash
set -euo pipefail
repo=trisanghy/open-clipboard-pro
# Auto selects a verified native DMG for the actual hardware (including Rosetta).
mode="${1:---auto}"
fallback=0
case "$mode" in --auto) mode=--ci; fallback=0 ;; --ci) ;; --universal) ;; *) echo 'Usage: macos.sh [--auto|--ci|--universal]' >&2; exit 2 ;; esac
if [[ "$mode" == --universal ]]; then force_universal=1; mode=--ci; else force_universal=0; fi
work=$(mktemp -d)
mounted=0
stage=""
dest=""
installed=0
cleanup(){
  if [[ -n "$stage" && -d "$stage" ]]; then
    if [[ "$installed" == 0 && -e "$stage/previous.app" ]]; then
      if [[ ! -e "$dest" && ! -L "$dest" ]] && mv "$stage/previous.app" "$dest"; then :
      else echo "Previous application preserved at $stage/previous.app" >&2; stage=""; fi
    fi
    [[ -z "$stage" ]] || rm -rf -- "$stage"
  fi
  if [[ "$mounted" == 1 ]]; then hdiutil detach "$work/mount" >/dev/null 2>&1 || { echo "Unmount $work/mount manually" >&2; return; }; fi
  rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
[[ "$(uname -s)" == Darwin ]] || { echo "macOS required." >&2; exit 1; }
if [[ $(sw_vers -productVersion | cut -d. -f1) -lt 13 ]]; then echo 'macOS 13 or newer required.' >&2; exit 1; fi
if [[ "$mode" == --ci ]]; then
  # Detect physical hardware even when Terminal runs under Rosetta.
  native=x86_64
  if [[ "$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || true)" == 1 || "$(uname -m)" == arm64 ]]; then native=arm64; fi
  echo "Detected Mac: $native"
  # Validate both immutable manifests independently; a broken ARM channel
  # must not prevent a compatible Universal install.
  candidate() {
    local channel="$1" pointer_branch pointer_ref folder revision raw result
    if [[ "$channel" == arm64 ]]; then pointer_branch=updates/ocp-lab-arm64; folder=macos-arm64
    else pointer_branch=updates/ocp-lab-universal; folder=macos; fi
    pointer_ref=$(curl -fsSL --connect-timeout 5 --max-time 10 --proto '=https' --proto-redir '=https' "https://github.com/$repo.git/info/refs?service=git-upload-pack" 2>/dev/null | LC_ALL=C awk -v ref="refs/heads/$pointer_branch" '$2 == ref { print substr($1, length($1)-39); exit }' || true)
    if [[ ! "$pointer_ref" =~ ^[a-f0-9]{40}$ ]]; then pointer_ref="$pointer_branch"; fi
    curl -fsSL --connect-timeout 5 --max-time 15 --proto '=https' --proto-redir '=https' "https://raw.githubusercontent.com/$repo/$pointer_ref/verified-update.json?refresh=$(date +%s)-$-$RANDOM" -o "$work/$channel-pointer.json" || { echo "LAB $channel pointer unavailable; cannot verify latest build." >&2; return 1; }
    revision=$(osascript -l JavaScript - "$work/$channel-pointer.json" <<'JXA'
ObjC.import('Foundation');
function run(a){const p=JSON.parse(ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(a[0],$.NSUTF8StringEncoding,null)));if(p.schema!==1||!/^[a-f0-9]{40}$/.test(p.revision)||!p.preview)throw Error('Invalid verified pointer');return p.revision;}
JXA
    ) || return 1
    [[ "$revision" =~ ^[a-f0-9]{40}$ ]] || return 1
    raw="https://raw.githubusercontent.com/$repo/$revision/$folder"
    curl -fsSL --connect-timeout 5 --max-time 15 --proto '=https' --proto-redir '=https' "$raw/latest.json" -o "$work/$channel-preview.json" || { echo "LAB $channel immutable manifest unavailable." >&2; return 1; }
    result=$(osascript -l JavaScript - "$work/$channel-preview.json" "$work/$channel-pointer.json" "$channel" <<'JXA'
ObjC.import('Foundation');
function run(a){const read=f=>JSON.parse(ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(f,$.NSUTF8StringEncoding,null)));const p=read(a[0]),q=read(a[1]).preview;const wanted=a[2];if(wanted==='arm64'?(p.architecture!=='arm64'||q.architecture!=='arm64'):(p.architecture!==undefined&&p.architecture!=='universal'||q.architecture!==undefined&&q.architecture!=='universal'))throw Error('Architecture mismatch');if(!/^\d+\.\d+\.\d+$/.test(p.version)||!/^[a-f0-9]{64}$/.test(p.sha256)||!/^[a-f0-9]{40}$/.test(p.source_sha)||![p.build,p.run_id,p.run_attempt].every(n=>Number.isSafeInteger(n)&&n>0)||!['version','sha256','source_sha','build','run_id','run_attempt'].every(k=>p[k]===q[k]))throw Error('Invalid or mismatched verified CI metadata');return [p.version,p.sha256,p.source_sha,p.build,p.run_attempt].join('\n');}
JXA
    ) || return 1
    printf '%s\n%s\n' "$result" "$raw/OpenClipboardPro-$channel.dmg" > "$work/$channel-candidate.tmp" || return 1
    mv "$work/$channel-candidate.tmp" "$work/$channel-candidate"
  }
  candidate universal & universal_pid=$!
  if [[ "$native" == arm64 && "$force_universal" == 0 ]]; then candidate arm64 & arm_pid=$!; else arm_pid=""; fi
  failed=0
  wait "$universal_pid" || failed=1
  if [[ -n "$arm_pid" ]]; then wait "$arm_pid" || failed=1; fi
  if [[ "$failed" == 1 ]]; then echo "Cannot establish latest verified LAB build; refusing older fallback. Retry later." >&2; exit 1; fi
  # Numeric version/build comparison; on equal builds choose smaller native ARM64.
  channel=$(osascript -l JavaScript - "$work" <<'JXA'
ObjC.import('Foundation');
function choose(arm,universal){
  if(!arm&&!universal)throw Error('No verified compatible macOS build');
  if(!universal)return 'arm64';
  if(!arm)return 'universal';
  const rank=x=>x[0].split('.').map(Number).concat([Number(x[3]),Number(x[4])]);
  const a=rank(arm),b=rank(universal);
  for(let i=0;i<a.length;i++){if(a[i]!==b[i])return a[i]>b[i]?'arm64':'universal';}
  return 'arm64';
}
function run(a){
  function read(c){const p=a[0]+'/'+c+'-candidate';if(!$.NSFileManager.defaultManager.fileExistsAtPath(p))return null;return ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(p,$.NSUTF8StringEncoding,null)).trim().split('\n');}
  return choose(read('arm64'),read('universal'));
}
JXA
  )
  [[ "$channel" == universal || ( "$channel" == arm64 && "$native" == arm64 && "$force_universal" == 0 ) ]]
  result="$work/$channel-candidate"
  tag="v$(sed -n '1p' "$result")"
  sha=$(sed -n '2p' "$result")
  source=$(sed -n '3p' "$result")
  build=$(sed -n '4p' "$result")
  url=$(sed -n '6p' "$result")
  echo "Latest verified LAB / downloading $channel: $tag build $build commit $source"

else
# Use the public API by default. CI may supply an optional GitHub token.
api="https://api.github.com/repos/$repo/releases/latest?fresh=$(date +%s)"
headers=(-H 'Accept: application/vnd.github+json' -H 'Cache-Control: no-cache')
if [[ -n "${OCP_GITHUB_TOKEN:-}" ]]; then
  status=$(curl -sS --retry 2 "${headers[@]}" -H "Authorization: Bearer $OCP_GITHUB_TOKEN" -o "$work/release.json" -w '%{http_code}' "$api")
  if [[ "$status" == 401 || "$status" == 403 || "$status" == 404 ]]; then
    status=$(curl -sS --retry 2 "${headers[@]}" -o "$work/release.json" -w '%{http_code}' "$api")
  fi
else
  status=$(curl -sS --retry 2 "${headers[@]}" -o "$work/release.json" -w '%{http_code}' "$api")
fi
case "$status" in
  200) ;;
  403|429) echo "GitHub API access/rate limit (HTTP $status). Try again later or use the official Release download and verify SHA-256." >&2; exit 1 ;;
  404) if [[ "$fallback" == 1 ]]; then echo "No Stable release; using verified branch DMG."; /bin/bash "$0" --ci; exit $?; fi; echo "No official stable release available (HTTP 404)." >&2; exit 1 ;;
  *) echo "Release metadata request failed (HTTP $status)." >&2; exit 1 ;;
esac
if [[ "$fallback" == 1 ]] && [[ "$(/usr/bin/osascript -l JavaScript - "$work/release.json" <<'JXA'
ObjC.import("Foundation");
function run(a){const r=JSON.parse(ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(a[0],$.NSUTF8StringEncoding,null)));return !r.draft&&!r.prerelease&&!r.assets.some(x=>x.name==="OpenClipboardPro-universal.dmg")?"missing":"present";}
JXA
)" == missing ]]; then echo "No compatible Stable DMG; using verified branch DMG."; /bin/bash "$0" --ci; exit $?; fi
result=$(osascript -l JavaScript - "$work/release.json" <<'JXA'
ObjC.import('Foundation');
function run(a){
 const r=JSON.parse(ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(a[0],$.NSUTF8StringEncoding,null)));
 if(r.draft||r.prerelease||!/^v?\d+\.\d+\.\d+$/.test(r.tag_name))throw Error('No stable release');
 const x=r.assets.find(x=>x.name==='OpenClipboardPro-universal.dmg');
 if(!x||!/^sha256:[a-f0-9]{64}$/.test(x.digest||''))throw Error('Verified release asset unavailable');
 return [x.browser_download_url,x.digest.slice(7),r.tag_name].join('\n');
}
JXA
)
url=$(printf '%s\n' "$result" | sed -n '1p')
sha=$(printf '%s\n' "$result" | sed -n '2p')
tag=$(printf '%s\n' "$result" | sed -n '3p')
[[ "$url" == "https://github.com/$repo/releases/download/$tag/OpenClipboardPro-universal.dmg" && "$sha" =~ ^[a-f0-9]{64}$ ]]
fi
curl -fSL --retry 2 "$url" -o "$work/app.dmg"
[[ $(shasum -a 256 "$work/app.dmg" | awk '{print $1}') == "$sha" ]] || { echo 'Checksum mismatch' >&2; exit 1; }
hdiutil verify "$work/app.dmg"
mkdir "$work/mount"
hdiutil attach "$work/app.dmg" -readonly -nobrowse -mountpoint "$work/mount" >/dev/null
mounted=1
app="$work/mount/Open Clipboard Pro.app"
codesign --verify --deep --strict "$app"
native=x86_64
if [[ "$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || true)" == 1 || "$(uname -m)" == arm64 ]]; then native=arm64; fi
/usr/bin/lipo "$app/Contents/MacOS/OpenClipboardPro" -verify_arch "$native"
name="Open Clipboard Pro.app"
id=com.openclipboardpro.mac
plist="$app/Contents/Info.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")" == "$id" ]] || { echo "Bundle identifier mismatch." >&2; exit 1; }
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")" == "${tag#v}" ]] || { echo "Version mismatch." >&2; exit 1; }
if [[ "$mode" == --ci ]]; then
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")" == "$build" ]]
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :OpenClipboardCommit' "$plist")" == "${source:0:7}" ]]
fi
# Preserve the location of an existing installation; never create a second copy.
system="/Applications/$name"
user="$HOME/Applications/$name"
if [[ ( -e "$system" || -L "$system" ) && ( -e "$user" || -L "$user" ) ]]; then
  echo "Two installations exist. Quit the app and remove the obsolete duplicate before updating." >&2
  exit 1
elif [[ -e "$system" || -L "$system" ]]; then folder=/Applications
elif [[ -e "$user" || -L "$user" ]]; then folder="$HOME/Applications"
elif [[ -w /Applications ]]; then folder=/Applications
else folder="$HOME/Applications"; mkdir -p "$folder"; fi
[[ -d "$folder" && -w "$folder" ]] || { echo "Application folder is not writable." >&2; exit 1; }
dest="$folder/$name"
[[ ! -L "$dest" ]] || { echo "Refusing symbolic link." >&2; exit 1; }
if [[ -e "$dest" ]]; then
  [[ -f "$dest/Contents/Info.plist" && "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$dest/Contents/Info.plist")" == "$id" ]] || { echo "Refusing to replace unrelated application." >&2; exit 1; }
fi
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
stage=$(mktemp -d "$folder/.ocp-install.XXXXXX")
ditto "$app" "$stage/new.app"
codesign --verify --deep --strict "$stage/new.app"
# The downloaded DMG and app have already been verified.
# Remove only the quarantine attribute on this staged application.
/usr/bin/xattr -dr com.apple.quarantine "$stage/new.app" 2>/dev/null || true
migrated=0
old_info=""
if [[ -d "$dest" ]]; then old_info=$(/usr/bin/codesign -dv --verbose=4 "$dest" 2>&1); fi
# Stable artifacts are ad-hoc signed. Keep an existing certificate identity
# through the shared signing policy, and allow verified ad-hoc installs only
# when there is no certificate identity to preserve.
incoming_info=$(/usr/bin/codesign -dv --verbose=4 "$stage/new.app" 2>&1)
if [[ -z "${OCP_SIGN_IDENTITY:-}" ]] && printf '%s\n' "$incoming_info" | grep -q '^Signature=adhoc$' &&
   { [[ ! -e "$dest" ]] || printf '%s\n' "$old_info" | grep -q '^Signature=adhoc$'; }; then
  echo 'Using verified ad-hoc signature. macOS may request privacy consent.'
else
  ocp_preserve_signing "$dest" "$stage/new.app" "$stage"
fi
new_info=$(/usr/bin/codesign -dv --verbose=4 "$stage/new.app" 2>&1)
if ! printf '%s\n' "$new_info" | grep -q '^Signature=adhoc$' && ! printf '%s\n' "$new_info" | grep -q '^Authority='; then
  echo 'Unrecognized application signature; previous application retained.' >&2; exit 1
fi
if printf '%s\n' "$old_info" | grep -q '^Signature=adhoc$' && ! printf '%s\n' "$new_info" | grep -q '^Signature=adhoc$'; then
  migrated=1
fi
if [[ "$mode" == --ci && -d "$dest" ]]; then
  oldVersion=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$dest/Contents/Info.plist")
  oldBuild=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$dest/Contents/Info.plist")
  oldSource=$(/usr/libexec/PlistBuddy -c 'Print :OpenClipboardCommit' "$dest/Contents/Info.plist")
  oldChannel=$(/usr/libexec/PlistBuddy -c 'Print :OpenClipboardChannel' "$dest/Contents/Info.plist" 2>/dev/null || true)
  oldDisplay=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$dest/Contents/Info.plist" 2>/dev/null || true)
  if [[ "$oldChannel" != lab && "$oldDisplay" != "Open Clipboard Pro LAB" && "$oldDisplay" != "Open Clipboard Pro Experimental" ]]; then
    echo 'Switch existing installation to LAB? Clipboard and settings will be retained. [y/N]'
    read -r consent </dev/tty
    [[ "$consent" == y || "$consent" == Y ]] || exit 1
    verdict=newer
  else
  verdict=$(osascript -l JavaScript - "$oldVersion" "${tag#v}" "$oldBuild" "$build" "$oldSource" "${source:0:7}" <<'JXA'
function run(a){let x=a[0].split('.').map(Number),y=a[1].split('.').map(Number);for(let i=0;i<3;i++){if(x[i]>y[i])return 'older';if(x[i]<y[i])return 'newer';}if(a[4]===a[5]|| (a[4]!=='local'&&Number(a[2])>=Number(a[3])))return 'same';return 'newer';}
JXA
)
  fi
  # Permit reinstallation of the exact same verified build once to migrate
  # its signing identity. Never use migration as a reason to downgrade.
  if [[ "$verdict" != newer ]]; then
    if [[ "$migrated" == 1 && "$oldVersion" == "${tag#v}" && "$oldBuild" == "$build" && "$oldSource" == "${source:0:7}" ]]; then
      echo 'Migrating current verified build to persistent signing.'
    else
      echo 'Already current or candidate is older.'; open "$dest"; exit 0
    fi
  fi
fi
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
ocp_stop_for_update "$dest" || { echo 'Could not stop the installed app; existing application retained.' >&2; exit 1; }
if /usr/bin/pgrep -u "$(/usr/bin/id -u)" -x OpenClipboardPro >/dev/null; then
  echo 'Another Open Clipboard Pro process is running; existing application retained.' >&2; exit 1
fi
if [[ -e "$dest" ]]; then mv "$dest" "$stage/previous.app"; fi
mv "$stage/new.app" "$dest"
if ! /usr/bin/codesign --verify --deep --strict "$dest"; then
  mv "$dest" "$stage/failed.app"
  if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$dest"; /usr/bin/open "$dest" || true; fi
  exit 1
fi
# Relaunch the verified replacement before deleting the backup.
if ! /usr/bin/open "$dest"; then
  mv "$dest" "$stage/failed.app"
  if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$dest"; /usr/bin/open "$dest" || true; fi
  echo "Could not relaunch the new version; previous application restored where available." >&2
  exit 1
fi
installed=1
echo "Installed $tag: $dest"
if [[ "$migrated" == 1 ]]; then echo "Signing migration complete. macOS may ask for consent once; future compatible signed updates reuse this identity."; fi
shortcut="$HOME/Desktop/$name"
if [[ -d "$HOME/Desktop" && ! -e "$shortcut" && ! -L "$shortcut" ]]; then
  ln -s "$dest" "$shortcut" || echo "Desktop shortcut not created."
fi
# Allow incoming LAN connections for this application when the macOS firewall is on.
fw=/usr/libexec/ApplicationFirewall/socketfilterfw
if [[ -x "$fw" ]] && "$fw" --getglobalstate 2>/dev/null | /usr/bin/grep -qi 'enabled'; then
  if ! "$fw" --getappblocked "$dest" 2>/dev/null | /usr/bin/grep -qi 'allowed'; then
    if [[ -t 0 || -r /dev/tty ]]; then
      if /usr/bin/sudo "$fw" --add "$dest" && /usr/bin/sudo "$fw" --unblockapp "$dest"; then
        echo 'Firewall access enabled for Open Clipboard Pro.'
      else
        echo 'Firewall permission was not granted. Check Firewall settings if LAN sharing is blocked.' >&2
      fi
    else
      echo 'Firewall permission requires an interactive terminal.' >&2
    fi
  fi
fi
echo 'Existing privacy consent is preserved. macOS requires your approval for Accessibility and Input Monitoring.'

