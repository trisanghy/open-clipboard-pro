#!/bin/bash
# Compatibility entry for CI/old users: direct benchmark only.
set -e
root="$(cd "$(dirname "$0")/.." && pwd)"
case "${1:---benchmark}" in --benchmark) exec /bin/bash "$root/launchers/OCP_Self_Optimize.command" --benchmark;; *) echo "Bộ kiểm thử cũ đã ngừng sử dụng. Hãy mở launchers/OCP_Self_Optimize.command." >&2; exit 2;; esac
