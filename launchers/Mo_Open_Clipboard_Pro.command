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
echo "Dang mo v$version - build $build - $actual_source"
"$app/Contents/MacOS/OpenClipboardPro" --temporary &
pid=$!
sleep 3
if ! kill -0 "$pid" 2>/dev/null; then wait "$pid" || true; pid=''; echo 'App tu thoat khi khoi dong'; exit 1; fi
wait "$pid"; pid=''
