## Tiếng Việt
- macOS: thumbnail tối đa 96px, cache 4 MiB/128 mục, đọc kích thước từ metadata.
- Không dựng giao diện khi khởi động ẩn; giải phóng giao diện và thumbnail cache sau 10 giây ẩn, dựng lại khi mở.
- Ghi lịch sử JSON theo từng mục, thay thế nguyên tử và trì hoãn ghi 0,8 giây; không đổi định dạng lịch sử.
- Tương thích bộ công cụ CLT không có SwiftUI State macro.
- Windows: nâng phiên bản đồng bộ, không tuyên bố có tối ưu bộ nhớ macOS trên Windows.
- Chưa chuyển SQLite hoặc tách payload ảnh; chưa đo mức giảm RAM và nhiệt trên máy thật. Bộ cài macOS ad-hoc signed, Windows chưa ký Authenticode.

## English
- Bounded 96px thumbnails and metadata-only image dimensions.
- Lazy main UI; release hidden history UI and thumbnail cache after ten seconds.
- Stream existing JSON format clip by clip, atomic replacement, 0.8-second debounce.
- CLT compatibility without SwiftUI State macro.
- Windows version alignment; no claim of equivalent memory changes.
- No SQLite migration or measured hardware memory/thermal improvement yet.
