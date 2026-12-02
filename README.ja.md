<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**macOS と Windows 向けの軽量ネイティブクリップボードマネージャー。**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

テキスト、画像、ファイル参照、リッチテキストを保存して再利用。Mac は Swift/AppKit/SwiftUI、Windows は C++/Win32 を使用し、Electron や .NET は不要です。

> v0.2.7 リリース候補を開発中。主要 UI は8言語に対応し、一部のダイアログや動的メッセージは英語にフォールバックします。安定版には両 OS の検証が必要です。

## ダウンロード

最新の一致する検証済みコミット：ffcb877。両 CI の成功後、Releases に配布物と SHA-256 を掲載します。

正式版はリリースページで提供します。公開 README にプレビュー用リンクや一時実行コマンドは掲載しません。

| OS | ダウンロード |
|---|---|
| macOS 13+ / Windows x64 / x86 | [正式リリース](https://github.com/trisanghy/open-clipboard-pro/releases) |

## インストールと更新

macOS 13 以上：DMG を開き、アプリを Applications に移動して起動します。Intel と Apple Silicon に対応。プレビューは ad-hoc 署名のみで公証されていません。出所を確認したうえで、必要ならプライバシーとセキュリティから「このまま開く」を選びます。直接貼り付けにはアクセシビリティ権限が必要です。root では実行しないでください。

Windows：正式版公開後、Releases から適切な EXE を取得するか、下のインストールコマンドを使用してください。Electron と .NET は不要。Windows 7 SP1 は API の目標で、実機互換性は未確認。プレビュー EXE は Authenticode 未署名です。

管理者権限なしで正式安定版を1コマンドでインストールします。プレビュー版は対象外で、安定版がない場合は停止します。

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows — PowerShell**

```powershell
$ErrorActionPreference="Stop"; $p=Join-Path $env:TEMP ([Guid]::NewGuid().ToString()+".ps1"); try { Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1 -OutFile $p; powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p } finally { Remove-Item $p -ErrorAction SilentlyContinue }
```

## 機能と使い方

- 履歴、検索、お気に入り、テキスト・画像・ファイル・リッチ形式の取得。
- シングルクリックでコピー、ダブルクリックで権限とフォーカスが許す場合に貼り付け。
- 行にカーソルを合わせてピンを表示。クリックで先頭固定、再クリックで解除。自動整理では固定項目を保持。
- 右クリックでテキスト編集または独立した付箋を開く。リッチテキスト編集はプレーンテキストとして保存。画像・ファイルの内容編集には非対応。
- 付箋：タイトル、本文、色、最前面、非表示、再表示、ローカル保存。Windows は検証中。
- 23 のショートカットを選択式またはキー入力で設定。OS 予約キーは利用できない場合があります。Windows は検証中。
- キュー、テーマ、バックアップ・復元、フォルダー同期は Mac が先行。差分は機能表を参照。

- 新機能：Ctrl/Cmd・Shift 複数選択、テキストと画像の一括貼り付け、一括削除、あいまい検索、20 種のサウンドテーマ（60 音）、色・壁紙のカスタマイズ、使用容量表示、暗号化 LAN の1対1再接続、小画像・ファイル同期（既定5 MB、1–20 MB）。複数端末と大容量のオンデマンド転送は未実装。

[macOS / Windows — Feature parity](docs/PARITY.md)

## スクリーンショットとテスト

テスト済みビルド（ffcb877）の実際の CI ウィンドウ画像です。全操作の検証は未完了です。

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/677826cc3765e432fcd349f8d731e0592f05e3b1/macos/screenshot.png" width="320" alt="macOS tested baseline ffcb877"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/854f201bbbd0dfa7bb40e087e726f48e62fd1f2f/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

[Test checklist](docs/TESTING.md)

## データとプライバシー

Mac の履歴・付箋は ~/Library/Application Support/Open Clipboard Pro/ に未暗号化で保存。Windows は %LOCALAPPDATA%\OpenClipboardPro\ の history.dat と notes.dat をユーザー DPAPI で暗号化。機密情報除外は完全ではありません。パスワードを保存しないでください。Mac のフォルダー同期は任意で、エンドツーエンド暗号化はありません。

## ソースからビルド

Mac：Xcode Command Line Tools を導入して `bash clipboard-lab/build.sh`。Windows：ワークフローに記載の MinGW-w64 を使用。正式公開前に両 OS を検証します。

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## 開発とサポート

両 OS の変更を確認し、ユーザーデータ、タグ、履歴を保護します。不具合報告には OS、アーキテクチャ、バージョン、ビルドを記載してください。

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).
