<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**适用于 macOS 和 Windows 的轻量级原生剪贴板管理器。**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

保存并快速复用文本、图片、文件引用和富文本。macOS 使用 Swift/AppKit/SwiftUI，Windows 使用 C++/Win32，无需 Electron 或 .NET。

> v0.2.7 候选版开发中。核心界面提供八种语言，部分对话框和动态消息仍使用英语。稳定版须完成双平台验证。

## 下载

最近一致验证的提交：ffcb877。双平台 CI 通过后在 Releases 提供安装包及 SHA-256。

正式下载将在发布页面提供，不在公开 README 中提供测试版下载或临时启动命令。

| 系统 | 下载 |
|---|---|
| macOS 13+ / Windows x64 / x86 | [正式发布](https://github.com/trisanghy/open-clipboard-pro/releases) |

## 安装与更新

macOS 13 或更高版本：打开 DMG，将应用拖入 Applications 后运行。Intel 和 Apple Silicon 共用一个安装包。预览版采用临时签名，未经公证；验证来源后，如被阻止，可在隐私与安全性中选择仍要打开。直接粘贴需要辅助功能权限。不要以 root 运行。

Windows：正式版发布后，从 Releases 下载相应架构的 EXE，或使用下方安装命令。无需 Electron 或 .NET。Windows 7 SP1 仅为 API 目标，实际兼容性尚未验证。预览版 EXE 未经 Authenticode 签名。

一条命令安装正式稳定版，无需管理员权限。安装器拒绝预览版；正式版发布前不会安装。

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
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

- 新功能：Ctrl/Cmd、Shift 多选、文本与图片合并粘贴、批量删除、模糊搜索、20 种声音主题（60 个音效）、自定义颜色和壁纸、存储用量、加密 LAN 单设备配对与重连，小文件和图片自动同步（默认 5 MB，可设 1–20 MB）。多设备及大文件按需传输尚未完成。

[macOS / Windows — Feature parity](docs/PARITY.md)

## 截图与测试证据

已测试构建（ffcb877）的真实 CI 窗口截图。全面交互验证尚未完成。

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/677826cc3765e432fcd349f8d731e0592f05e3b1/macos/screenshot.png" width="320" alt="macOS tested baseline ffcb877"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/854f201bbbd0dfa7bb40e087e726f48e62fd1f2f/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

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
