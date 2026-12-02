<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**macOS와 Windows용 가벼운 네이티브 클립보드 관리자.**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

텍스트, 이미지, 파일 참조와 서식 있는 내용을 저장하고 재사용합니다. Mac은 Swift/AppKit/SwiftUI, Windows는 C++/Win32 기반이며 Electron이나 .NET이 필요 없습니다.

> 개발 프리뷰이며 안정 버전은 아직 없습니다. Windows 기능 동등성과 실제 조작 테스트가 미완료입니다. README 번역은 앱 UI 언어 지원을 의미하지 않습니다(현재 베트남어와 영어).

## 다운로드

아래 macOS와 Windows x86/x64 프리뷰는 커밋 b1600b2에서 빌드 및 클립보드·저장 스모크 테스트를 통과했습니다. 안정 버전이나 완전한 기능 동등성을 의미하지 않습니다.

| Platform | Download |
|---|---|
| macOS 13+ | [macOS Universal DMG](https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/OpenClipboardPro-universal.dmg) · [SHA-256 체크섬](https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [Windows 64비트 EXE](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-x86_64.exe) · [포터블 ZIP](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [Windows 32비트 EXE](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-i686.exe) · [포터블 ZIP](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [SHA-256 체크섬](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/SHA256SUMS.txt) |
| Source | [ZIP (b1600b2)](https://github.com/trisanghy/open-clipboard-pro/archive/b1600b2b3a18c976a152aee891432ef47068c490.zip) |
| Release | [Releases](https://github.com/trisanghy/open-clipboard-pro/releases) |

[최신 CI 및 프리뷰 상태 — macOS](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Build metadata](https://github.com/trisanghy/open-clipboard-pro/tree/preview-builds/macos)

## 설치 및 업데이트

macOS 13 이상: DMG를 열어 앱을 Applications에 옮긴 뒤 실행합니다. Intel 및 Apple Silicon 지원. 임시 서명만 되어 있으며 공증되지 않았습니다. 출처를 확인한 뒤 필요한 경우 개인정보 보호 및 보안에서 확인 없이 열기를 선택하세요. 직접 붙여넣기에만 손쉬운 사용 권한이 필요합니다. root로 실행하지 마세요.

Windows: 성공한 CI 아티팩트에서 아키텍처에 맞는 EXE를 내려받고 일반 사용자로 실행합니다. 설치 프로그램, Electron, .NET 불필요. Windows 7 SP1은 API 목표이며 실제 호환성은 검증되지 않았습니다. Authenticode 서명 없음.

Git, Xcode, 관리자 권한 없이 최신 성공 Mac 프리뷰를 임시 실행:

```bash
curl -fL 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/launchers/Mo_Open_Clipboard_Pro.command' -o "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && chmod +x "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && /bin/bash "$HOME/Desktop/Mo_Open_Clipboard_Pro.command"
```

## 기능 및 사용법

- 클립보드 기록, 검색, 즐겨찾기, 텍스트·이미지·파일·서식 데이터 캡처.
- 한 번 클릭하면 복사, 두 번 클릭하면 권한과 대상 포커스가 허용할 때 직접 붙여넣기.
- 행 위에 마우스를 올리면 핀 표시. 클릭하여 상단 고정, 다시 클릭하여 해제. 자동 정리 시 고정 항목 유지.
- 우클릭하여 텍스트 수정 또는 별도 플로팅 메모 열기. 서식 텍스트는 일반 텍스트로 저장. 이미지·파일 자체 수정은 미지원.
- 플로팅 메모: 제목, 내용, 색상, 항상 위, 숨기기, 다시 열기, 로컬 저장. Windows 테스트 중.
- 23개 단축키를 키 선택 또는 직접 입력으로 설정. OS 예약 조합은 사용할 수 없을 수 있습니다. Windows 테스트 중.
- 대기열, 고급 테마, 백업/복원, 폴더 동기화는 Mac이 앞서 있습니다. 기능 비교표 참조.

[macOS / Windows — Feature parity](docs/PARITY.md)

## 스크린샷과 테스트

테스트된 빌드(b1600b2)의 실제 CI 창 캡처입니다. 전체 조작 검증은 미완료입니다.

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/screenshot.png" width="320" alt="macOS tested build 10"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

<img src="https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-note-x86_64.png" width="300" alt="Windows floating note"> 

[macOS CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Test checklist](docs/TESTING.md) · [Windows x86 screenshot](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-i686.png)

## 데이터 및 개인정보

Mac: ~/Library/Application Support/Open Clipboard Pro/에 암호화되지 않은 기록과 메모 저장. Windows: %LOCALAPPDATA%\OpenClipboardPro\의 history.dat 및 notes.dat를 사용자 DPAPI로 암호화. 민감한 내용 제외 기능은 완전하지 않습니다. 비밀번호를 저장하지 마세요. Mac 폴더 동기화는 선택 사항이며 종단간 암호화가 아닙니다.

## 소스 빌드

Mac: Xcode Command Line Tools 설치 후 `bash clipboard-lab/build.sh`. Windows: 워크플로의 MinGW-w64 명령 사용. 공식 릴리스 전에 두 OS를 검증합니다.

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## 개발 및 지원

양쪽 플랫폼을 함께 수정하고 데이터, 태그, 소스 기록을 보존합니다. 오류 신고 시 OS, 아키텍처, 버전 및 빌드 번호를 알려 주세요.

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).
