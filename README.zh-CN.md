<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

## 🌐 Languages / Ngôn ngữ

[**🇻🇳 Tiếng Việt**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.md) · [**🇬🇧 English**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.en.md) · [**🇨🇳 简体中文**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.zh-CN.md) · [**🇯🇵 日本語**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ja.md) · [**🇰🇷 한국어**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ko.md) · [**🇷🇺 Русский**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ru.md) · [**🇪🇸 Español**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.es.md) · [**🇫🇷 Français**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.fr.md)

## 一条命令安装

更新前退出应用。无需额外工具。验证 Stable、安装、创建桌面快捷方式并打开应用。macOS 权限需手动确认。

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows — CMD / PowerShell**

```bat
powershell.exe -NoProfile -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))"
```

[Stable Releases](https://github.com/trisanghy/open-clipboard-pro/releases/latest)


**Mac 上复制，Windows 上粘贴，反向亦然。**


[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

保存并快速复用文本、图片、文件引用和富文本。macOS 使用 Swift/AppKit/SwiftUI，Windows 使用 C++/Win32，无需 Electron 或 .NET。


## 一个剪贴板，连接 macOS 与 Windows

刚在 Mac 上复制的链接，想在 Windows 上直接粘贴？或者想把 Windows 上的截图放到 Mac 上使用？Open Clipboard Pro 会保存剪贴板历史，并通过局域网同步新内容。传输文本、图片和小文件时，不必再借助网盘或给自己发消息。

<p align="center"><img src="docs/assets/clipboard-sync.svg" width="850" alt="Two-way clipboard sync over Wi-Fi / LAN"></p>

> **[v0.2.7 Stable](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7)** — v0.2.7 稳定版已发布。核心界面支持八种语言，部分对话框仍使用英语。双平台 CI 已通过；Word/Craft 和局域网同步仍需真机验证。

## 跨平台剪贴板同步

同一可信 Wi-Fi / LAN 内，两台电脑使用六位数字代码配对一次，重启应用后自动重连，双向同步新剪贴板内容，无需保持设置窗口打开。

| 内容 | 同步方式 |
|---|---|
| 文本、链接、代码 | 纯文本，编码后最多 1 MiB |
| 图片 | PNG（兼容位图可转换） |
| 小文件 | 传输实际普通文件，接收端本地保存 |
| 大文件 | 超过阈值不自动发送，按需传输待开发 |
| 旧历史 | 不整体同步，初次配对可交换收藏纯文本 |

**自动传输阈值：**默认 5 MiB；取消旧版 20 MB 输入上限，`0` 表示不设置用户阈值。实际技术上限按内存和对端协商：64 位每包最高 1,024 MiB，Windows x86 最高 64 MiB。两台设备均需更新；按需传输尚未实现。

### 四步连接

1. 两台电脑连接同一可信私有 LAN，打开应用。
2. Mac：设置 → 数据 → 允许配对；Windows：菜单 → Wi-Fi / LAN 配对。
3. 另一台电脑扫描设备或输入私有 IP，输入六位代码，主机确认。
4. Sync 显示已连接后，复制新内容并在另一台粘贴；暂停记录同时暂停同步，在两端忘记设备可解除配对。

**隐私：**点对点，无账号或中继；配对有效期两分钟，限制错误尝试，256 位信任密钥及 AES-GCM 会话加密。协议尚未独立安全审计，请勿向互联网开放端口。

**当前范围：**一对设备、私有 IPv4 LAN、有限内存队列；尚不支持互联网、多设备或大文件按需传输。实际双机延迟未测量。

### 本地剪贴板与个性化

智能模糊搜索、多选批量粘贴（兼容编辑器可接收文本和图片）、置顶、收藏、队列、浮动便签、快捷键、批量删除、50 种声音主题（250 种音效）、壁纸、自定义颜色、托盘图标及存储用量。八种核心 UI 语言，部分信息仍为英语。

[LAN setup / troubleshooting](docs/LAN-PAIRING.md) · [Feature parity](docs/PARITY.md)

## 下载

`6c4a8aa` · [macOS CI PASS](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46831975731) · [Windows CI PASS](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46831975746) · [Stable v0.2.7](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7)

| 系统 | 下载 |
|---|---|
| macOS 13+ Universal | [DMG](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-universal.dmg) · [SHA-256](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [EXE](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-x86_64.exe) · [ZIP](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [EXE](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-i686.exe) · [ZIP](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [SHA256SUMS.txt](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/SHA256SUMS.txt) |

## 安装与更新

macOS 13 或更高版本：打开 DMG，将应用拖入 Applications 后运行。Intel 和 Apple Silicon 共用一个安装包。稳定版采用临时签名，未经公证；验证来源后，如被阻止，可在隐私与安全性中选择仍要打开。直接粘贴需要辅助功能权限。不要以 root 运行。

Windows：从 Releases 下载相应架构的 EXE，或使用下方安装命令。无需 Electron 或 .NET。Windows 7 SP1 仅为 API 目标，实际兼容性尚未验证。稳定版 EXE 未经 Authenticode 签名。

一条命令安装正式稳定版，无需管理员权限。安装器拒绝预览版；仅安装正式稳定版。

**macOS — Terminal**

Terminal 安装器保留原安装位置（`/Applications` 或 `~/Applications`），验证 SHA-256 和签名。如发现重复安装，请退出应用并移除旧副本后重试。剪贴板历史单独保存。

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; chmod u+x "$p"; /bin/bash "$p"'
```

**Windows — PowerShell**

```powershell
$ErrorActionPreference="Stop"; $p=Join-Path $env:TEMP ([Guid]::NewGuid().ToString()+".ps1"); try { Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1 -OutFile $p; powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p } finally { Remove-Item $p -ErrorAction SilentlyContinue }
```

## 功能与使用

- 剪贴板历史：搜索、收藏、文本、图片、文件和富文本。
- 单击复制；双击在权限及目标焦点允许时直接粘贴。
- 悬停显示图钉，点击置顶，再次点击取消。自动清理保留置顶项目。
- 右键编辑文本或打开独立浮动便签。编辑富文本将保存为纯文本；不可按文本编辑图片或文件。
- 浮动便签：标题、文本、颜色、置顶、隐藏、重新打开和本地保存。Windows 待验证。
- 23 个可自定义快捷键，支持手动选择或键盘录入。避开系统保留组合键。Windows 待验证。
- 队列、主题、备份恢复和文件夹同步：Mac 功能更多，Windows 差异见对照表。



[macOS / Windows — Feature parity](docs/PARITY.md)

## 截图与测试证据

Stable v0.2.7 — CI screenshots: macOS and Windows x64, source `6c4a8aa`. [Release](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7).

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/macos-screenshot.png" width="320" alt="macOS CI 6c4a8aa"> | <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/windows-x86_64.png" width="320" alt="Windows x64 CI 6c4a8aa"> |

[Test checklist](docs/TESTING.md)

## 数据与隐私

Mac 历史及便签位于 ~/Library/Application Support/Open Clipboard Pro/，未加密。Windows 数据位于 %LOCALAPPDATA%\OpenClipboardPro\，history.dat 和 notes.dat 使用当前用户 DPAPI 加密。敏感内容过滤并非绝对可靠，请勿存储密码。Mac 文件夹同步可选且非端到端加密。

## 从源码构建

Mac 安装 Xcode Command Line Tools 后执行 `bash clipboard-lab/build.sh`。Windows 使用 MinGW-w64，命令见 Windows 工作流。正式发布需要两平台对齐及验证。

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## 开发与支持

每次修改均需检查两平台，保留数据、标签及源码历史。报告问题请提供系统、架构、版本及构建号。

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).


新功能：Ctrl/Cmd+A 全选，Ctrl/Cmd+D 取消全选；批量粘贴最多 1,000 项，64 位输入上限 1 GiB（x86 为 64 MiB）。复制、粘贴、直接粘贴、全选和剪切可独立设置音效。macOS 在当前桌面打开，默认语言为越南语。
