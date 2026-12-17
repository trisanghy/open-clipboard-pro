#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/a/lan" "$work/b/lan" "$work/c/lan"
cat > "$work/bin/xcrun" <<'MOCK'
#!/bin/bash
case " $* " in
  *" --show-sdk-path "*) echo /mock/sdk;;
  *" --show-sdk-build-version "*) echo mock-sdk-1;;
  *" --version "*) echo mock-swift-1;;
  *) printf '%s\n' "$PWD" >> "$OCP_MOCK_LOG"
     while [[ $# -gt 0 ]]; do if [[ "$1" == -o ]]; then printf '%s\n' "$(cat main.swift)" > "$2"; exit 0; fi; shift; done
     exit 2;;
esac
MOCK
cat > "$work/bin/lipo" <<'MOCK'
#!/bin/bash
test -s "$1"
MOCK
chmod +x "$work/bin/"*
export PATH="$work/bin:$PATH"
export OCP_SWIFT_WORK="$work/cache" OCP_MOCK_LOG="$work/compile.log" OCP_STABLE_LOCAL_BUILD=1 OCP_STAGE_REUSE=0
for d in a b c; do
  cp "$repo/clipboard-lab/build-swift.sh" "$work/$d/"
  printf 'first\n' > "$work/$d/main.swift"
  printf 'phone\n' > "$work/$d/PhoneManager.swift"
  printf 'header\n' > "$work/$d/lan/lan.h"
  printf 'object\n' > "$work/$d/lan.o"
done
bash "$work/a/build-swift.sh" arm64 "$work/a/lan.o" "$work/a/out" > "$work/first.log"
grep -q 'BUILD: Swift' "$work/first.log"
stable="$(cat "$OCP_MOCK_LOG")"
test -f "$stable/main.swift"
bash "$work/b/build-swift.sh" arm64 "$work/b/lan.o" "$work/b/out" > "$work/second.log"
grep -q 'CACHE HIT: Swift executable' "$work/second.log"
test "$(wc -l < "$OCP_MOCK_LOG" | tr -d ' ')" = 1
cmp "$work/a/out" "$work/b/out"
printf 'second\n' > "$work/c/main.swift"
bash "$work/c/build-swift.sh" arm64 "$work/c/lan.o" "$work/c/out" > "$work/third.log"
grep -q 'CACHE HIT: unchanged source PhoneManager.swift' "$work/third.log"
test "$(tail -n1 "$OCP_MOCK_LOG")" = "$stable"
test "$(cat "$work/c/out")" = second
bash "$work/a/build-swift.sh" arm64 "$work/a/lan.o" "$work/a/out2" > "$work/fourth.log"
grep -q 'CACHE HIT: Swift executable' "$work/fourth.log"
test "$(wc -l < "$OCP_MOCK_LOG" | tr -d ' ')" = 2
test "$(cat "$work/a/out2")" = first
echo 'PASS: stable local Swift workspace, exact cache across checkouts, source invalidation and previous revision hit'
