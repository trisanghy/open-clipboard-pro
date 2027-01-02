#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
work="$root/.work/funput"
revision="$(tr -d '\r\n' < "$root/funput-revision.txt")"
[[ "$revision" =~ ^[0-9a-f]{40}$ ]]
mkdir -p "$work"
if [[ ! -d "$work/.git" ]]; then
  git -C "$work" init
  git -C "$work" remote add origin https://github.com/Funput/Funput.git
fi
if [[ "$(git -C "$work" rev-parse HEAD 2>/dev/null || true)" != "$revision" ]]; then
  git -C "$work" fetch --depth=1 https://github.com/Funput/Funput.git "$revision"
fi
git -C "$work" checkout --detach -f "$revision"
test "$(git -C "$work" rev-parse HEAD)" = "$revision"
python3 "$root/apply_ocp.py" "$work"
echo "Prepared OCP Android from Funput $revision"
