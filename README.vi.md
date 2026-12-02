<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**Trình quản lý clipboard native gọn nhẹ cho macOS và Windows.**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Lưu lại văn bản, hình ảnh, đường dẫn tệp và nội dung định dạng để sử dụng lại nhanh chóng. macOS dùng Swift/AppKit/SwiftUI, Windows dùng C++/Win32; không cần Electron hay .NET.

> Bản thử nghiệm — chưa có Stable. Windows còn thiếu tính năng và chưa hoàn tất kiểm thử tương tác. README đa ngôn ngữ không đồng nghĩa giao diện ứng dụng đã hỗ trợ các ngôn ngữ đó (hiện Việt/Anh).

## Tải xuống

Các bản thử macOS và Windows x86/x64 bên dưới đều build và vượt qua kiểm thử clipboard/lưu dữ liệu tại commit b1600b2. Đây là Preview đã kiểm thử, chưa phải Stable và chưa chứng minh đồng bộ đủ chức năng.

| Platform | Download |
|---|---|
| macOS 13+ | [DMG macOS Universal](https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/OpenClipboardPro-universal.dmg) · [Mã kiểm tra SHA-256](https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [Windows EXE 64-bit](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-x86_64.exe) · [ZIP Portable](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [Windows EXE 32-bit](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-i686.exe) · [ZIP Portable](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [Mã kiểm tra SHA-256](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/SHA256SUMS.txt) |
| Source | [ZIP (b1600b2)](https://github.com/trisanghy/open-clipboard-pro/archive/b1600b2b3a18c976a152aee891432ef47068c490.zip) |
| Release | [Releases](https://github.com/trisanghy/open-clipboard-pro/releases) |

[Trạng thái CI và bản thử mới nhất — macOS](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Build metadata](https://github.com/trisanghy/open-clipboard-pro/tree/preview-builds/macos)

## Cài đặt và cập nhật

macOS 13 trở lên: mở DMG, kéo Open Clipboard Pro vào Applications rồi mở ứng dụng. Dùng chung cho Intel và Apple Silicon. Bản thử ký ad-hoc, chưa notarize; nếu bị chặn, chỉ chọn Privacy & Security → Open Anyway sau khi xác minh nguồn. Cấp quyền Trợ năng để dán trực tiếp; không chạy bằng root.

Windows: tải EXE đúng kiến trúc từ artifact CI thành công, giải nén nếu cần rồi chạy với quyền người dùng thường. Không cần cài đặt, Electron hoặc .NET. Windows 7 SP1 chỉ là mục tiêu API, chưa kiểm chứng trên hệ điều hành thật. EXE chưa ký Authenticode.

Mở bản macOS mới nhất đã build thành công, không cài vào máy (không cần Git, Xcode hay admin):

```bash
curl -fL 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/launchers/Mo_Open_Clipboard_Pro.command' -o "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && chmod +x "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && /bin/bash "$HOME/Desktop/Mo_Open_Clipboard_Pro.command"
```

## Tính năng và cách sử dụng

- Lịch sử clipboard: tìm kiếm, yêu thích, lưu văn bản, ảnh, tệp và nội dung định dạng.
- Bấm một lần để copy; bấm đúp để dán trực tiếp khi đủ quyền và cửa sổ đích được kích hoạt.
- Rê chuột lên dòng để hiện icon ghim; bấm ghim đưa lên đầu, bấm lại để bỏ. Mục ghim được giữ khi tự dọn hoặc xóa hàng loạt.
- Chuột phải để sửa văn bản hoặc mở ghi chú nổi riêng. Khi sửa văn bản định dạng, bản lưu chuyển thành văn bản thuần; không sửa ảnh/tệp như văn bản.
- Ghi chú nổi: tiêu đề, nội dung, màu sắc, luôn nổi, ẩn/mở lại, lưu cục bộ. Windows vẫn cần kiểm thử.
- Tùy chỉnh 23 phím tắt bằng cách chọn phím hoặc gõ trực tiếp; tránh tổ hợp bị hệ điều hành giữ chỗ. Windows vẫn cần kiểm thử.
- Hàng đợi, theme nâng cao, sao lưu/khôi phục và đồng bộ thư mục: macOS có nhiều chức năng hơn; xem ma trận đối chiếu.

[macOS / Windows — Feature parity](docs/PARITY.md)

## Ảnh chụp và kết quả kiểm thử

Ảnh chụp cửa sổ thật từ CI của bản đã kiểm thử (b1600b2). Kiểm thử tương tác toàn diện vẫn chưa hoàn tất.

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/screenshot.png" width="320" alt="macOS tested build 10"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

<img src="https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-note-x86_64.png" width="300" alt="Windows floating note"> 

[macOS CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Test checklist](docs/TESTING.md) · [Windows x86 screenshot](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-i686.png)

## Dữ liệu và quyền riêng tư

macOS: ~/Library/Application Support/Open Clipboard Pro/ (lịch sử và ghi chú chưa mã hóa). Windows: %LOCALAPPDATA%\OpenClipboardPro\ (history.dat, notes.dat được DPAPI bảo vệ theo tài khoản). Bộ lọc nhạy cảm không tuyệt đối; tránh lưu mật khẩu và dữ liệu riêng tư. Đồng bộ thư mục Mac là tùy chọn, chưa mã hóa đầu cuối.

## Build từ mã nguồn

macOS: cài Xcode Command Line Tools, chạy `bash clipboard-lab/build.sh`. Windows: dùng MinGW-w64 theo lệnh trong workflow Windows. CI build cả hai kiến trúc. Release cần đồng bộ và kiểm thử.

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## Phát triển và hỗ trợ

Mọi thay đổi cần đối chiếu cả hai hệ điều hành; bảo toàn dữ liệu, tag và lịch sử mã nguồn. Báo lỗi kèm hệ điều hành, kiến trúc, phiên bản và build. Xem tài liệu bên dưới.

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).
