## Tiếng Việt
- **Windows (`0.3.1`) — Kết xuất mượt mà không nhấp nháy**: bổ sung double-buffering toàn diện (`DoubleBuf`) cho cửa sổ chính, danh sách lịch sử/hàng đợi, nút bấm, Cài đặt, Quản lý QR/Điện thoại, Xem trước và Ghi chú; thêm bộ đệm hình nền/gradient (`BgCache`), bộ đệm ảnh thu nhỏ LRU (`ThumbCache`), bố cục `BeginDeferWindowPos` và thanh cuộn tối theo chủ đề.
- **Windows — Đồng bộ hoàn chỉnh Quản lý trên điện thoại qua QR với macOS**: bộ mã hóa QR ISO/IEC 18004 (Version 1–15, ECC M), chọn chế độ Tự động / LAN / Internet (Cloudflare Quick Tunnel `cloudflared` 2026.12.0 xác minh SHA-256), chọn nội dung chia sẻ, thời hạn phiên (theo phút hoặc Không giới hạn), danh sách thiết bị đang kết nối, và tải tệp tốc độ cao song song 8 kết nối lưu vào Clipboard, Downloads, Desktop, Documents, Videos, Music hoặc Pictures.
- **Windows — Đồng bộ Cửa sổ chính và 8 trang Cài đặt**: thanh công cụ 8 nút linh hoạt, tab kèm bộ đếm trực tiếp, tìm kiếm & 3 bộ lọc, thanh thao tác dán gộp nhiều mục, chuyển đổi văn bản chuột phải, lưới xem trước chủ đề và nhập giới hạn lịch sử tùy chỉnh.
- **macOS (`0.3.1`)**: tự động dọn tệp mồ côi trong `Phone Imports` và `LAN Received` khi xóa mục, cắt lịch sử, đồng bộ hoặc khởi động lại; bổ sung mốc giới hạn lịch sử (`50`–`5.000`, `Không giới hạn`, **Tùy chọn…**); hiển thị thiết bị đã kết nối trong bảng QR, biểu tượng web SVG khử răng cưa, nút phía trên trong suốt với hình nền tùy chỉnh và căn đều 3 nút góc trên phải.
- **Trình cài đặt Stable**: hỗ trợ lệnh cài rút gọn kèm tự thiết lập quy tắc tường lửa mạng riêng tư (Private LAN). Bộ cài macOS ký ad-hoc; tệp thực thi Windows chưa ký Authenticode.

## English
- **Windows (`0.3.1`) — Smooth, zero-flicker Win32 rendering**: full offscreen double buffering (`DoubleBuf`) across main window, history/queue lists, buttons, Settings, QR/Phone Manager, Preview, and Notes Manager, backed by cached gradient/wallpaper surface (`BgCache`), LRU thumbnail cache (`ThumbCache`), `BeginDeferWindowPos` layout, and dark-mode scrollbars.
- **Windows — Full macOS QR / Phone Manager parity**: ISO/IEC 18004 QR Model 2 encoder (Versions 1–15, ECC M), Auto / Local / Internet modes (pinned `cloudflared` 2026.12.0 verified by SHA-256), shared-content picker, configurable expiry (minutes / Unlimited), connected devices list, and 8-connection parallel chunked uploads with destination selection (Clipboard, Downloads, Desktop, Documents, Videos, Music, Pictures) and orphaned-file cleanup.
- **Windows — Main window & 8-page Settings parity**: responsive 8-action toolbar, live-count navigation tabs, search pill & 3 filter dropdowns, multi-select batch bar, right-click text transforms, miniature theme preview grid, and custom history limit input.
- **macOS (`0.3.1`)**: automatic cleanup of orphaned files in `Phone Imports` and `LAN Received`, updated history limit presets (`50`–`5,000`, `Unlimited`, **Custom…**), connected device names in the QR panel, anti-aliased SVG web icons, translucent top buttons on custom wallpapers, and equal-sized top-right header buttons.
- **Stable installer**: short one-line install commands with scoped Private LAN firewall setup. macOS DMG is ad-hoc signed; Windows binaries are not Authenticode-signed.

Build source: ffbdd8b7b4818e18f31524fe9d70d3fb9f5c69ec
macOS source: 7a70ad0c8fb59fba9682d718c28f549b52995ba2 (identical macOS tree)
macOS CI: 50773074699
Windows CI: 52231982996
