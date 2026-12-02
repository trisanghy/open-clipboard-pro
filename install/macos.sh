#!/bin/bash
set -euo pipefail
repo=trisanghy/open-clipboard-pro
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
if pgrep -x OpenClipboardPro >/dev/null; then echo 'Quit Open Clipboard Pro before updating.' >&2; exit 1; fi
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
  404) echo "No official stable release available (HTTP 404)." >&2; exit 1 ;;
  *) echo "Release metadata request failed (HTTP $status)." >&2; exit 1 ;;
esac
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
curl -fSL --retry 2 "$url" -o "$work/app.dmg"
[[ $(shasum -a 256 "$work/app.dmg" | awk '{print $1}') == "$sha" ]] || { echo 'Checksum mismatch' >&2; exit 1; }
hdiutil verify "$work/app.dmg"
mkdir "$work/mount"
hdiutil attach "$work/app.dmg" -readonly -nobrowse -mountpoint "$work/mount" >/dev/null
mounted=1
app="$work/mount/Open Clipboard Pro.app"
codesign --verify --deep --strict "$app"
name="Open Clipboard Pro.app"
id=com.openclipboardpro.mac
plist="$app/Contents/Info.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")" == "$id" ]] || { echo "Bundle identifier mismatch." >&2; exit 1; }
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")" == "${tag#v}" ]] || { echo "Version mismatch." >&2; exit 1; }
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
stage=$(mktemp -d "$folder/.ocp-install.XXXXXX")
ditto "$app" "$stage/new.app"
codesign --verify --deep --strict "$stage/new.app"
if pgrep -x OpenClipboardPro >/dev/null; then echo 'Quit Open Clipboard Pro before updating.' >&2; exit 1; fi
if [[ -e "$dest" ]]; then mv "$dest" "$stage/previous.app"; fi
mv "$stage/new.app" "$dest"
installed=1
echo "Installed $tag: $dest"
shortcut="$HOME/Desktop/$name"
if [[ -d "$HOME/Desktop" && ! -e "$shortcut" && ! -L "$shortcut" ]]; then
  ln -s "$dest" "$shortcut" || echo "Desktop shortcut not created."
fi
open "$dest" || echo "Open the installed application from Finder."
echo "Approve Accessibility and Input Monitoring for direct paste and keyboard shortcuts as required."
echo "If previously granted but not recognized, remove the old entry and add the installed app again."
open 'x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility' 2>/dev/null || true

