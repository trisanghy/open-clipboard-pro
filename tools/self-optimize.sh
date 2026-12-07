#!/bin/bash
set -euo pipefail
[[ "$(uname -s)" == Darwin ]] || { echo "macOS required"; exit 1; }
root="$(cd "$(dirname "$0")/.." && pwd)"
branch=experiment/self-optimize
mode="${1:---benchmark}"
rounds="${2:-1}"
[[ "$mode" == --benchmark || "$mode" == --optimize ]] || { echo "Use --benchmark or --optimize [1-10]"; exit 2; }
[[ "$rounds" =~ ^([1-9]|10)$ ]] || exit 2
[[ "$(git -C "$root" branch --show-current)" == "$branch" ]] || { echo "Checkout $branch"; exit 2; }
[[ -z "$(git -C "$root" status --porcelain)" ]] || { echo "Commit/stash changes first"; exit 2; }
command -v python3 >/dev/null
xcrun --find swiftc >/dev/null
if [[ "$mode" == --optimize ]]; then command -v codex >/dev/null || { echo "Install and authenticate Codex CLI first; use --benchmark meanwhile."; exit 2; }; fi
out="$HOME/Library/Logs/OpenClipboardPro/SelfOptimize/$(date +%Y%m%d-%H%M%S)-$$"
mkdir -p "$out"; chmod 700 "$out"
scratch=$(mktemp -d "${TMPDIR:-/tmp}/ocp-opt.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
git clone --quiet --no-local --single-branch --branch "$branch" "$root" "$scratch/src"
src="$scratch/src"
cp "$src/clipboard-lab/main.swift" "$scratch/original.swift"
for script in tools/self-optimize.sh clipboard-lab/build.sh install/macos.sh launchers/Mo_Open_Clipboard_Pro.command; do bash -n "$src/$script"; done
build_test(){
  local label="$1" app="$scratch/OCPBenchmark.app" dir="$out/$1"
  mkdir -p "$dir" "$app/Contents/MacOS"
  rm -f "$app/Contents/MacOS/OCPBenchmark"
  cp "$src/clipboard-lab/Info.plist" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier com.openclipboardpro.benchmark' "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c 'Set :CFBundleExecutable OCPBenchmark' "$app/Contents/Info.plist"
  local sdk target
  sdk=$(xcrun --sdk macosx --show-sdk-path); target="$(uname -m)-apple-macos13.0"
  (cd "$src/clipboard-lab"
   xcrun clang++ -std=c++17 -O2 -isysroot "$sdk" -target "$target" -c lan/lan.cpp -o "$scratch/lan.o"
   xcrun swiftc -swift-version 5 -O -sdk "$sdk" -target "$target" -import-objc-header lan/lan.h "$scratch/lan.o" -Xlinker -lc++ main.swift -o "$app/Contents/MacOS/OCPBenchmark" -framework AppKit -framework SwiftUI -framework Carbon -framework ApplicationServices -framework ServiceManagement
  ) >"$dir/build.log" 2>&1 || return 1
  codesign --force --sign - "$app" >>"$dir/build.log" 2>&1 || return 1
  codesign --verify --strict "$app" || return 1
  /usr/bin/time -l "$app/Contents/MacOS/OCPBenchmark" --self-test >"$dir/self-test.log" 2>&1 || return 1
  OCP_BENCH_SCREENSHOT="$dir/history.png" /usr/bin/time -l "$app/Contents/MacOS/OCPBenchmark" --optimization-benchmark >"$dir/benchmark.log" 2>&1 || return 1
  grep '^METRIC ' "$dir/benchmark.log"
}
git -C "$src" rev-parse HEAD > "$out/source-sha.txt"
sw_vers > "$out/system.txt"; uname -m >> "$out/system.txt"
echo "Logs: $out"
build_test baseline || { echo "Baseline failed; see logs."; exit 1; }
best=baseline
for ((i=1;i<=rounds;i++)); do
  [[ "$mode" == --optimize ]] || break
  label="round-$i"
  cp "$src/clipboard-lab/main.swift" "$scratch/best.swift"
  mkdir -p "$out/$label"
  prompt="Optimize Open Clipboard Pro SwiftUI responsiveness and functional correctness. Only edit clipboard-lab/main.swift before func runStorageSelfTest(). Preserve all features, privacy, permissions, data formats, benchmark and self-test. Focus on measurable improvements in search, list layout, settings, batch and archive; do not change signing, updater, network policy, or test thresholds. Baseline metrics: $(grep '^METRIC ' "$out/$best/benchmark.log"). Make a small targeted change, no commits, no installs, no network."
  if ! codex exec --sandbox workspace-write -C "$src" "$prompt" >"$out/$label/codex.log" 2>&1; then
    echo "Codex failed; candidate rejected"; cp "$scratch/best.swift" "$src/clipboard-lab/main.swift"; break
  fi
  if ! python3 - "$scratch/best.swift" "$src/clipboard-lab/main.swift" <<'PY'
import sys,pathlib
a,b=[pathlib.Path(x).read_text() for x in sys.argv[1:]]
mark="func runStorageSelfTest() throws {"
assert mark in a and mark in b and a.split(mark,1)[1]==b.split(mark,1)[1], "Tests or benchmark changed"
mark="enum OCPUpdater"
if mark in a:
    assert a.split(mark,1)[1].split("struct OCPUpdateView",1)[0]==b.split(mark,1)[1].split("struct OCPUpdateView",1)[0], "Updater changed"
assert a!=b, "No change"
PY
  then cp "$scratch/best.swift" "$src/clipboard-lab/main.swift"; break; fi
  if [[ "$(git -C "$src" status --porcelain)" != " M clipboard-lab/main.swift" ]]; then
    echo "Unexpected file changes; reject and stop."; cp "$scratch/best.swift" "$src/clipboard-lab/main.swift"; break
  fi
  if build_test "$label" && python3 - "$out/$best/benchmark.log" "$out/$label/benchmark.log" <<'PY'
import sys, math
def load(p):
    return {x[1]:tuple(map(float,x[2:4])) for line in open(p) if (x:=line.split()) and x[0]=="METRIC"}
a,b=map(load,sys.argv[1:])
assert len(a)==6 and a.keys()==b.keys()
ratios=[b[k][0]/max(a[k][0],.001) for k in a]
tails=[b[k][1]/max(a[k][1],.001) for k in a]
print("Median ratios:",ratios,"worst-sample ratios:",tails)
assert all(math.isfinite(x) and x<=1.15 for x in ratios)
assert all(math.isfinite(x) and x<=1.25 for x in tails)
assert sum(ratios)/len(ratios)<=.97, "No meaningful aggregate gain"
PY
  then best="$label"; echo "Accepted $label"
  else echo "Rejected $label"; cp "$scratch/best.swift" "$src/clipboard-lab/main.swift"; fi
done
# The original checkout and installed app are never changed by a benchmark.
git -C "$src" diff -- clipboard-lab/main.swift >"$out/accepted.patch"
echo "Best: $best" | tee "$out/result.txt"
echo "Review $out/accepted.patch before applying; no push or release."
