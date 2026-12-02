# Open Clipboard Pro v0.2.7 — Release candidate

Native Swift/AppKit/SwiftUI for macOS 13+ (Universal Intel/Apple Silicon); native C++/Win32 Windows x86/x64. No Electron or .NET runtime.

## Headline: Copy on Mac. Paste on Windows. And back again.

The central feature is a shared clipboard across two trusted macOS/Windows computers on the same private Wi-Fi/LAN. Pair once using a six-digit code and explicit host approval. When both apps reopen, they attempt to reconnect automatically, so new clipboard text, PNG images and small regular files can travel in either direction. No account or cloud relay is required. A small file arrives as a local file, not merely a path pointing at the other computer.

- **Automatic media limit:** 5 MB default, manual entry 1–20 MB; total size per copy, internally MiB.
- **Control:** Sync status, local storage indicator, pause capture and sharing, forget trusted peer.
- **Security:** two-minute pairing, limited attempts, persistent trust secret, fresh authenticated AES-GCM sessions. Experimental protocol; not independently audited.
- **Current limits:** one peer, local IPv4 only, text encoded cap 1 MiB, bounded in-memory queue; no multi-device or deferred large-file support yet.

[Full sync setup and troubleshooting](https://github.com/trisanghy/open-clipboard-pro/blob/main/docs/LAN-PAIRING.md)

## Highlights
- Eight core interface languages: English, Vietnamese, Simplified Chinese, Japanese, Korean, Russian, Spanish, French. Some dialogs and dynamic messages use English fallback.
- Clipboard history, pinned/favorite items, smart accent-insensitive and fuzzy search, batch delete, notes, shortcuts and queue.
- Ctrl/Cmd + Click and Shift + Click select multiple items; text and images can be combined into a single paste in compatible rich editors.
- 20 original offline sound themes, 60 cues, independent controls. Custom accent, wallpaper, storage footer, tray/menu icon visibility.
- Encrypted one-peer LAN pairing with a six-digit code, automatic reconnect, new text/image/small-file sync, adjustable 5 MB default threshold.

## Downloads
macOS Universal DMG; Windows 32-bit and 64-bit EXE and portable ZIP; SHA-256 checksums. Genuine CI window captures included with matching source revision. Source archive automatically supplied by GitHub.

## Known limitations
Release candidate, not Stable. No complete localization, deferred large-file delivery, multi-device sync, full feature parity, real two-machine LAN or complete target-editor interaction verification. Legacy Windows compatibility not verified. macOS is ad-hoc signed, not notarized; Windows binaries are unsigned. Stable one-command installers intentionally reject prereleases.

## Tiếng Việt
**Copy trên Mac, dán trên Windows và ngược lại.** Điểm nổi bật là đồng bộ clipboard trực tiếp qua Wi-Fi/LAN: ghép đôi mã 6 số một lần, tự kết nối lại, chia sẻ văn bản, ảnh PNG và tệp nhỏ hai chiều; không cần tài khoản hay máy chủ trung gian. Ngưỡng mặc định 5 MB, nhập 1–20 MB. Có tạm dừng đồng bộ, quên thiết bị, chỉ số dung lượng và mã hóa theo phiên. Hiện chỉ một cặp máy trong mạng nội bộ, chưa có nhiều thiết bị hay tải tệp lớn khi dán.

Bản ứng viên phát hành, chưa phải Stable. Giao diện chính 8 ngôn ngữ, chọn nhiều mục và dán gộp văn bản/ảnh, tìm thông minh, 60 âm, ảnh nền, chỉ số dung lượng và đồng bộ LAN một cặp máy. Tải đúng kiến trúc, kiểm tra SHA-256; chưa hoàn thiện đồng bộ nhiều máy, tải tệp lớn khi dán và kiểm thử tương tác toàn diện.
