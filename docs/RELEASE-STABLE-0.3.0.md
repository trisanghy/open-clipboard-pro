## Tiếng Việt
- Quản lý clipboard trên điện thoại qua mã QR riêng tư (mạng nội bộ Wi-Fi/LAN và HTTPS Quick Tunnel có kiểm tra DNS-over-HTTPS khi hệ thống trả lỗi `-1003`).
- Truyền tệp và thư mục tự đóng ZIP tốc độ cao bằng HTTP Parallel 8 (4 MiB/phân đoạn, đọc buffer trực tiếp trên iOS/WebKit, bật `TCP_NODELAY`), hỗ trợ lưu vào Clipboard, Downloads, Desktop, Documents, Movies, Music và Pictures trên Mac.
- Giao diện web tinh gọn hơn: đã xóa phần hiển thị giao thức, chẩn đoán nâng cao và nút/chức năng kiểm tra tốc độ mạng.
- Ứng dụng Mac: đã bỏ nút **Hủy lượt tải tệp hiện tại** và tự động hủy lượt tải đang chạy khi chuyển chế độ chia sẻ hoặc chọn tệp mới.
- macOS: bổ sung ảnh xem trước cho tệp nhận được; cập nhật tự động dùng phiên không cache qua GitHub ref.
- Windows: nâng phiên bản đồng bộ `0.3.0` từ bản Windows đã xác minh trên `main` (trình quản lý QR nội bộ, giao diện popup theo chủ đề, cuộn mượt). Bộ cài macOS ký ad-hoc, Windows chưa ký Authenticode.

## English
- Phone Manager (macOS): private QR sharing over local Wi-Fi/LAN and HTTPS Quick Tunnel with DoH-resolved IPv4 TLS fallback when system DNS returns `-1003`.
- Fast uploads: HTTP Parallel 8 (4 MiB segments) as primary transport with exact-byte retry checks, `TCP_NODELAY`, materialized ArrayBuffer reads on iOS/WebKit, auto-zipped folder uploads, and persistent save destinations (Clipboard, Downloads, Desktop, Documents, Movies, Music, Pictures).
- Cleaner web UI: removed protocol display, advanced diagnostics, and the network speed test button/endpoint.
- macOS app: removed the manual "Cancel current upload" button and automatically cancel in-flight uploads when switching sharing mode or selecting a new file.
- macOS desktop: bounded preview thumbnails for received files and ephemeral no-cache updater ref checks.
- Windows: aligned version `0.3.0` on the verified `main` Windows build (local QR manager, themed popups, smooth scrolling). macOS DMG is ad-hoc signed; Windows binaries are not Authenticode-signed.

Build source: 6b926b0004bd180c348d534e39a9c515c72bd264
macOS CI: 50657733397
Windows CI: 50657733486
