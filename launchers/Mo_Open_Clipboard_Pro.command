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
  rc=$?; trap - EXIT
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
tag=""
digest=""
run=0; attempt=0; channel=release
url="https://github.com/$repo/releases/download/$tag/$name"
echo 'Tim ban build moi nhat...'
if fetch "https://api.github.com/repos/$repo/releases?per_page=100" "$work/releases.json"; then
  result=$(json "$work/releases.json" <<'JXA'
ObjC.import('Foundation');
function run(a){
 var rs=JSON.parse(ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(a[0],$.NSUTF8StringEncoding,null)));
 var cs=rs.filter(function(r){return !r.draft && /^clipboard-lab-\d+-\d+$/.test(r.tag_name)&&r.assets.some(function(x){return x.name==='OpenClipboardPro-universal.dmg'&&/^sha256:[0-9a-f]{64}$/.test(x.digest||'');});});
 cs.sort(function(a,b){var x=a.tag_name.split('-'),y=b.tag_name.split('-');return Number(y[2])-Number(x[2])||Number(y[3])-Number(x[3]);});
 if(!cs.length)return '';
 var r=cs[0],x=r.assets.filter(function(x){return x.name==='OpenClipboardPro-universal.dmg';})[0],v=r.tag_name.split('-');
 return [v[2],v[3],x.digest.slice(7)].join(' ');
}
JXA
  ) || result=''
  if [[ "$result" =~ ^([0-9]+)[[:space:]]([0-9]+)[[:space:]]([a-f0-9]{64})$ ]]; then
    nr=${BASH_REMATCH[1]}; na=${BASH_REMATCH[2]}; nh=${BASH_REMATCH[3]}
    if (( nr > run || (nr == run && na >= attempt) )); then run=$nr; attempt=$na; digest=$nh; tag="clipboard-lab-$run-$attempt"; url="https://github.com/$repo/releases/download/$tag/$name"; fi
  fi
else echo 'API Release khong phan hoi; kiem tra kenh CI.'; fi
base="https://raw.githubusercontent.com/$repo/preview-builds/macos"
if fetch "https://api.github.com/repos/$repo/git/ref/heads/preview-builds" "$work/ref.json"; then
  tip=$(json "$work/ref.json" <<'JXA'
ObjC.import('Foundation');
function run(a){return JSON.parse(ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(a[0],$.NSUTF8StringEncoding,null))).object.sha;}
JXA
  ) || tip=''
  if [[ "$tip" =~ ^[a-f0-9]{40}$ ]]; then base="https://raw.githubusercontent.com/$repo/$tip/macos"; fi
fi
if fetch "$base/latest.json?ts=$(date +%s)" "$work/latest.json"; then
  result=$(json "$work/latest.json" <<'JXA'
ObjC.import('Foundation');
function run(a){var o=JSON.parse(ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(a[0],$.NSUTF8StringEncoding,null)));return [o.run_id,o.run_attempt,o.sha256,o.source_sha].join(' ');}
JXA
  ) || result=''
  if [[ "$result" =~ ^([0-9]+)[[:space:]]([0-9]+)[[:space:]]([a-f0-9]{64})[[:space:]]([a-f0-9]{40})$ ]]; then
    nr=${BASH_REMATCH[1]}; na=${BASH_REMATCH[2]}; nh=${BASH_REMATCH[3]}
    if (( nr > run || (nr == run && na >= attempt) )); then run=$nr; attempt=$na; digest=$nh; url="$base/$name?ts=$(date +%s)"; channel=ci; fi
  fi
else echo 'Kenh CI chua co DMG hoac khong truy cap duoc; dung Release moi nhat tim thay.'; fi
[[ "$run" != 0 && -n "$digest" ]] || { echo "Repo moi chua co build CI thanh cong."; exit 1; }
echo "Build dang tai: $run/$attempt ($channel)"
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
echo "Dang mo v$version - build $build"
"$app/Contents/MacOS/OpenClipboardPro" --temporary &
pid=$!
sleep 3
if ! kill -0 "$pid" 2>/dev/null; then wait "$pid" || true; pid=''; echo 'App tu thoat khi khoi dong'; exit 1; fi
wait "$pid"; pid=''
