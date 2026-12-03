<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

## 🌐 Languages / Ngôn ngữ

[**🇻🇳 Tiếng Việt**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.md) · [**🇬🇧 English**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.en.md) · [**🇨🇳 简体中文**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.zh-CN.md) · [**🇯🇵 日本語**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ja.md) · [**🇰🇷 한국어**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ko.md) · [**🇷🇺 Русский**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ru.md) · [**🇪🇸 Español**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.es.md) · [**🇫🇷 Français**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.fr.md)

## 한 명령으로 설치

업데이트 전 앱을 종료하세요. 추가 도구 없이 Stable 검증, 설치, 바로가기 생성 및 실행. macOS 권한은 수동 승인.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows — CMD / PowerShell**

```bat
powershell.exe -NoProfile -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))"
```

[Stable Releases](https://github.com/trisanghy/open-clipboard-pro/releases/latest)


**Mac에서 복사, Windows에서 붙여넣기. 반대 방향도 가능합니다.**


[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

텍스트, 이미지, 파일 참조와 서식 있는 내용을 저장하고 재사용합니다. Mac은 Swift/AppKit/SwiftUI, Windows는 C++/Win32 기반이며 Electron이나 .NET이 필요 없습니다.


## macOS와 Windows를 연결하는 클립보드

Mac에서 복사한 링크를 Windows PC에 붙여 넣고 싶으신가요? Windows에서 찍은 스크린샷을 Mac에서 쓸 때도 마찬가지입니다. Open Clipboard Pro는 복사 기록을 저장하고 로컬 네트워크로 새 내용을 동기화합니다. 텍스트, 이미지, 작은 파일을 옮길 때 클라우드에 올리거나 자신에게 메시지를 보낼 필요가 없습니다.

<p align="center"><img src="docs/assets/clipboard-sync.svg" width="850" alt="Two-way clipboard sync over Wi-Fi / LAN"></p>

> **[v0.2.7 Stable](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7)** — v0.2.7 안정판이 출시되었습니다. 주요 UI는 8개 언어를 지원하며 일부는 영어로 표시됩니다. 양쪽 OS의 CI는 통과했지만 Word/Craft 및 LAN 동기화의 실제 기기 검증은 필요합니다.

## 크로스 플랫폼 클립보드 동기화

같은 신뢰할 수 있는 Wi-Fi / LAN에서 두 컴퓨터를 6자리 코드로 한 번 페어링합니다. 앱 재시작 후 자동 재연결하고 새 클립보드 내용을 양방향 전송합니다.

| 내용 | 동기화 |
|---|---|
| 텍스트, 링크, 코드 | 일반 텍스트, 인코딩 후 1 MiB |
| 이미지 | PNG (지원 비트맵 변환) |
| 작은 파일 | 실제 일반 파일 전송 및 수신 측 저장 |
| 큰 파일 | 한도 초과 시 자동 전송 안 함; 주문형 전송 개발 예정 |
| 기존 기록 | 전체 동기화 안 함; 최초 즐겨찾기 텍스트 교환 가능 |

**자동 전송 한도:** 기본 5 MiB. 기존 20 MB 입력 제한 제거, `0`은 사용자 설정 한도 없음. RAM 및 상대 장치에 따라 기술 한도 협상(64비트 최대 1,024 MiB, Windows x86 64 MiB). 두 장치 모두 업데이트해야 하며 요청 시 전송은 미구현.

### 연결 방법

1. 두 PC를 동일한 신뢰할 수 있는 LAN에 연결하고 앱을 엽니다.
2. Mac: 설정 → 데이터 → 페어링 허용; Windows: 메뉴 → Wi-Fi / LAN 페어링.
3. 다른 기기에서 검색 또는 사설 IP를 입력하고 6자리 코드를 입력한 뒤 호스트에서 승인합니다.
4. Sync 연결 후 복사 및 붙여넣기. 기록 일시 정지 시 공유도 중단되고 양쪽에서 기기 지우기로 해제합니다.

**개인정보:** 계정/중계 서버 없는 직접 연결, 2분 페어링 만료, 실패 횟수 제한, 256비트 신뢰 키와 AES-GCM 세션 암호화. 독립 보안 감사 전의 실험 프로토콜이며 인터넷에 포트를 공개하지 마세요.

**현재 범위:** 한 쌍, 사설 IPv4 LAN, 제한된 RAM 대기열. 인터넷, 여러 기기, 대용량 주문형 전송은 미완성이고 실제 지연 시간은 미측정입니다.

### 기록과 맞춤 설정

유사 검색, 다중 선택 및 텍스트/이미지 일괄 붙여넣기, 고정, 즐겨찾기, 대기열, 플로팅 메모, 단축키, 일괄 삭제, 50개 소리 테마(250 효과), 배경, 색상, 트레이 아이콘, 사용 용량. 주요 UI 8개 언어, 일부 영어 메시지가 남아 있습니다.

[LAN setup / troubleshooting](docs/LAN-PAIRING.md) · [Feature parity](docs/PARITY.md)

## 다운로드

`6c4a8aa` · [macOS CI PASS](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46831975731) · [Windows CI PASS](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46831975746) · [Stable v0.2.7](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7)

| 운영 체제 | 다운로드 |
|---|---|
| macOS 13+ Universal | [DMG](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-universal.dmg) · [SHA-256](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [EXE](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-x86_64.exe) · [ZIP](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [EXE](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-i686.exe) · [ZIP](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [SHA256SUMS.txt](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/SHA256SUMS.txt) |

## 설치 및 업데이트

macOS 13 이상: DMG를 열어 앱을 Applications에 옮긴 뒤 실행합니다. Intel 및 Apple Silicon 지원. 안정판은 ad-hoc 서명만 되어 있으며 공증되지 않았습니다. 출처를 확인한 뒤 필요한 경우 개인정보 보호 및 보안에서 확인 없이 열기를 선택하세요. 직접 붙여넣기에만 손쉬운 사용 권한이 필요합니다. root로 실행하지 마세요.

Windows: Releases에서 해당 아키텍처의 EXE를 다운로드하거나 아래 설치 명령을 사용하세요. Electron과 .NET은 필요 없습니다. Windows 7 SP1은 API 목표이며 실제 호환성은 미검증입니다. 안정판 EXE는 Authenticode 서명이 없습니다.

관리자 권한 없이 한 명령으로 공식 안정 버전을 설치합니다. 프리뷰는 거부하며 안정 버전이 없으면 설치하지 않습니다.

**macOS — Terminal**

Terminal 설치 프로그램은 기존 설치 위치를 유지하며 SHA-256과 서명을 확인합니다. 중복 설치가 있으면 앱을 종료하고 이전 복사본을 제거한 후 다시 실행하세요. 기록은 별도로 저장됩니다.

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; chmod u+x "$p"; /bin/bash "$p"'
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



[macOS / Windows — Feature parity](docs/PARITY.md)

## 스크린샷과 테스트

Stable v0.2.7 — CI screenshots: macOS and Windows x64, source `6c4a8aa`. [Release](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7).

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/macos-screenshot.png" width="320" alt="macOS CI 6c4a8aa"> | <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/windows-x86_64.png" width="320" alt="Windows x64 CI 6c4a8aa"> |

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


새 기능: Ctrl/Cmd+A 전체 선택, Ctrl/Cmd+D 선택 해제. 최대 1,000개, 64비트 1 GiB(x86 64 MiB) 일괄 붙여넣기. 복사·붙여넣기·직접 붙여넣기·전체 선택·잘라내기 소리 독립 설정. macOS 현재 데스크톱에 표시, 기본 언어 베트남어.
