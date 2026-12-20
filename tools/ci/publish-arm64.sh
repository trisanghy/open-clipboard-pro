#!/bin/bash
# Runs only after verified ARM64 DMG and native launch/clipboard smoke.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
test "$GITHUB_REF" = refs/heads/experiment/ocp-double-buffering
test "$(git rev-parse HEAD)" = "$GITHUB_SHA"
test "$(uname -m)" = arm64
app='dist/stage/Open Clipboard Pro.app'
dmg=dist/OpenClipboardPro-arm64.dmg
test -s "$dmg"
(cd dist && shasum -a 256 -c OpenClipboardPro-arm64.dmg.sha256)
codesign --verify --deep --strict "$app"
test "$(lipo -archs "$app/Contents/MacOS/OpenClipboardPro")" = arm64
grep -Fq 'PASS macOS:' dist/self-test.log
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
digest="$(awk '{print $1}' "$dmg.sha256")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
python3 - "$tmp/latest.json" "$version" "$digest" <<'PY'
import json,os,sys,re
path,version,digest=sys.argv[1:]
assert re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+',version)
assert re.fullmatch(r'[0-9a-f]{64}',digest)
with open(path,'w') as f:
    json.dump(dict(architecture='arm64',version=version,sha256=digest,source_sha=os.environ['GITHUB_SHA'],build=int(os.environ['GITHUB_RUN_NUMBER']),run_id=int(os.environ['GITHUB_RUN_ID']),run_attempt=int(os.environ['GITHUB_RUN_ATTEMPT'])),f)
PY
git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
# Build a Git tree from exact bytes, without checking out binary history.
export GIT_INDEX_FILE="$tmp/index"
publish() {
  local branch="$1" manifest="$2" rel="$3" parent="" tree commit object
  shift 3
    rm -f "$GIT_INDEX_FILE"
    parent=""
    if git ls-remote --exit-code --heads origin "$branch" >/dev/null; then
      git fetch --depth=1 --no-tags origin "refs/heads/$branch" >&2 || return 1
      parent="$(git rev-parse FETCH_HEAD)" || return 1
      git read-tree "$parent" || return 1
      if git show "$parent:$rel" > "$tmp/previous.json" 2>/dev/null; then
        if ! python3 - "$tmp/previous.json" "$manifest" <<'PY'
import json,sys
a,b=(json.load(open(p)) for p in sys.argv[1:])
a=a.get('preview',a);b=b.get('preview',b)
sys.exit(0 if (a['build'],a['run_attempt']) <= (b['build'],b['run_attempt']) else 1)
PY
        then echo "Newer ARM64 update already exists" >&2; return 1; fi
      fi
    else
      git read-tree --empty || return 1
    fi
    while (( $# )); do
      object="$(git hash-object -w "$1")" || return 1
      git update-index --add --cacheinfo "100644,$object,$2" || return 1
      shift 2
    done
    object="$(git hash-object -w "$manifest")" || return 1
    git update-index --add --cacheinfo "100644,$object,$rel" || return 1
    tree="$(git write-tree)" || return 1
    if [[ -n "$parent" ]]; then commit="$(printf '%s\n' "Verified ARM64 $GITHUB_RUN_ID/$GITHUB_RUN_ATTEMPT" | git commit-tree "$tree" -p "$parent")" || return 1
    else commit="$(printf '%s\n' "Verified ARM64 $GITHUB_RUN_ID/$GITHUB_RUN_ATTEMPT" | git commit-tree "$tree")" || return 1; fi
    git push origin "$commit:refs/heads/$branch" >&2 || return 1
    test "$(git ls-remote origin "refs/heads/$branch" | awk '{print $1}')" = "$commit" || return 1
    printf '%s\n' "$commit"; return 0
}
revision="$(publish lab-preview-arm64 "$tmp/latest.json" macos-arm64/latest.json "$dmg" macos-arm64/OpenClipboardPro-arm64.dmg "$dmg.sha256" macos-arm64/OpenClipboardPro-arm64.dmg.sha256)"
python3 - "$tmp/latest.json" "$tmp/pointer.json" "$revision" <<'PY'
import json,sys
with open(sys.argv[2],'w') as f: json.dump(dict(schema=1,revision=sys.argv[3],preview=json.load(open(sys.argv[1]))),f)
PY
pointer="$(publish updates/ocp-lab-arm64 "$tmp/pointer.json" verified-update.json)"
git show "$pointer:verified-update.json" | cmp - "$tmp/pointer.json"
echo "ARM64 UPDATE LIVE: $version build $GITHUB_RUN_NUMBER revision $revision"
