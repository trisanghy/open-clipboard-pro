## Tiếng Việt
- **Windows (`0.3.2`) — Sửa danh sách QR clip & nâng cấp bảo mật/phím tắt**: khắc phục hiển thị danh sách mục trong Quản lý QR/Điện thoại, bổ sung danh sách ứng dụng bỏ qua ở mục Quyền riêng tư (Privacy app checklist), tùy chỉnh phím tắt Sao chép/Dán/Cắt (Copy/Paste/Cut) và nhúng biểu tượng ứng dụng trực tiếp vào tệp thực thi `.exe`.
- **Trình cài đặt Windows ổn định hơn trên PowerShell 5.1**: khắc phục lỗi `File.Replace` khi nâng cấp trên Windows PowerShell 5.1 bằng cách đóng sạch tiến trình cũ và chờ nhả khóa tệp, đồng bộ toàn bộ shortcut (Start Menu, Desktop, `HKCU:\...\Run`, thư mục cũ `%LOCALAPPDATA%\Open Clipboard Pro\`), đồng thời bổ sung script cài bản Preview riêng (`install/windows-preview.ps1`).
- **macOS (`0.3.2` — dùng chung bản dựng ổn định đã xác minh)**: tự động dọn tệp mồ côi trong `Phone Imports` và `LAN Received`, mốc giới hạn lịch sử (`50`–`5.000`, `Không giới hạn`, **Tùy chọn…**), hiển thị thiết bị đã kết nối trong bảng QR và giao diện SVG khử răng cưa.
- **Trình cài đặt Stable**: hỗ trợ lệnh cài rút gọn kèm tự thiết lập quy tắc tường lửa mạng riêng tư (Private LAN). Bộ cài macOS ký ad-hoc; tệp thực thi Windows chưa ký Authenticode.

## English
- **Windows (`0.3.2`) — QR clip list fix, Privacy app checklist, custom shortcuts & embedded icon**: fixed the QR/Phone Manager clip list rendering, added a Privacy app exclusion checklist, added customizable Copy/Paste/Cut shortcuts, and embedded the native application icon directly into the Windows `.exe`.
- **Windows installer hardening for PowerShell 5.1**: fixed `File.Replace` upgrade crashes on Windows PowerShell 5.1 by cleanly closing running processes and waiting for file locks to release, synchronized all shortcuts (Start Menu, Desktop, `HKCU:\...\Run`, legacy `%LOCALAPPDATA%\Open Clipboard Pro\`), and added a dedicated `install/windows-preview.ps1` script.
- **macOS (`0.3.2` — verified identical macOS build)**: automatic cleanup of orphaned files in `Phone Imports` and `LAN Received`, updated history limit presets (`50`–`5,000`, `Unlimited`, **Custom…**), connected device names in the QR panel, and anti-aliased SVG web icons.
- **Stable installer**: short one-line install commands with scoped Private LAN firewall setup. macOS DMG is ad-hoc signed; Windows binaries are not Authenticode-signed.

Build source: 42a5fb78c0cd89fbcaf4b509c8510f2063a95714
macOS source: 7a70ad0c8fb59fba9682d718c28f549b52995ba2 (identical macOS tree)
macOS CI: 50773074699
Windows CI: 52281506673
