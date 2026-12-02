<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**Mac でコピー、Windows で貼り付け。逆方向も。**

[Tiếng Việt](README.md) · [English](README.en.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

テキスト、画像、ファイル参照、リッチテキストを保存して再利用。Mac は Swift/AppKit/SwiftUI、Windows は C++/Win32 を使用し、Electron や .NET は不要です。


## macOS と Windows をつなぐクリップボード

ネイティブの履歴管理と LAN 同期を一つに。Mac でコピーしたリンクを PC で使い、Windows の画像や小ファイルを Mac で受け取れます。クラウドや自分宛てメッセージは不要です。

<p align="center"><img src="docs/assets/clipboard-sync.svg" width="850" alt="Two-way clipboard sync over Wi-Fi / LAN"></p>

> v0.2.7 リリース候補を開発中。主要 UI は8言語に対応し、一部のダイアログや動的メッセージは英語にフォールバックします。安定版には両 OS の検証が必要です。

## クロスプラットフォーム同期

同じ信頼できる Wi-Fi / LAN 上の2台を6桁コードで一度ペアリング。アプリ再起動後に自動再接続し、新しいクリップボード内容を双方向で送信します。

| 内容 | 同期 |
|---|---|
| テキスト・リンク・コード | プレーンテキスト、符号化後 1 MiB まで |
| 画像 | PNG（対応ビットマップを変換） |
| 小ファイル | 実ファイルを転送し受信側に保存 |
| 大ファイル | 上限超過は自動送信なし、オンデマンド転送は開発予定 |
| 過去の履歴 | 全履歴は同期せず、初回はお気に入りテキストを交換可能 |

**自動転送上限：**既定5 MB、手入力で1–20 MB（内部は MiB）。画像または選択ファイルの合計に適用します。

### 接続手順

1. 2台を同じ信頼できる LAN に接続し、アプリを起動。
2. Mac は設定 → データ → ペアリング許可、Windows はメニュー → Wi-Fi / LAN ペアリング。
3. 相手側で検索またはプライベート IP を入力し、6桁コードを入力してホストで承認。
4. Sync 接続後にコピー・貼り付け。記録一時停止で共有も停止、両端でデバイスを削除すると解除。

**プライバシー：**アカウントや中継不要、2分のペアリング期限、失敗回数制限、256ビット信頼鍵、AES-GCM セッション暗号化。独立監査前の実験的プロトコルです。ポートを外部公開しないでください。

**現状：**1対1、プライベート IPv4 LAN、有限のメモリキュー。インターネット、複数端末、大容量のオンデマンド転送は未実装。実機間遅延は未測定。

### 履歴管理とカスタマイズ

あいまい検索、複数選択とテキスト/画像の一括貼り付け、固定、お気に入り、キュー、浮動メモ、ショートカット、一括削除、20種の音、壁紙、色、アイコン表示、使用容量。主要 UI は8言語、一部のメッセージは英語です。

[LAN setup / troubleshooting](docs/LAN-PAIRING.md) · [Feature parity](docs/PARITY.md)

## ダウンロード

最新の一致する検証済みコミット：fec8869。両 CI の成功後、Releases に配布物と SHA-256 を掲載します。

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



[macOS / Windows — Feature parity](docs/PARITY.md)

## スクリーンショットとテスト

テスト済みビルド（fec8869）の実際の CI ウィンドウ画像です。全操作の検証は未完了です。

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/59f0d4b3945ea4f796acce90cf14964f900d7f96/macos/screenshot.png" width="320" alt="macOS tested baseline fec8869"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/522cbe03f923a42bf38b5ce3467eef3e3c291201/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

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
