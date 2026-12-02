<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**macOS と Windows 向けの軽量ネイティブクリップボードマネージャー。**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

テキスト、画像、ファイル参照、リッチテキストを保存して再利用。Mac は Swift/AppKit/SwiftUI、Windows は C++/Win32 を使用し、Electron や .NET は不要です。

> 開発プレビュー版であり、安定版は未公開です。Windows の機能同等性と実操作テストは未完了です。README の翻訳はアプリ UI の対応言語を意味しません（現在はベトナム語と英語）。

## ダウンロード

以下の macOS と Windows x86/x64 プレビューはコミット b1600b2 でビルド、クリップボード、保存のスモークテストに合格しました。安定版ではなく、機能同等性の完全な検証も未完了です。

| Platform | Download |
|---|---|
| macOS 13+ | [macOS Universal DMG](https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/OpenClipboardPro-universal.dmg) · [SHA-256 チェックサム](https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [Windows 64 ビット EXE](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-x86_64.exe) · [ポータブル ZIP](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [Windows 32 ビット EXE](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-i686.exe) · [ポータブル ZIP](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [SHA-256 チェックサム](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/SHA256SUMS.txt) |
| Source | [ZIP (b1600b2)](https://github.com/trisanghy/open-clipboard-pro/archive/b1600b2b3a18c976a152aee891432ef47068c490.zip) |
| Release | [Releases](https://github.com/trisanghy/open-clipboard-pro/releases) |

[最新 CI とプレビュー状況 — macOS](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Build metadata](https://github.com/trisanghy/open-clipboard-pro/tree/preview-builds/macos)

## インストールと更新

macOS 13 以上：DMG を開き、アプリを Applications に移動して起動します。Intel と Apple Silicon に対応。プレビューは ad-hoc 署名のみで公証されていません。出所を確認したうえで、必要ならプライバシーとセキュリティから「このまま開く」を選びます。直接貼り付けにはアクセシビリティ権限が必要です。root では実行しないでください。

Windows：成功した CI 成果物から適切な EXE を取得し、必要なら展開して一般ユーザーとして実行。インストーラー、Electron、.NET は不要。Windows 7 SP1 は API の目標で、実機互換性は未確認。Authenticode 署名はありません。

Git、Xcode、管理者権限なしで最新の成功した Mac プレビューを一時実行：

```bash
curl -fL 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/launchers/Mo_Open_Clipboard_Pro.command' -o "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && chmod +x "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && /bin/bash "$HOME/Desktop/Mo_Open_Clipboard_Pro.command"
```

## 機能と使い方

- 履歴、検索、お気に入り、テキスト・画像・ファイル・リッチ形式の取得。
- シングルクリックでコピー、ダブルクリックで権限とフォーカスが許す場合に貼り付け。
- 行にカーソルを合わせてピンを表示。クリックで先頭固定、再クリックで解除。自動整理では固定項目を保持。
- 右クリックでテキスト編集または独立した付箋を開く。リッチテキスト編集はプレーンテキストとして保存。画像・ファイルの内容編集には非対応。
- 付箋：タイトル、本文、色、最前面、非表示、再表示、ローカル保存。Windows は検証中。
- 23 のショートカットを選択式またはキー入力で設定。OS 予約キーは利用できない場合があります。Windows は検証中。
- キュー、テーマ、バックアップ・復元、フォルダー同期は Mac が先行。差分は機能表を参照。

[macOS / Windows — Feature parity](docs/PARITY.md)

## スクリーンショットとテスト

テスト済みビルド（b1600b2）の実際の CI ウィンドウ画像です。全操作の検証は未完了です。

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/screenshot.png" width="320" alt="macOS tested build 10"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

<img src="https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-note-x86_64.png" width="300" alt="Windows floating note"> 

[macOS CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Test checklist](docs/TESTING.md) · [Windows x86 screenshot](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-i686.png)

## データとプライバシー

Mac の履歴・付箋は ~/Library/Application Support/Open Clipboard Pro/ に未暗号化で保存。Windows は %LOCALAPPDATA%\OpenClipboardPro\ の history.dat と notes.dat をユーザー DPAPI で暗号化。機密情報除外は完全ではありません。パスワードを保存しないでください。Mac のフォルダー同期は任意で、エンドツーエンド暗号化はありません。

## ソースからビルド

Mac：Xcode Command Line Tools を導入して `bash clipboard-lab/build.sh`。Windows：ワークフローに記載の MinGW-w64 を使用。正式公開前に両 OS を検証します。

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## 開発とサポート

両 OS の変更を確認し、ユーザーデータ、タグ、履歴を保護します。不具合報告には OS、アーキテクチャ、バージョン、ビルドを記載してください。

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).
