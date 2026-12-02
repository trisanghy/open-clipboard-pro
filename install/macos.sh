#!/bin/bash
set -euo pipefail
repo=trisanghy/open-clipboard-pro
work=$(mktemp -d)
mounted=0
cleanup(){ if [[ "$mounted" == 1 ]]; then hdiutil detach "$work/mount" >/dev/null 2>&1 || return; fi; rm -rf -- "$work"; }
trap cleanup EXIT
if [[ $(sw_vers -productVersion | cut -d. -f1) -lt 13 ]]; then echo 'macOS 13 or newer required.' >&2; exit 1; fi
if pgrep -x OpenClipboardPro >/dev/null; then echo 'Quit Open Clipboard Pro before updating.' >&2; exit 1; fi
curl -fsSL --retry 2 "https://api.github.com/repos/$repo/releases/latest" -o "$work/release.json" || { echo 'No official stable release available.' >&2; exit 1; }
result=$(osascript -l JavaScript - "$work/release.json" <<'JXA'
ObjC.import('Foundation');
function run(a){
 const r=JSON.parse(ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(a[0],$.NSUTF8StringEncoding,null)));
 if(r.draft||r.prerelease||!/^v?\d+\.\d+\.\d+$/.test(r.tag_name))throw Error('No stable release');
 const x=r.assets.find(x=>x.name==='OpenClipboardPro-universal.dmg');
 if(!x||!/^sha256:[a-f0-9]{64}$/.test(x.digest||''))throw Error('Verified release asset unavailable');
 return [x.browser_download_url,x.digest.slice(7)].join('\n');
}
JXA
)
url=$(printf '%s\n' "$result" | sed -n '1p')
sha=$(printf '%s\n' "$result" | sed -n '2p')
[[ "$url" == https://github.com/trisanghy/open-clipboard-pro/releases/download/* && "$sha" =~ ^[a-f0-9]{64}$ ]]
curl -fSL --retry 2 "$url" -o "$work/app.dmg"
[[ $(shasum -a 256 "$work/app.dmg" | awk '{print $1}') == "$sha" ]] || { echo 'Checksum mismatch' >&2; exit 1; }
mkdir "$work/mount"
hdiutil attach "$work/app.dmg" -readonly -nobrowse -mountpoint "$work/mount" >/dev/null
mounted=1
app="$work/mount/Open Clipboard Pro.app"
codesign --verify --deep --strict "$app"
dest="$HOME/Applications/Open Clipboard Pro.app"
mkdir -p "$HOME/Applications"
stage=$(mktemp -d "$HOME/Applications/.ocp-install.XXXXXX")
ditto "$app" "$stage/Open Clipboard Pro.app"
codesign --verify --deep --strict "$stage/Open Clipboard Pro.app"
if [[ -e "$dest" ]]; then mv "$dest" "$stage/previous.app"; fi
if ! mv "$stage/Open Clipboard Pro.app" "$dest"; then
  if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$dest"; fi
  exit 1
fi
rm -rf -- "$stage"
echo "Installed: $dest"
open "$dest"
