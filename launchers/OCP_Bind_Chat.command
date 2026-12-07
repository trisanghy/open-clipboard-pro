#!/bin/bash
# Explicit local binding; does not send the private URL anywhere.
set -euo pipefail
umask 077
config="$HOME/Library/Application Support/OCP Self Optimize"
mkdir -p "$config"
u=$(/usr/bin/osascript -e 'tell application "Google Chrome" to return URL of active tab of front window')
if [[ ! "$u" =~ ^https://(chatgpt\.com|chat\.openai\.com)/(c/[A-Za-z0-9_-]+|g/g-p-[A-Za-z0-9_-]+/(project|c/[A-Za-z0-9_-]+))/?([?][^[:space:]#]*)?$ ]]; then echo "Tab không hợp lệ."; exit 2; fi
/usr/bin/osascript -e 'display dialog "Lưu tab Chrome hiện tại làm chat OCP? Chỉ xác nhận nếu đây là dự án Open Clipboard Pro." buttons {"Hủy","Lưu"} default button "Lưu" with title "OCP"' >/dev/null
printf '%s\n' "$u" > "$config/chat-url.txt"
echo "Đã lưu URL riêng trên Mac."
