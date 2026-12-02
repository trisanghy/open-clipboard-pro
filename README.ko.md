<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**macOS와 Windows용 가벼운 네이티브 클립보드 관리자.**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

텍스트, 이미지, 파일 참조와 서식 있는 내용을 저장하고 재사용합니다. Mac은 Swift/AppKit/SwiftUI, Windows는 C++/Win32 기반이며 Electron이나 .NET이 필요 없습니다.

> v0.2.7 릴리스 후보 개발 중. 주요 UI는 8개 언어를 제공하며 일부 대화 상자와 동적 메시지는 영어로 표시됩니다. 안정판은 양쪽 OS 검증이 필요합니다.

## 다운로드

최신 공통 검증 커밋: ffcb877. 두 CI가 통과하면 Releases에 패키지와 SHA-256을 제공합니다.

공식 다운로드는 릴리스 페이지에 제공됩니다. 공개 README에는 테스트 링크나 임시 실행 명령을 게시하지 않습니다.

| 운영 체제 | 다운로드 |
|---|---|
| macOS 13+ / Windows x64 / x86 | [공식 릴리스](https://github.com/trisanghy/open-clipboard-pro/releases) |

## 설치 및 업데이트

macOS 13 이상: DMG를 열어 앱을 Applications에 옮긴 뒤 실행합니다. Intel 및 Apple Silicon 지원. 임시 서명만 되어 있으며 공증되지 않았습니다. 출처를 확인한 뒤 필요한 경우 개인정보 보호 및 보안에서 확인 없이 열기를 선택하세요. 직접 붙여넣기에만 손쉬운 사용 권한이 필요합니다. root로 실행하지 마세요.

Windows: 정식 버전 공개 후 Releases에서 해당 아키텍처의 EXE를 다운로드하거나 아래 설치 명령을 사용하세요. Electron과 .NET은 필요 없습니다. Windows 7 SP1은 API 목표이며 실제 호환성은 미검증입니다. 프리뷰 EXE는 Authenticode 서명이 없습니다.

관리자 권한 없이 한 명령으로 공식 안정 버전을 설치합니다. 프리뷰는 거부하며 안정 버전이 없으면 설치하지 않습니다.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows — PowerShell**

```powershell
$ErrorActionPreference="Stop"; $p=Join-Path $env:TEMP ([Guid]::NewGuid().ToString()+".ps1"); try { Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1 -OutFile $p; powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p } finally { Remove-Item $p -ErrorAction SilentlyContinue }
```

## 기능 및 사용법

- 클립보드 기록, 검색, 즐겨찾기, 텍스트·이미지·파일·서식 데이터 캡처.
- 한 번 클릭하면 복사, 두 번 클릭하면 권한과 대상 포커스가 허용할 때 직접 붙여넣기.
- 행 위에 마우스를 올리면 핀 표시. 클릭하여 상단 고정, 다시 클릭하여 해제. 자동 정리 시 고정 항목 유지.
- 우클릭하여 텍스트 수정 또는 별도 플로팅 메모 열기. 서식 텍스트는 일반 텍스트로 저장. 이미지·파일 자체 수정은 미지원.
- 플로팅 메모: 제목, 내용, 색상, 항상 위, 숨기기, 다시 열기, 로컬 저장. Windows 테스트 중.
- 23개 단축키를 키 선택 또는 직접 입력으로 설정. OS 예약 조합은 사용할 수 없을 수 있습니다. Windows 테스트 중.
- 대기열, 고급 테마, 백업/복원, 폴더 동기화는 Mac이 앞서 있습니다. 기능 비교표 참조.

- 신규: Ctrl/Cmd·Shift 다중 선택, 텍스트/이미지 일괄 붙여넣기, 일괄 삭제, 유사 검색, 20개 소리 테마(60개 효과), 색상/배경 사용자 지정, 저장 용량 표시, 암호화 LAN 1:1 재연결 및 작은 파일/이미지 동기화(기본 5 MB, 1–20 MB). 여러 기기와 대용량 주문형 전송은 미완성입니다.

[macOS / Windows — Feature parity](docs/PARITY.md)

## 스크린샷과 테스트

테스트된 빌드(ffcb877)의 실제 CI 창 캡처입니다. 전체 조작 검증은 미완료입니다.

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/677826cc3765e432fcd349f8d731e0592f05e3b1/macos/screenshot.png" width="320" alt="macOS tested baseline ffcb877"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/854f201bbbd0dfa7bb40e087e726f48e62fd1f2f/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

[Test checklist](docs/TESTING.md)

## 데이터 및 개인정보

Mac: ~/Library/Application Support/Open Clipboard Pro/에 암호화되지 않은 기록과 메모 저장. Windows: %LOCALAPPDATA%\OpenClipboardPro\의 history.dat 및 notes.dat를 사용자 DPAPI로 암호화. 민감한 내용 제외 기능은 완전하지 않습니다. 비밀번호를 저장하지 마세요. Mac 폴더 동기화는 선택 사항이며 종단간 암호화가 아닙니다.

## 소스 빌드

Mac: Xcode Command Line Tools 설치 후 `bash clipboard-lab/build.sh`. Windows: 워크플로의 MinGW-w64 명령 사용. 공식 릴리스 전에 두 OS를 검증합니다.

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## 개발 및 지원

양쪽 플랫폼을 함께 수정하고 데이터, 태그, 소스 기록을 보존합니다. 오류 신고 시 OS, 아키텍처, 버전 및 빌드 번호를 알려 주세요.

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).
