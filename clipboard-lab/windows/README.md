# Windows native v0.2.77 preview

## 🌐 Languages / Ngôn ngữ

[**🇻🇳 Tiếng Việt**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.md) · [**🇬🇧 English**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.en.md) · [**🇨🇳 简体中文**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.zh-CN.md) · [**🇯🇵 日本語**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ja.md) · [**🇰🇷 한국어**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ko.md) · [**🇷🇺 Русский**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ru.md) · [**🇪🇸 Español**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.es.md) · [**🇫🇷 Français**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.fr.md)

## Cài/cập nhật bằng một lệnh

Thoát ứng dụng trước khi cập nhật. Không cần cài thêm công cụ. Tải Stable mới nhất, xác minh checksum, cài trực tiếp, tạo shortcut Desktop và mở app. macOS mở cài đặt quyền; người dùng xác nhận quyền cần thiết.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows preview downloads (tested by GitHub Actions)**

- [x64 portable EXE](https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/windows-preview-builds/windows/OpenClipboardPro-x86_64-portable.exe)
- [x64 installer EXE](https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/windows-preview-builds/windows/OpenClipboardPro-x86_64-setup.exe)
- [SHA256SUMS.txt](https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/windows-preview-builds/windows/SHA256SUMS.txt)

**Windows — CMD / PowerShell**

```bat
powershell.exe -NoProfile -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))"
```

[Stable Releases](https://github.com/trisanghy/open-clipboard-pro/releases/latest)


See [Vietnamese README](../../README.md) / [English README](../../README.en.md), [LAN setup](../../docs/LAN-PAIRING.md) and [feature parity](../../docs/PARITY.md). Native x86/x64 Win32; Windows 7 SP1 is an unverified API target. Vietnamese default, 50 sound themes / 250 cues, multi-selection (Ctrl+A, Ctrl+D, Shift/Ctrl-click), batch paste up to 1,000 items and 1 GiB input on x64 (64 MiB on x86), native file groups, encrypted LAN sync. Automatic threshold defaults to 5 MiB, freely editable; 0 removes the configured threshold, actual packet capacity is RAM/peer bounded. DPAPI history and notes, backups, 23 configurable shortcuts. GitHub Actions builds and smoke-tests both architectures; the x64 preview additionally publishes a single-file portable EXE and a per-user NSIS installer EXE. The verified preview files are available on the [windows-preview-builds branch](https://github.com/trisanghy/open-clipboard-pro/tree/windows-preview-builds/windows).
