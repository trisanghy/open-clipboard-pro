<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**适用于 macOS 和 Windows 的轻量级原生剪贴板管理器。**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

保存并快速复用文本、图片、文件引用和富文本。macOS 使用 Swift/AppKit/SwiftUI，Windows 使用 C++/Win32，无需 Electron 或 .NET。

> 开发预览版，尚无正式稳定版本。Windows 功能对齐和真实交互测试尚未完成。README 的翻译不代表应用界面支持这些语言（目前为越南语和英语）。

## 下载

以下 macOS 和 Windows x86/x64 预览版均在提交 b1600b2 通过构建、剪贴板及存储冒烟测试。这些是已测试的开发预览版，并非稳定版，也不代表功能已完全对齐。

| Platform | Download |
|---|---|
| macOS 13+ | [macOS 通用 DMG](https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/OpenClipboardPro-universal.dmg) · [SHA-256 校验值](https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [Windows 64 位 EXE](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-x86_64.exe) · [便携 ZIP](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [Windows 32 位 EXE](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-i686.exe) · [便携 ZIP](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [SHA-256 校验值](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/SHA256SUMS.txt) |
| Source | [ZIP (b1600b2)](https://github.com/trisanghy/open-clipboard-pro/archive/b1600b2b3a18c976a152aee891432ef47068c490.zip) |
| Release | [Releases](https://github.com/trisanghy/open-clipboard-pro/releases) |

[最新 CI 与预览状态 — macOS](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Build metadata](https://github.com/trisanghy/open-clipboard-pro/tree/preview-builds/macos)

## 安装与更新

macOS 13 或更高版本：打开 DMG，将应用拖入 Applications 后运行。Intel 和 Apple Silicon 共用一个安装包。预览版采用临时签名，未经公证；验证来源后，如被阻止，可在隐私与安全性中选择仍要打开。直接粘贴需要辅助功能权限。不要以 root 运行。

Windows：从成功的 CI 工件下载相应架构的 EXE，必要时解压后以普通用户运行。不需要安装程序、Electron 或 .NET。Windows 7 SP1 仅为 API 目标，尚未在实际旧系统验证。EXE 未经 Authenticode 签名。

无需安装、Git、Xcode 或管理员权限，运行最近成功的 macOS 预览版：

```bash
curl -fL 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/launchers/Mo_Open_Clipboard_Pro.command' -o "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && chmod +x "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && /bin/bash "$HOME/Desktop/Mo_Open_Clipboard_Pro.command"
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

已测试构建（b1600b2）的真实 CI 窗口截图。全面交互验证尚未完成。

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/screenshot.png" width="320" alt="macOS tested build 10"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

<img src="https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-note-x86_64.png" width="300" alt="Windows floating note"> 

[macOS CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Test checklist](docs/TESTING.md) · [Windows x86 screenshot](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-i686.png)

## 数据与隐私

Mac 历史及便签位于 ~/Library/Application Support/Open Clipboard Pro/，未加密。Windows 数据位于 %LOCALAPPDATA%\OpenClipboardPro\，history.dat 和 notes.dat 使用当前用户 DPAPI 加密。敏感内容过滤并非绝对可靠，请勿存储密码。Mac 文件夹同步可选且非端到端加密。

## 从源码构建

Mac 安装 Xcode Command Line Tools 后执行 `bash clipboard-lab/build.sh`。Windows 使用 MinGW-w64，命令见 Windows 工作流。正式发布需要两平台对齐及验证。

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## 开发与支持

每次修改均需检查两平台，保留数据、标签及源码历史。报告问题请提供系统、架构、版本及构建号。

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).
