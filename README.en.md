<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**Copy on Mac. Paste on Windows. And back again.**

[Tiếng Việt](README.md) · [English](README.en.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Keep reusable text, images, file references and rich clipboard content at your fingertips. Native Swift/AppKit/SwiftUI on macOS and C++/Win32 on Windows; no Electron or .NET runtime.


## One clipboard across macOS and Windows

Open Clipboard Pro brings clipboard history and local-network synchronization into one lightweight, open-source native app. Copy a link on your Mac, paste it on your PC; take a screenshot on Windows, retrieve it on your Mac. No need to send yourself a message or upload a small file to a cloud service.

<p align="center"><img src="docs/assets/clipboard-sync.svg" width="850" alt="Two-way clipboard sync over Wi-Fi / LAN"></p>

> v0.2.7 release candidate in development. Eight selectable core UI languages; remaining dialogs and dynamic messages may fall back to English. Stable is gated by full cross-platform verification.

## Cross-platform clipboard synchronization

Pair once using a six-digit code. The two trusted computers automatically reconnect when the app restarts on the same private Wi-Fi/LAN. New clipboard content can be sent in either direction, without keeping Settings open.

| Content | Live transfer |
|---|---|
| Text, links, code | Plain-text representation, up to 1 MiB encoded |
| Images | PNG, including converted compatible bitmap images |
| Small files | Regular file contents, not just the original path |
| Large files | Above the configured threshold: not sent automatically; on-demand transfer is planned |
| Existing history | Not mirrored in full; initial pairing can exchange favorite plain text |

**Automatic media limit:** 5 MB by default, manually editable from 1–20 MB (MiB internally). Applies to the total file selection or image. Received files are saved locally so their paths work on the receiving computer.

### Get connected in four steps

1. Connect the Mac and Windows PC to the same trusted private Wi-Fi or wired LAN and open the app on both.
2. On Mac, open Settings → Data → Allow pairing; on Windows, use the gear/menu → Pair Wi-Fi / LAN. Either machine can host.
3. On the other computer, choose Scan devices (or enter the host's private IP), select it, enter the six-digit code and approve the pairing on the host.
4. Copy new content on one computer and paste on the other when Sync indicates a connection. Pause capture to pause transfers; use Forget device on both ends to revoke the pair.

**Privacy by design:** local peer-to-peer transport, no account or relay required; pairing expires after two minutes and limits failed attempts; persistent 256-bit trust secret and fresh authenticated AES-GCM sessions. The experimental protocol has not undergone independent security review. Do not expose its LAN ports to the Internet.

**Current scope:** one paired peer at a time, automatic reconnection over private IPv4 LAN, bounded in-memory queues. No Internet/cloud relay, multi-peer mesh or deferred large-file transfer yet. Sync is designed for low latency; two-device performance is not yet measured.

### More than a clipboard history

| Capability | What you can do |
|---|---|
| Smart history | Search without Vietnamese accents; approximate spelling and transpositions, prioritize exact results. Filter and reuse text, images and file references. |
| Fast paste | Click to copy; double-click to paste into the previous app when permissions permit. Configure single-click direct paste. |
| Batch paste | Ctrl/Cmd or Shift select up to 1,000 items (1,024 MiB (1 GiB) input on 64-bit; 64 MiB on 32-bit Windows); combine into one rich payload with plain-text fallback. Rich formats may require substantially more RAM than the input. History and sync limits are unchanged. Target editor must support embedded images. Cmd+D/Ctrl+D deselects all. File-only groups preserve file references; mixed groups insert file paths after confirmation. |
| Organize | Pin to top, favorites, queue, rename, edit text and delete selected items. Bulk deletion is explicit and never removes original files. |
| Floating notes | Independent editable notes, colors and always-on-top, local persistence. |
| Personalize | Custom accent, wallpaper, themes; hide menu/tray icon; 50 synthesized sound themes with 250 cues, independent toggles and preview. Mac has appearance sliders and interface sound controls. |
| Control | Configurable shortcuts, pause capture, backup/restore and local storage size beside Sync. Platform-specific differences remain. |
| Native apps | Swift/AppKit/SwiftUI on Mac, C++/Win32 on Windows; no Electron or .NET runtime. |
| Languages | Eight selectable core UI languages; some dialogs and messages remain English. |

[LAN setup / troubleshooting](docs/LAN-PAIRING.md) · [Feature parity](docs/PARITY.md)

## Downloads

Latest matching verified baseline: fec8869. Release packages and checksums are listed on Releases after both native CI jobs pass.

Official stable downloads will appear here when released. Preview download and temporary-run instructions are not included in the public README.

| Operating system | Download |
|---|---|
| macOS 13+ / Windows x64 / x86 | [Stable releases](https://github.com/trisanghy/open-clipboard-pro/releases) |

## Install and update

macOS 13+: open the DMG, drag Open Clipboard Pro to Applications and launch. Intel and Apple Silicon share one universal file. The preview is ad-hoc signed, not notarized; if blocked, use Privacy & Security → Open Anyway only after verifying the source. Grant Accessibility for direct paste and shortcut sounds; Input Monitoring may also be required for manual paste audio. Do not run as root.

### macOS: Accessibility permission after an update

If macOS continues to request permission even though Open Clipboard Pro is enabled in Accessibility, the existing permission may refer to an older build (particularly with ad-hoc signing). Quit the app, open System Settings → Privacy & Security → Accessibility, select the old Open Clipboard Pro entry and remove it with the minus (−) button. Add the updated app using the plus (+) button, enable access, then relaunch it. Use the actual installed location (Applications or `~/Applications`). Simply toggling the old entry may not be enough. Repeat only if the issue recurs after an update. This does not delete clipboard history or app settings.

Alternatively, quit the app and reset only its Accessibility permission with `tccutil reset Accessibility com.openclipboardpro.mac`, then grant the permission again in System Settings. No administrator command or security bypass is needed.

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
- Hover over a row and click its pin to keep it at the top; click again to unpin. Pinned items are protected from automatic pruning and non-favorite clear, but can be explicitly selected for deletion.
- Right-click to edit text or open an independent floating note. Editing formatted text saves plain text; images/files cannot be edited as text.
- Floating notes: title, text, colors, always-on-top, hide, reopen and local persistence. Windows implementation is still being tested.
- Customize 23 shortcuts using a key picker or direct recording; avoid OS-reserved combinations. Windows implementation is still being tested.
- Queue, theme options, backup/restore and folder sync: macOS has more capabilities; see the parity matrix for Windows gaps.



[macOS / Windows — Feature parity](docs/PARITY.md)

## Screenshots and test evidence

Real CI screenshots from the tested build (fec8869). Full interactive verification remains pending.

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/59f0d4b3945ea4f796acce90cf14964f900d7f96/macos/screenshot.png" width="320" alt="macOS tested baseline fec8869"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/522cbe03f923a42bf38b5ce3467eef3e3c291201/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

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

### macOS Spaces
The clipboard shortcut moves the main window to the active Space rather than switching to its previous desktop. Press again when focused to hide it. Floating notes keep their existing behavior. Multi-Space and full-screen interaction require manual verification.
