#!/bin/bash
# Fetch only the upstream archives already pinned in OCP; reuse Git copies first.
set -euo pipefail
cd "$(dirname "$0")"
version=2026.12.0
vendor="vendor/cloudflared/$version"
mkdir -p "$vendor"
fetch() {
  local arch="$1" hash="$2" name="cloudflared-darwin-$1.tgz" dst tmp
  dst="$vendor/$name"
  if [[ -s "$dst" && "$(shasum -a 256 "$dst" | awk '{print $1}')" == "$hash" ]]; then
    echo "SOURCE HIT: $name"; return
  fi
  tmp="$(mktemp "$vendor/.download.XXXXXX")"
  if ! curl --proto '=https' --proto-redir '=https' -fLsS --retry 2 --connect-timeout 15 --max-time 180 "https://github.com/cloudflare/cloudflared/releases/download/$version/$name" -o "$tmp" ||
     [[ "$(shasum -a 256 "$tmp" | awk '{print $1}')" != "$hash" ]]; then
    rm -f "$tmp"; echo "Cloudflared verification failed: $name" >&2; return 1
  fi
  mv "$tmp" "$dst"
}
mode="${1:-all}"
case "$mode" in
  arm64) fetch arm64 898c3fbb9660b56c1badc03e9cb978e9c503c206dc9ce611126da681de726d60 ;;
  all)
    fetch arm64 898c3fbb9660b56c1badc03e9cb978e9c503c206dc9ce611126da681de726d60 & a=$!
    fetch amd64 09d1bf18ac1659e14d008e4111be2e312b0227173ace39f96219c8e1fa3bf5a7 & b=$!
    status=0; wait "$a" || status=1; wait "$b" || status=1
    [[ "$status" == 0 ]] || exit 1 ;;
  *) exit 2 ;;
esac
printf '%s\n' '898c3fbb9660b56c1badc03e9cb978e9c503c206dc9ce611126da681de726d60  cloudflared-darwin-arm64.tgz' '09d1bf18ac1659e14d008e4111be2e312b0227173ace39f96219c8e1fa3bf5a7  cloudflared-darwin-amd64.tgz' > "$vendor/SHA256SUMS.txt"
if [[ ! -s "$vendor/LICENSE" ]]; then
  curl --proto '=https' --proto-redir '=https' -fLsS --retry 2 --max-time 60 "https://raw.githubusercontent.com/cloudflare/cloudflared/$version/LICENSE" -o "$vendor/LICENSE.tmp"
  mv "$vendor/LICENSE.tmp" "$vendor/LICENSE"
fi
printf 'Cloudflared %s\nSource: https://github.com/cloudflare/cloudflared/tree/%s\n' "$version" "$version" > "$vendor/SOURCE.txt"
if [[ "$mode" == arm64 ]]; then
  (cd "$vendor" && grep 'cloudflared-darwin-arm64.tgz$' SHA256SUMS.txt | shasum -a 256 -c -)
else
  (cd "$vendor" && shasum -a 256 -c SHA256SUMS.txt)
fi
