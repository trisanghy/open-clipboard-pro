<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**A lightweight native clipboard manager for macOS and Windows.**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Keep reusable text, images, file references and rich clipboard content at your fingertips. Native Swift/AppKit/SwiftUI on macOS and C++/Win32 on Windows; no Electron or .NET runtime.

> v0.2.7 release candidate in development. Eight selectable core UI languages; remaining dialogs and dynamic messages may fall back to English. Stable is gated by full cross-platform verification.

## Downloads

Latest matching verified baseline: ffcb877. Release packages and checksums are listed on Releases after both native CI jobs pass.

Official stable downloads will appear here when released. Preview download and temporary-run instructions are not included in the public README.

| Operating system | Download |
|---|---|
| macOS 13+ / Windows x64 / x86 | [Stable releases](https://github.com/trisanghy/open-clipboard-pro/releases) |

## Install and update

macOS 13+: open the DMG, drag Open Clipboard Pro to Applications and launch. Intel and Apple Silicon share one universal file. The preview is ad-hoc signed, not notarized; if blocked, use Privacy & Security → Open Anyway only after verifying the source. Grant Accessibility only for direct paste. Do not run as root.

Windows: download the correct EXE from the official Releases page when available, or use the installer below. No Electron or .NET is required. Windows 7 SP1 is an API target, not a verified legacy compatibility claim. Preview executables are not Authenticode signed.

Install the official stable release with one command (no admin required). These installers reject preview builds; until the first stable release is published, they stop without installing.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows — PowerShell**

```powershell
$ErrorActionPreference="Stop"; $p=Join-Path $env:TEMP ([Guid]::NewGuid().ToString()+".ps1"); try { Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1 -OutFile $p; powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p } finally { Remove-Item $p -ErrorAction SilentlyContinue }
```

## Features and usage

- Clipboard history: search, favorites, text, image, file and rich-format capture.
- Click once to copy; double-click to paste directly when permissions and destination focus allow.
- Hover over a row and click its pin to keep it at the top; click again to unpin. Pinned items are protected from automatic pruning and bulk clear.
- Right-click to edit text or open an independent floating note. Editing formatted text saves plain text; images/files cannot be edited as text.
- Floating notes: title, text, colors, always-on-top, hide, reopen and local persistence. Windows implementation is still being tested.
- Customize 23 shortcuts using a key picker or direct recording; avoid OS-reserved combinations. Windows implementation is still being tested.
- Queue, theme options, backup/restore and folder sync: macOS has more capabilities; see the parity matrix for Windows gaps.

- New: Ctrl/Cmd and Shift selection, batch text/image clipboard, bulk deletion, Vietnamese accent-insensitive fuzzy search, 20 sound themes (60 cues), custom accent and wallpaper, storage indicator, and encrypted one-peer LAN reconnect with small image/file sync (default 5 MB, editable 1–20 MB). Large-file on-demand transfer and multiple peers are not yet implemented.

[macOS / Windows — Feature parity](docs/PARITY.md)

## Screenshots and test evidence

Real CI screenshots from the tested build (ffcb877). Full interactive verification remains pending.

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/677826cc3765e432fcd349f8d731e0592f05e3b1/macos/screenshot.png" width="320" alt="macOS tested baseline ffcb877"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/854f201bbbd0dfa7bb40e087e726f48e62fd1f2f/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

[Test checklist](docs/TESTING.md)

## Data and privacy

macOS: ~/Library/Application Support/Open Clipboard Pro/ (history and notes, unencrypted). Windows: %LOCALAPPDATA%\OpenClipboardPro\ (history.dat and notes.dat, current-user DPAPI encryption). Clipboard exclusions are best-effort; avoid storing passwords or sensitive material. Folder sync on Mac is optional and not end-to-end encrypted.

## Build from source

macOS: install Xcode Command Line Tools and run `bash clipboard-lab/build.sh`. Windows: use MinGW-w64 with the compiler commands in the Windows workflow. Both architectures are built in CI. Release requires parity and verification.

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## Development and support

Changes must address both platforms; preserve data, tags and source history. Report reproducible bugs with OS, architecture, version and build. See the project documents below.

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).
