# Open Clipboard Pro

![Build macOS](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)
![Build Windows](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)

Native clipboard manager for macOS & Windows · MIT · Vietnamese / English.

Open Clipboard Pro là trình quản lý clipboard gọn nhẹ, không Electron, lưu lịch sử trên máy. Dự án được tách từ Keep Screen Awake; repository cũ không bị thay đổi.

> **Development preview:** chưa phát hành Stable. Windows đang được đồng bộ với macOS. Release chỉ sau khi hoàn thành đối chiếu tính năng và kiểm thử hai nền tảng.

## Tải / Downloads

- [Releases](https://github.com/trisanghy/open-clipboard-pro/releases): bộ tải chính thức khi đủ điều kiện phát hành.
- [macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml): DMG universal Intel/Apple Silicon.
- [Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml): EXE portable x64 và x86.
- [Bản build thử macOS](https://github.com/trisanghy/open-clipboard-pro/tree/preview-builds/macos): cập nhật sau CI thành công.

## Cài đặt / Install

**macOS 13+:** tải DMG, mở và kéo ứng dụng vào Applications. Bản thử ký ad-hoc, chưa notarize; dùng Open Anyway trong Privacy & Security nếu tin cậy nguồn tải. Cấp Accessibility khi muốn dán trực tiếp. Không cần chạy ứng dụng bằng root.

**Windows:** tải EXE phù hợp kiến trúc hệ điều hành, mở trực tiếp hoặc đặt trong thư mục riêng. Không cần .NET, Electron hoặc quyền admin thông thường. Mục tiêu API Windows 7 SP1; chưa xác nhận hoạt động trên hệ điều hành cũ thực tế.

**Mở bản mới nhất trên Mac:** chạy file `launchers/Mo_Open_Clipboard_Pro.command`. Launcher xác minh SHA256, chữ ký ad-hoc và chạy bản CI đã có. Không cần Xcode để chạy bản đóng gói.

## Tính năng / Features

Xem [ma trận đồng bộ Mac/Windows](docs/PARITY.md). Các tính năng Mac gồm lịch sử đa định dạng, tìm kiếm, yêu thích, ghim đầu danh sách, sửa nội dung, ghi chú nổi, phím tắt tùy chỉnh, hàng đợi, theme, sao lưu và đồng bộ thư mục tùy chọn. Windows đang được nâng cấp; chưa tuyên bố ngang bằng.

## Ảnh chụp / Screenshots

Chỉ dùng ảnh chụp cửa sổ ứng dụng thật. CI lưu ảnh macOS và Windows trong artifacts nếu môi trường cho phép. [Xem các lần chạy CI](https://github.com/trisanghy/open-clipboard-pro/actions). Ảnh chưa được duyệt không được đưa vào README.

## Build từ mã nguồn

- macOS: Xcode Command Line Tools, `bash clipboard-lab/build.sh`.
- Windows: MinGW-w64, xem lệnh build trong `.github/workflows/clipboard-windows.yml`.
- CI: [Actions](https://github.com/trisanghy/open-clipboard-pro/actions).

## Dữ liệu & bảo mật

Mac lưu lịch sử và ghi chú tại `~/Library/Application Support/Open Clipboard Pro/`; chưa mã hóa. Windows lưu lịch sử DPAPI tại `%LOCALAPPDATA%\OpenClipboardPro\history.dat`. Bộ lọc nội dung nhạy cảm không tuyệt đối. Không cấp quyền admin chỉ để chạy ứng dụng. Xem [SECURITY](SECURITY.md).

## Phát triển

[Changelog](clipboard-lab/CHANGELOG.md) · [Kiểm thử](docs/TESTING.md) · [Quy tắc đóng góp](CONTRIBUTING.md) · [MIT License](LICENSE)

Imported source snapshot: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6). Original history retained in the old repository.
