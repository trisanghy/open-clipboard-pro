# Open Clipboard Pro v0.2.7 Stable

Copy on Mac, paste on Windows — and back again. Native macOS 13+ Universal (Intel/Apple Silicon) and Windows x86/x64; no Electron or .NET.

## Highlights
- Two-way encrypted clipboard sync on trusted private Wi-Fi/LAN: text, PNG images and small files, six-digit pairing, automatic reconnect, local storage usage.
- Automatic media threshold defaults to 5 MiB, accepts nonnegative integers (0 removes the user threshold); technical transfer limits still apply.
- Clipboard history, favorites, pinning, fuzzy/accent-insensitive search, batch deletion, floating notes, queue and shortcuts.
- Cmd/Ctrl and Shift multi-select, single grouped paste of mixed text/images into compatible rich editors; latest macOS build restores fast single-paste and reusable clipboard. Cmd/Ctrl+D deselects.
- 50 original offline sound themes / 250 cues, customizable appearance, eight main interface languages.

## Download and verification
Universal DMG, Windows x86/x64 EXE and portable ZIP, SHA-256 files and actual CI window screenshots. Mac build 57. Both platform workflows succeeded on source 6c4a8aace471c859bedb714fc5e6f7416620d079.
- [macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46831975731)
- [Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46831975746)

## Known limits
CI verifies native builds, smoke tests and clipboard capture/interaction. It does not establish compatibility with every editor, particularly large mixed-image pastes in Microsoft Word and Craft; real-device retesting is still needed. Two-device LAN sync, audio playback and older Windows versions are not fully validated on physical hardware. LAN supports one peer, IPv4, no internet relay or deferred large-file delivery; protocol not independently audited. Some localized dialogs remain English. macOS is ad-hoc signed, not notarized; Windows binaries are unsigned. After updating Mac, remove and re-add Accessibility permission if required.

## Tiếng Việt
Bản ổn định v0.2.7: đồng bộ clipboard Mac–Windows qua Wi-Fi/LAN, ảnh và tệp nhỏ, tìm kiếm thông minh, ghim/yêu thích, chọn nhiều mục, dán gộp, 50 chủ đề âm thanh và 8 ngôn ngữ chính. Bản Mac build 57 khôi phục dán gộp nhanh và khả năng dán lại nội dung. CI hai nền tảng đã đạt; chưa xác nhận lại dán nhiều ảnh trong Word/Craft trên thiết bị thật. Tải đúng kiến trúc và kiểm tra SHA-256. Không cần tài khoản hoặc cloud relay. Tệp quá giới hạn, đồng bộ Internet, nhiều thiết bị chưa hỗ trợ.
