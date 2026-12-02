# README translations

## 🌐 Languages / Ngôn ngữ

[**🇻🇳 Tiếng Việt**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.md) · [**🇬🇧 English**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.en.md) · [**🇨🇳 简体中文**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.zh-CN.md) · [**🇯🇵 日本語**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ja.md) · [**🇰🇷 한국어**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ko.md) · [**🇷🇺 Русский**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ru.md) · [**🇪🇸 Español**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.es.md) · [**🇫🇷 Français**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.fr.md)

## Cài/cập nhật bằng một lệnh

Thoát ứng dụng trước khi cập nhật. Không cần cài thêm công cụ. Tải Stable mới nhất, xác minh checksum, cài trực tiếp, tạo shortcut Desktop và mở app. macOS mở cài đặt quyền; người dùng xác nhận quyền cần thiết.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows — CMD / PowerShell**

```bat
powershell.exe -NoProfile -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))"
```

[Stable Releases](https://github.com/trisanghy/open-clipboard-pro/releases/latest)


- [Tiếng Việt](../README.md) — vi (default)
- [English](../README.en.md) — en
- [Vietnamese compatibility link](../README.vi.md)
- [简体中文](../README.zh-CN.md) — zh-CN
- [日本語](../README.ja.md) — ja
- [한국어](../README.ko.md) — ko
- [Русский](../README.ru.md) — ru
- [Español](../README.es.md) — es
- [Français](../README.fr.md) — fr

Every translation covers downloads, install, features, limitations, privacy, builds, testing and contributions. Update all eight whenever functionality or release status changes. UI translations are tracked separately.
