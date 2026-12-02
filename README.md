<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**A lightweight native clipboard manager for macOS and Windows.**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Keep reusable text, images, file references and rich clipboard content at your fingertips. Native Swift/AppKit/SwiftUI on macOS and C++/Win32 on Windows; no Electron or .NET runtime.

> Development preview — no Stable release yet. Windows feature parity and real interaction tests remain incomplete. README translations do not imply matching application UI languages (currently Vietnamese and English).

## Downloads

Both macOS and Windows x86/x64 previews below were built and passed the storage/clipboard smoke tests at commit b1600b2. These are tested development previews, not Stable or proof of full feature parity.

| Platform | Download |
|---|---|
| macOS 13+ | [macOS Universal DMG](https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/OpenClipboardPro-universal.dmg) · [SHA-256 checksums](https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [Windows 64-bit EXE](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-x86_64.exe) · [Portable ZIP](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [Windows 32-bit EXE](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-i686.exe) · [Portable ZIP](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [SHA-256 checksums](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/SHA256SUMS.txt) |
| Source | [ZIP (b1600b2)](https://github.com/trisanghy/open-clipboard-pro/archive/b1600b2b3a18c976a152aee891432ef47068c490.zip) |
| Release | [Releases](https://github.com/trisanghy/open-clipboard-pro/releases) |

[Latest CI and preview status — macOS](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Build metadata](https://github.com/trisanghy/open-clipboard-pro/tree/preview-builds/macos)

## Install and update

macOS 13+: open the DMG, drag Open Clipboard Pro to Applications and launch. Intel and Apple Silicon share one universal file. The preview is ad-hoc signed, not notarized; if blocked, use Privacy & Security → Open Anyway only after verifying the source. Grant Accessibility only for direct paste. Do not run as root.

Windows: download the EXE for your OS architecture from the successful CI artifact, extract if necessary and run as a normal user. No installer, Electron or .NET required. Windows 7 SP1 is an API target, not a verified compatibility claim. Executables are not Authenticode signed.

Run the newest successful macOS preview without installing (no Git/Xcode/admin required):

```bash
curl -fL 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/launchers/Mo_Open_Clipboard_Pro.command' -o "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && chmod +x "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && /bin/bash "$HOME/Desktop/Mo_Open_Clipboard_Pro.command"
```

## Features and usage

- Clipboard history: search, favorites, text, image, file and rich-format capture.
- Click once to copy; double-click to paste directly when permissions and destination focus allow.
- Hover over a row and click its pin to keep it at the top; click again to unpin. Pinned items are protected from automatic pruning and bulk clear.
- Right-click to edit text or open an independent floating note. Editing formatted text saves plain text; images/files cannot be edited as text.
- Floating notes: title, text, colors, always-on-top, hide, reopen and local persistence. Windows implementation is still being tested.
- Customize 23 shortcuts using a key picker or direct recording; avoid OS-reserved combinations. Windows implementation is still being tested.
- Queue, theme options, backup/restore and folder sync: macOS has more capabilities; see the parity matrix for Windows gaps.

[macOS / Windows — Feature parity](docs/PARITY.md)

## Screenshots and test evidence

Real CI screenshots from the tested build (b1600b2). Full interactive verification remains pending.

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/screenshot.png" width="320" alt="macOS tested build 10"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

<img src="https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-note-x86_64.png" width="300" alt="Windows floating note"> 

[macOS CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Test checklist](docs/TESTING.md) · [Windows x86 screenshot](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-i686.png)

## Data and privacy

macOS: ~/Library/Application Support/Open Clipboard Pro/ (history and notes, unencrypted). Windows: %LOCALAPPDATA%\OpenClipboardPro\ (history.dat and notes.dat, current-user DPAPI encryption). Clipboard exclusions are best-effort; avoid storing passwords or sensitive material. Folder sync on Mac is optional and not end-to-end encrypted.

## Build from source

macOS: install Xcode Command Line Tools and run `bash clipboard-lab/build.sh`. Windows: use MinGW-w64 with the compiler commands in the Windows workflow. Both architectures are built in CI. Release requires parity and verification.

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## Development and support

Changes must address both platforms; preserve data, tags and source history. Report reproducible bugs with OS, architecture, version and build. See the project documents below.

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).
