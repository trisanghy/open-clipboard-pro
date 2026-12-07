#!/bin/bash
set -Eeuo pipefail
trap 'rc=$?; printf "ERROR: runner line %s (exit %s)\n" "$LINENO" "$rc" >&2' ERR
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
out="${OCP_LOG_ROOT:-$HOME/Library/Logs/OpenClipboardPro/SelfOptimize}/$(date +%Y%m%d-%H%M%S)-$$"
mkdir -p "$out"; chmod 700 "$out"
progress(){
  if [[ -n "${OCP_PROGRESS_FILE:-}" ]]; then
    printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "${4:-}" > "${OCP_PROGRESS_FILE}.tmp"
    mv -f "${OCP_PROGRESS_FILE}.tmp" "$OCP_PROGRESS_FILE"
  else
    printf 'Vòng lặp: %s | %s%% | %s\n' "$1" "$2" "$3"
  fi
}
round=0
progress 0 0 "Tạo thư mục thử nghiệm"
scratch=$(mktemp -d "${TMPDIR:-/tmp}/ocp-opt.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
trap 'exit 143' TERM
trap 'exit 130' INT
progress 0 2 "Sao chép mã nguồn"
git clone --quiet --no-hardlinks --single-branch --branch "$branch" "$root" "$scratch/src"
src="$scratch/src"
cp "$src/clipboard-lab/main.swift" "$scratch/original.swift"
for script in tools/self-optimize.sh clipboard-lab/build.sh install/macos.sh launchers/Mo_Open_Clipboard_Pro.command; do
  progress 0 5 "Kiểm tra cú pháp: $(basename "$script")"
  if ! bash -n "$src/$script" >"$out/prepare.log" 2>&1; then
    printf 'FAIL_LOG: %s\n' "$out/prepare.log"
    cat "$out/prepare.log"
    exit 1
  fi
done
fail_stage(){ printf "FAIL_LOG: %s\n" "$1"; tail -n 25 "$1" 2>/dev/null || true; return 1; }
build_test(){
  local label="$1" app="$scratch/OCPBenchmark.app" dir="$out/$1"
  mkdir -p "$dir" "$app/Contents/MacOS"
  rm -f "$app/Contents/MacOS/OCPBenchmark"
  cp "$src/clipboard-lab/Info.plist" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier com.openclipboardpro.benchmark' "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c 'Set :CFBundleExecutable OCPBenchmark' "$app/Contents/Info.plist"
  progress "$round" 15 "Biên dịch thư viện LAN C++"
  local sdk target
  sdk=$(xcrun --sdk macosx --show-sdk-path); target="$(uname -m)-apple-macos13.0"
  (cd "$src/clipboard-lab"
   xcrun clang++ -std=c++17 -O2 -isysroot "$sdk" -target "$target" -c lan/lan.cpp -o "$scratch/lan.o"
   progress "$round" 25 "Biên dịch SwiftUI và mã ứng dụng"
   xcrun swiftc -swift-version 5 -O -sdk "$sdk" -target "$target" -import-objc-header lan/lan.h "$scratch/lan.o" -Xlinker -lc++ main.swift -o "$app/Contents/MacOS/OCPBenchmark" -framework AppKit -framework SwiftUI -framework Carbon -framework ApplicationServices -framework ServiceManagement
  ) >"$dir/build.log" 2>&1 || { fail_stage "$dir/build.log"; return 1; }
  progress "$round" 38 "Ký và xác minh ứng dụng test"
  codesign --force --sign - "$app" >>"$dir/build.log" 2>&1 || { fail_stage "$dir/build.log"; return 1; }
  codesign --verify --strict "$app" >>"$dir/build.log" 2>&1 || { fail_stage "$dir/build.log"; return 1; }
  progress "$round" 45 "Kiểm tra chức năng"
  python3 "$src/tools/ocp-timeout.py" 300 /usr/bin/time -l "$app/Contents/MacOS/OCPBenchmark" --self-test >"$dir/self-test.log" 2>&1 || { fail_stage "$dir/self-test.log"; return 1; }
  progress "$round" 65 "Benchmark UI và tải lớn" "$dir/benchmark.log"
  OCP_BENCH_SCREENSHOT="$dir/history.png" python3 "$src/tools/ocp-timeout.py" 600 /usr/bin/time -l "$app/Contents/MacOS/OCPBenchmark" --optimization-benchmark >"$dir/benchmark.log" 2>&1 || { fail_stage "$dir/benchmark.log"; return 1; }
  progress "$round" 90 "Phân tích kết quả"
  python3 "$src/tools/ocp-report.py" "$dir/benchmark.log" || { fail_stage "$dir/benchmark.log"; return 1; }
  grep '^METRIC ' "$dir/benchmark.log"
}
git -C "$src" rev-parse HEAD > "$out/source-sha.txt"
sw_vers > "$out/system.txt"; uname -m >> "$out/system.txt"
echo "Logs: $out"
build_test baseline || { echo "Baseline failed; see logs."; exit 1; }
progress 0 100 "Baseline hoàn tất"
if [[ -n "${OCP_BASELINE_REPORT_FILE:-}" ]]; then
  cp "$out/baseline/report.json" "$OCP_BASELINE_REPORT_FILE.tmp"
  mv -f "$OCP_BASELINE_REPORT_FILE.tmp" "$OCP_BASELINE_REPORT_FILE"
fi
best=baseline
for ((i=1;i<=rounds;i++)); do
  [[ "$mode" == --optimize ]] || break
  round="$i"
  progress "$round" 0 "Chuẩn bị vòng mới"
  label="round-$i"
  cp "$src/clipboard-lab/main.swift" "$scratch/best.swift"
  mkdir -p "$out/$label"
  prompt="Optimize Open Clipboard Pro SwiftUI responsiveness and functional correctness. Prioritize slow hide/reopen, main-loop stalls during archive writes, and fuzzy/missing search. Keep idle CPU and peak RAM low. Favor small focused patches with minimal retained memory; do not add unbounded caches. Only edit clipboard-lab/main.swift before func runStorageSelfTest(). Preserve all features, privacy, permissions, data formats, benchmark and self-test. Focus on measurable improvements in search, list layout, settings, batch and archive; do not change signing, updater, network policy, or test thresholds. Baseline metrics: $(grep '^METRIC ' "$out/$best/benchmark.log"); memory and report: $(cat "$out/$best/report.json" | head -c 1800). Make a small targeted change, no commits, no installs, no network."
  progress "$round" 5 "Tối ưu mã nguồn"
  if ! python3 "$src/tools/ocp-timeout.py" 900 codex exec --sandbox workspace-write -C "$src" "$prompt" >"$out/$label/codex.log" 2>&1; then
    echo "Codex failed; candidate rejected"; printf "FAIL_LOG: %s\n" "$out/$label/codex.log"; cp "$scratch/best.swift" "$src/clipboard-lab/main.swift"; exit 1
  fi
  progress "$round" 10 "Kiểm tra bản vá Codex"
  if cmp -s "$scratch/best.swift" "$src/clipboard-lab/main.swift"; then
    changes="$(git -C "$src" status --porcelain)"
    if [[ -z "$changes" || "$changes" == " M clipboard-lab/main.swift" ]]; then
      echo "No code change; continue to next round"; progress "$round" 100 "Không có thay đổi"; continue
    fi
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
  then echo "Candidate rejected: validation failed"; cp "$scratch/best.swift" "$src/clipboard-lab/main.swift"; exit 1; fi
  if [[ "$(git -C "$src" status --porcelain)" != " M clipboard-lab/main.swift" ]]; then
    echo "Unexpected file changes; reject and stop."; cp "$scratch/best.swift" "$src/clipboard-lab/main.swift"; exit 1
  fi
  if build_test "$label" && python3 "$src/tools/ocp-report.py" "$out/$label/benchmark.log" "$out/$best/benchmark.log" | tee "$out/$label/comparison.log"
  then best="$label"; echo "Accepted $label"
    git -C "$src" diff -- clipboard-lab/main.swift >"$out/accepted.patch.tmp"
    mv -f "$out/accepted.patch.tmp" "$out/accepted.patch"
    printf "Best: %s\n" "$best" >"$out/result.txt"
    cp "$out/$best/report.json" "$out/best-report.json"
  else echo "Rejected $label"; cp "$scratch/best.swift" "$src/clipboard-lab/main.swift"; fi
  progress "$round" 100 "Đã đánh giá vòng: $([[ "$best" == "$label" ]] && echo "Đạt" || echo "Không đạt")"
done
# The original checkout and installed app are never changed by a benchmark.
git -C "$src" diff -- clipboard-lab/main.swift >"$out/accepted.patch"
echo "Best: $best" | tee "$out/result.txt"
cp "$out/$best/report.json" "$out/best-report.json"
echo "Review $out/accepted.patch before applying; no push or release."
if [[ "$mode" == --optimize && -n "${OCP_HANDOFF_FILE:-}" ]]; then
  progress "$round" 100 "Tổng hợp báo cáo Hybrid"
  python3 "$src/tools/ocp-hybrid-report.py" "$out" "$OCP_HANDOFF_FILE"
  cp "$OCP_HANDOFF_FILE" "$out/hybrid-report.txt"
fi
