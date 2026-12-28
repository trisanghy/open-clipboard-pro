<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

### 0.3.1 — Automatic import cleanup, custom history limit, and UI polish

Automatically cleans up orphaned files in `Phone Imports` and `LAN Received` on delete, prune, sync merge, and startup (reclaiming disk space immediately). Updates history limit presets (`50`, `100`, `250`, `500`, `1,000`, `5,000`, `Unlimited`) and adds a **Custom…** numeric limit option. Displays connected device names in the Mac QR panel, replaces web UI symbols with anti-aliased SVGs, makes top buttons translucent when a custom wallpaper is active, and equalizes the 3 top-right header buttons. Retains fast HTTP Parallel 8 / 32 MiB HTTP Streaming transfers and instant OTA discovery via `git info/refs`. [Latest release](https://github.com/trisanghy/open-clipboard-pro/releases/latest).

## 🌐 Languages / Ngôn ngữ

[**🇻🇳 Tiếng Việt**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.md) · [**🇬🇧 English**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.en.md) · [**🇨🇳 简体中文**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.zh-CN.md) · [**🇯🇵 日本語**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ja.md) · [**🇰🇷 한국어**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ko.md) · [**🇷🇺 Русский**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ru.md) · [**🇪🇸 Español**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.es.md) · [**🇫🇷 Français**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.fr.md)

## Install or update with one command

Close the app before updating. The commands below download and verify the latest Stable release, install the app, create a desktop shortcut and open it. No additional tools are needed. On macOS, approve the required permissions yourself.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows — CMD / PowerShell**

```bat
powershell.exe -NoProfile -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))"
```

[Stable Releases](https://github.com/trisanghy/open-clipboard-pro/releases/latest)


**Copy on Mac. Paste on Windows. And back again.**


[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Find text, images, file references and formatted content you copied earlier, even after your clipboard has changed. The macOS app uses Swift, AppKit and SwiftUI; the Windows app uses C++ and Win32. Neither requires Electron or .NET.


## One clipboard across macOS and Windows

Need to paste something on your PC that you just copied on your Mac? Or use a Windows screenshot on your Mac? Open Clipboard Pro keeps your clipboard history and synchronizes new content across your local network, so you can move text, images and small files without messaging yourself or uploading them to the cloud. The app is native and open source.

<p align="center"><img src="docs/assets/clipboard-sync.svg" width="850" alt="Two-way clipboard sync over Wi-Fi / LAN"></p>

> **[v0.3.1 Stable](https://github.com/trisanghy/open-clipboard-pro/releases/latest)** — Smooth zero-flicker double-buffered Windows UI, full macOS QR/Phone Manager parity on Windows (LAN/HTTPS, 8-connection parallel uploads), automatic `Phone Imports`/`LAN Received` cleanup, custom history limits, and UI polish.

## Cross-platform clipboard synchronization

Pair once using a six-digit code. The two trusted computers automatically reconnect when the app restarts on the same private Wi-Fi/LAN. New clipboard content can be sent in either direction, without keeping Settings open.

| Content | Live transfer |
|---|---|
| Text, links, code | Plain-text representation, up to 1 MiB encoded |
| Images | PNG, including converted compatible bitmap images |
| Files within threshold | Regular file contents, not just the original path |
| Large files | Sent only within configured and technical thresholds; on-demand transfer is not implemented |
| Existing history | Not mirrored in full; initial pairing can exchange favorite plain text |

**Automatic media threshold:** default **5 MiB**; enter any nonnegative integer, without the old 20 MB input ceiling. Enter `0` to remove the user-configured threshold. The value is persisted. Actual transfer remains bounded by RAM, architecture and peer capability: theoretical maximum 1,024 MiB per packet on 64-bit and 64 MiB on Windows x86, dynamically about 1/16 physical RAM (minimum 20 MiB), using the smaller peer limit. The pairing UI reports the technical limit. Update both devices for the new handshake. Disk-streamed or on-demand transfers beyond this limit are not implemented. Received files are stored locally.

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
| Batch paste | Ctrl/Cmd or Shift select up to 1,000 items (1,024 MiB (1 GiB) input on 64-bit; 64 MiB on 32-bit Windows); combine into one rich payload with plain-text fallback. Rich formats may require substantially more RAM than the input. History and LAN transfer thresholds are separate. Target editor must support embedded images. Cmd+D/Ctrl+D deselects all. File-only groups preserve file references; mixed groups insert file paths after confirmation. |
| Organize | Pin to top, favorites, queue, rename, edit text and delete selected items. Bulk deletion is explicit and never removes original files. |
| Floating notes | Independent editable notes, colors and always-on-top, local persistence. |
| Personalize | Custom accent, wallpaper, themes; hide menu/tray icon; 50 synthesized sound themes with 250 cues, independent toggles and preview. Mac has appearance sliders and interface sound controls. |
| Control | Configurable shortcuts, pause capture, backup/restore and local storage size beside Sync. Platform-specific differences remain. |
| Native apps | Swift/AppKit/SwiftUI on Mac, C++/Win32 on Windows; no Electron or .NET runtime. |
| Languages | Eight selectable core UI languages; some dialogs and messages remain English. |

[LAN setup / troubleshooting](docs/LAN-PAIRING.md) · [Feature parity](docs/PARITY.md)

## Downloads

[Stable Releases](https://github.com/trisanghy/open-clipboard-pro/releases/latest)

| Operating system | Download |
|---|---|
| macOS 13+ Universal | [DMG](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.3.1/OpenClipboardPro-universal.dmg) · [SHA-256](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.3.1/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [EXE](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.3.1/OpenClipboardPro-x86_64.exe) · [Setup](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.3.1/OpenClipboardPro-x86_64-setup.exe) · [ZIP](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.3.1/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [EXE](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.3.1/OpenClipboardPro-i686.exe) · [ZIP](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.3.1/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [SHA256SUMS.txt](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.3.1/SHA256SUMS.txt) |

## Install and update

macOS 13+: open the DMG, drag Open Clipboard Pro to Applications and launch. Intel and Apple Silicon share one universal file. The Stable release is ad-hoc signed, not notarized; if blocked, use Privacy & Security → Open Anyway only after verifying the source. Grant Accessibility for direct paste and shortcut sounds; Input Monitoring may also be required for manual paste audio. Do not run as root.

### macOS: Accessibility permission after an update

If macOS continues to request permission even though Open Clipboard Pro is enabled in Accessibility, the existing permission may refer to an older build (particularly with ad-hoc signing). Quit the app, open System Settings → Privacy & Security → Accessibility, select the old Open Clipboard Pro entry and remove it with the minus (−) button. Add the updated app using the plus (+) button, enable access, then relaunch it. Use the actual installed location (Applications or `~/Applications`). Simply toggling the old entry may not be enough. Repeat only if the issue recurs after an update. This does not delete clipboard history or app settings.

Alternatively, quit the app and reset only its Accessibility permission with `tccutil reset Accessibility com.openclipboardpro.mac`, then grant the permission again in System Settings. No administrator command or security bypass is needed.

Windows: download the correct EXE from the official Releases page, or use the installer below. No Electron or .NET is required. Windows 7 SP1 is an API target, not a verified legacy compatibility claim. Stable executables are not Authenticode signed.

Install the official stable release with one command (no admin required). These installers reject preview builds; they never install prereleases.

**macOS — Terminal**

The Terminal installer updates the existing application in `/Applications` or `~/Applications`, verifies SHA-256 and the signature, and stops if duplicate installations exist. Quit the app and remove the obsolete copy before retrying; clipboard history is stored separately.

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; chmod u+x "$p"; /bin/bash "$p"'
```

**Windows — PowerShell**

```powershell
$ErrorActionPreference="Stop"; $p=Join-Path $env:TEMP ([Guid]::NewGuid().ToString()+".ps1"); try { Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1 -OutFile $p; powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p } finally { Remove-Item $p -ErrorAction SilentlyContinue }
```

## Sound feedback

50 themes, 250 original synthesized offline effects. Independent default-on toggles for copy, manual paste (Cmd/Ctrl+V), direct paste, select all (Cmd/Ctrl+A) and cut (Cmd/Ctrl+X), with volume and preview. macOS requires Accessibility and may require Input Monitoring for global shortcut cues. Real audio verification pending.

## Features and usage

- Clipboard history: search, favorites, text, image, file and rich-format capture.
- Click once to copy; double-click to paste directly when permissions and destination focus allow. Shift-click selects a range, Cmd/Ctrl-click toggles individual rows, Cmd/Ctrl+A selects all, Cmd/Ctrl+D deselects all. Empty selection after explicit deselect is a no-op.
- Hover to reveal favorite and pin; macOS timestamps are right-aligned above those actions. Click its pin to keep it at the top; click again to unpin. Pinned items are protected from automatic pruning and non-favorite clear, but can be explicitly selected for deletion.
- Right-click to edit text or open an independent floating note. Editing formatted text saves plain text; images/files cannot be edited as text.
- Floating notes: title, text, colors, always-on-top, hide, reopen and local persistence. Windows implementation is still being tested.
- Customize 23 shortcuts using a key picker or direct recording; avoid OS-reserved combinations. Windows implementation is still being tested.
- Queue, theme options, backup/restore and folder sync: macOS has more capabilities; see the parity matrix for Windows gaps.



[macOS / Windows — Feature parity](docs/PARITY.md)

## Screenshots and test evidence

Stable v0.2.7 — CI screenshots: macOS and Windows x64, source `6c4a8aa`. [Release](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7).

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/macos-screenshot.png" width="320" alt="macOS CI 6c4a8aa"> | <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/windows-x86_64.png" width="320" alt="Windows x64 CI 6c4a8aa"> |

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
