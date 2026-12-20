<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Biểu tượng Open Clipboard Pro"></p>

# Open Clipboard Pro

### 0.3.0 — Quản lý trên điện thoại, truyền tệp nhanh HTTP Parallel 8 và đồng bộ giao diện Windows

Quản lý clipboard trên điện thoại qua mã QR (nội bộ Wi-Fi/LAN và HTTPS Quick Tunnel với kiểm tra DNS-over-HTTPS khi hệ thống trả lỗi `-1003`). Tải tệp và thư mục đóng gói ZIP tốc độ cao qua HTTP Parallel 8 (4 MiB/phân đoạn, đọc buffer trực tiếp trên iOS/WebKit, bật `TCP_NODELAY`), hỗ trợ lưu vào Clipboard, Downloads, Desktop, Documents, Movies, Music và Pictures trên Mac. Giao diện web gọn hơn (đã bỏ hiển thị giao thức và chẩn đoán nâng cao); trên ứng dụng Mac tự động hủy lượt tải tệp đang chạy khi chuyển chế độ chia sẻ. Bổ sung ảnh xem trước cho tệp nhận được trên macOS và đồng bộ trình quản lý QR + giao diện native trên Windows. [Bản phát hành mới nhất](https://github.com/trisanghy/open-clipboard-pro/releases/latest).

## 🌐 Languages / Ngôn ngữ

[**🇻🇳 Tiếng Việt**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.md) · [**🇬🇧 English**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.en.md) · [**🇨🇳 简体中文**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.zh-CN.md) · [**🇯🇵 日本語**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ja.md) · [**🇰🇷 한국어**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ko.md) · [**🇷🇺 Русский**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ru.md) · [**🇪🇸 Español**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.es.md) · [**🇫🇷 Français**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.fr.md)

## Cài/cập nhật bằng một lệnh

Một lệnh ưu tiên Stable mới nhất tương thích. Chỉ khi không có Stable hoặc thiếu DMG phù hợp mới chọn bản CI đã xác minh theo kiến trúc. Xác minh checksum, kiến trúc và chữ ký trước khi cài; giữ dữ liệu và vị trí cài đặt cũ.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p" --auto'
```

**Windows — CMD / PowerShell**

```bat
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))"
```

**macOS tùy chọn:** `--auto` ưu tiên Stable; `--stable` chỉ dùng Stable, `--ci` hoặc `--universal` là lựa chọn thử nghiệm chủ động.

[Stable Releases](https://github.com/trisanghy/open-clipboard-pro/releases/latest)


**Sao chép trên Mac. Dán ngay trên Windows. Và ngược lại.**


[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Open Clipboard Pro giúp bạn tìm lại những đoạn văn bản, hình ảnh, đường dẫn tệp và nội dung có định dạng đã sao chép, ngay cả khi clipboard hiện tại đã thay đổi. Ứng dụng được viết riêng cho macOS bằng Swift/AppKit/SwiftUI và cho Windows bằng C++/Win32, không cần Electron hay .NET.


## Một clipboard chung cho macOS và Windows

Bạn đang làm việc trên Mac nhưng cần chuyển một đoạn văn bản sang PC? Hay vừa chụp ảnh màn hình trên Windows và muốn dùng ảnh đó trên Mac? Open Clipboard Pro lưu lại lịch sử sao chép và đồng bộ trực tiếp qua mạng nội bộ. Bạn có thể chuyển cả tệp nhỏ mà không phải gửi qua Zalo, email hoặc dịch vụ lưu trữ đám mây. Mã nguồn của ứng dụng được công khai.

<p align="center"><img src="docs/assets/clipboard-sync.vi.svg" width="850" alt="Đồng bộ hai chiều qua Wi-Fi / LAN"></p>

> **[v0.3.0 Stable](https://github.com/trisanghy/open-clipboard-pro/releases/latest)** — Quản lý trên điện thoại qua QR (LAN/HTTPS), tải tệp nhanh HTTP Parallel 8 (4 MiB), giao diện web tinh gọn không hiển thị giao thức hay chẩn đoán nâng cao, tự động hủy lượt tải khi chuyển chế độ trên Mac, xem trước tệp nhận được và đồng bộ tính năng Windows.

## Đồng bộ clipboard đa nền tảng — tính năng nổi bật

Bạn chỉ cần ghép đôi hai máy một lần bằng mã 6 số. Sau đó, khi mở ứng dụng trên hai thiết bị trong cùng mạng Wi-Fi hoặc LAN, chúng sẽ tự kết nối lại. Nội dung mới được đồng bộ theo cả hai chiều mà không cần mở cửa sổ Cài đặt.

| Nội dung | Cách đồng bộ |
|---|---|
| Văn bản, liên kết, mã lệnh | Văn bản thuần, tối đa 1 MiB sau đóng gói (giới hạn riêng, không phải ngưỡng ảnh/tệp) |
| Hình ảnh | PNG, có chuyển đổi ảnh bitmap tương thích |
| Tệp trong ngưỡng | Truyền nội dung tệp thực, không chỉ gửi đường dẫn |
| Tệp lớn | Tự gửi nếu trong ngưỡng và giới hạn kỹ thuật; tải theo nhu cầu khi dán chưa hỗ trợ |
| Lịch sử cũ | Không tự chuyển toàn bộ; lần ghép đôi có thể trao đổi văn bản yêu thích |

**Ngưỡng tự đồng bộ:** mặc định **5 MiB**; nhập tay số nguyên không âm theo nhu cầu, không còn trần nhập 20 MB. Nhập `0` để bỏ ngưỡng tự gửi do người dùng đặt. Cài đặt được lưu qua lần mở ứng dụng. Giới hạn truyền thực tế vẫn phụ thuộc RAM, kiến trúc và khả năng máy đối diện: tối đa lý thuyết 1.024 MiB/gói trên 64-bit, 64 MiB trên Windows 32-bit; giới hạn động khoảng 1/16 RAM (tối thiểu 20 MiB) và lấy mức nhỏ hơn giữa hai máy. Hiện trên giao diện ghép đôi. Cần cập nhật cả hai máy vì giao thức bắt tay đã đổi. Tệp vượt giới hạn kỹ thuật chưa thể tải theo nhu cầu; truyền phân đoạn ra đĩa chưa triển khai. Tệp nhận được lưu cục bộ trên máy đích.

### Kết nối trong 4 bước

1. Kết nối hai máy vào cùng mạng Wi-Fi hoặc LAN riêng tin cậy, mở Open Clipboard Pro trên cả hai.
2. Mac: Cài đặt → Dữ liệu → Cho phép ghép đôi. Windows: menu bánh răng → Ghép đôi Wi-Fi / LAN. Máy nào cũng có thể làm máy cho phép ghép đôi.
3. Máy còn lại chọn Quét thiết bị (hoặc nhập IP nội bộ của máy kia), chọn máy, nhập mã 6 số và xác nhận trên máy chủ.
4. Khi Sync báo kết nối, sao chép nội dung mới ở máy A và dán trên máy B. Tạm dừng ghi nhận sẽ tạm dừng chia sẻ; chọn Quên thiết bị ở cả hai máy để hủy ghép đôi.

**Riêng tư:** truyền trực tiếp giữa hai máy, không cần tài khoản hay máy chủ trung gian; mã ghép đôi hết hạn sau 2 phút, giới hạn lượt nhập sai; lưu khóa tin cậy 256-bit, xác thực lại và mã hóa AES-GCM theo phiên. Giao thức thử nghiệm chưa được đánh giá bảo mật độc lập; không mở cổng LAN ra Internet.

**Những giới hạn hiện tại:** ứng dụng hỗ trợ một cặp thiết bị, tự kết nối lại qua mạng LAN IPv4 và dùng hàng đợi có giới hạn trong RAM. Đồng bộ qua Internet, kết nối nhiều máy cùng lúc và tải tệp theo nhu cầu khi dán chưa được hỗ trợ. Độ trễ thực tế giữa hai thiết bị vẫn chưa được đo.

### Tìm lại, sắp xếp và sử dụng nội dung đã sao chép

| Tính năng | Trải nghiệm |
|---|---|
| Lịch sử thông minh | Tìm không dấu, gần đúng, lỗi đảo ký tự; ưu tiên kết quả chính xác. Lưu và tìm lại văn bản, ảnh, đường dẫn tệp. |
| Sao chép và dán nhanh | Bấm một lần sao chép, bấm đúp dán trực tiếp khi đủ quyền; có tùy chọn bấm một lần để dán. |
| Dán gộp | Cmd/Ctrl và Shift chọn nhiều văn bản/ảnh, tối đa 1.000 mục và 1.024 MiB (1 GiB) dữ liệu đầu vào trên hệ 64-bit (Windows 32-bit: 64 MiB); dán một lần vào trình soạn thảo hỗ trợ ảnh. Định dạng gộp có thể lớn hơn dữ liệu đầu vào và cần đủ RAM; giới hạn lịch sử và ngưỡng đồng bộ LAN là thiết lập riêng. ⌘D/Ctrl+D bỏ chọn tất cả. Nhóm chỉ có tệp giữ tham chiếu tệp; nhóm hỗn hợp hỏi xác nhận trước khi chèn đường dẫn. |
| Quản lý nội dung | Ghim lên đầu, yêu thích, hàng đợi, đổi tên, sửa văn bản, chọn nhiều mục xóa. Xóa lịch sử không xóa tệp gốc. |
| Ghi chú nổi | Cửa sổ riêng có thể chỉnh sửa, đổi màu, luôn nổi và lưu lại cục bộ. |
| Cá nhân hóa | Màu nhấn tự do, ảnh nền cá nhân, giao diện sáng/tối, ẩn icon menu/tray; 50 chủ đề âm thanh (250 hiệu ứng) có nút nghe thử. Mac có thanh chỉnh hiển thị và âm giao diện hệ thống. |
| Kiểm soát | Phím tắt tùy chỉnh, tạm dừng ghi nhận, sao lưu/khôi phục, hiển thị dung lượng cạnh Sync. Một số khả năng khác nhau giữa hai OS. |
| Native | Swift/AppKit/SwiftUI trên Mac, C++/Win32 trên Windows, không cần Electron hoặc .NET. |
| Đa ngôn ngữ | 8 ngôn ngữ giao diện chính; một số hộp thoại và thông báo còn tiếng Anh. |

[Thiết lập LAN và xử lý lỗi](docs/LAN-PAIRING.md) · [Đối chiếu tính năng](docs/PARITY.md)



### Bộ âm thanh mở rộng

50 chủ đề, 250 hiệu ứng gốc tổng hợp ngoại tuyến: khoa học viễn tưởng, arcade, bàn phím cơ, ASMR, thiên nhiên, nhạc cụ và hoạt hình. Năm thao tác có âm riêng: sao chép, dán, dán trực tiếp, chọn tất cả và cắt. Có nút nghe thử và âm lượng chung. Chưa xác nhận nghe thử trên thiết bị thật.

## Tải xuống

Khuyến nghị lệnh tự chọn Stable trước. Các liên kết macOS dưới đây chỉ dành cho người muốn thử CI; trình cài kiểm tra manifest và SHA-256.

| Hệ điều hành | Tải xuống |
|---|---|
| macOS Apple Silicon (ARM64) | [DMG](https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/preview-arm64/macos-arm64/OpenClipboardPro-arm64.dmg) · [Kênh đã xác minh](https://github.com/trisanghy/open-clipboard-pro/blob/updates/ocp-arm64/verified-update.json) |
| macOS Intel / Universal | [DMG](https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/preview-builds/macos/OpenClipboardPro-universal.dmg) · [Kênh đã xác minh](https://github.com/trisanghy/open-clipboard-pro/blob/updates/ocp-verified/verified-update.json) |
| Windows | [Cài bằng một lệnh ở trên](#càicập-nhật-bằng-một-lệnh) · [Stable Releases](https://github.com/trisanghy/open-clipboard-pro/releases/latest) |

Stable v0.3.0 có DMG Universal, EXE Windows x64/x86 và ZIP portable tương ứng.

## Cài đặt và cập nhật

macOS 13 trở lên: ưu tiên lệnh tự chọn theo phần cứng để giữ danh tính ký mã. ARM64 dùng cho Apple Silicon; Universal dùng cho cả Apple Silicon và Intel. Bản Stable ký ad-hoc, chưa notarize; nếu bị chặn, chỉ chọn Privacy & Security → Open Anyway sau khi xác minh nguồn. Cấp quyền Trợ năng để dán trực tiếp; không chạy bằng root.

### macOS: Giữ quyền Trợ năng và Giám sát đầu vào khi cập nhật

HEAD hỗ trợ giữ danh tính ký mã khi build từ source, cài bằng Terminal và cập nhật trong app. Chuyển một lần sang chứng chỉ Apple Development hoặc Developer ID hợp lệ có trong Keychain của chính người dùng: xem danh tính bằng `security find-identity -v -p codesigning`, rồi đặt `OCP_SIGN_IDENTITY` bằng SHA-1 (40 ký tự) của chứng chỉ mong muốn khi chạy `bash clipboard-lab/build.sh` hoặc installer. Không đưa chứng chỉ riêng lên GitHub.

Sau khi đã ký ổn định, các trình cập nhật mới tự nhận lại chứng chỉ của bản đang cài, xác minh designated requirement tương thích hai chiều và không hạ xuống chữ ký ad-hoc nếu thiếu chứng chỉ. Nếu không thể xác minh, giữ bản cũ. Lần chuyển từ ad-hoc có thể cần cấp quyền lại một lần. Không reset TCC, không tự cấp quyền. Không đảm bảo khi người dùng đổi/hủy chứng chỉ, reset quyền, kéo đè DMG ad-hoc trực tiếp hoặc quay lại updater cũ. Bản DMG CI vẫn ký ad-hoc; để giữ quyền hãy dùng các trình cập nhật mới, không kéo đè bằng Finder. Nếu chưa thiết lập danh tính riêng, bản ad-hoc vẫn có thể xin quyền lại. Để phân phối đồng nhất cho mọi máy cần Developer ID và notarization riêng.

**macOS — Terminal**

Cài đặt hoặc cập nhật bằng Terminal sẽ giữ nguyên vị trí bản cài trước đó trong `/Applications` hoặc `~/Applications`, kiểm tra SHA-256 và chữ ký. Nếu có hai bản cài, hãy thoát ứng dụng và loại bỏ bản trùng cũ trước khi cập nhật; dữ liệu lịch sử nằm riêng.

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; chmod u+x "$p"; /bin/bash "$p" --auto'
```

**Windows — PowerShell**

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))"
```

### Khắc phục âm thanh khi dán

Bản hiện tại bật mặc định âm sao chép, âm phím tắt dán (⌘V / Ctrl+V), âm dán trực tiếp, âm chọn tất cả (⌘A / Ctrl+A) và âm cắt (⌘X / Ctrl+X), với công tắc riêng cho từng loại. Khi cập nhật từ bản cũ, tùy chọn âm Paste được bật lại một lần; các thay đổi sau đó được lưu. Công tắc âm thanh tổng vẫn giữ nguyên. Trên Mac, nếu chưa nghe được âm dán, vào Cài đặt → Âm thanh → Nghe thử, kiểm tra quyền Trợ năng và Giám sát đầu vào, mở lại ứng dụng rồi chọn Kiểm tra lại quyền. Âm phím tắt báo thao tác phím, không xác nhận ứng dụng đích đã nhận nội dung. Bản sửa cần kiểm thử âm thanh trên thiết bị thật.

## Tính năng và cách sử dụng

- Lịch sử clipboard: tìm kiếm, yêu thích, lưu văn bản, ảnh, tệp và nội dung định dạng.
- Bấm một lần để copy; bấm đúp để dán trực tiếp khi đủ quyền và cửa sổ đích được kích hoạt. Giữ Shift để chọn một dải; ⌘/Ctrl để chọn rời; ⌘A/Ctrl+A chọn tất cả và ⌘D/Ctrl+D bỏ chọn tất cả; không dán khi không chọn mục sau khi bỏ chọn.
- Rê chuột lên dòng để hiện icon yêu thích và ghim; thời gian trên Mac căn lề phải phía trên hai icon. bấm ghim đưa lên đầu, bấm lại để bỏ. Mục ghim được giữ khi tự dọn hoặc xóa lịch sử thường; nếu chọn rõ ràng để xóa thì vẫn bị xóa.
- Chuột phải để sửa văn bản hoặc mở ghi chú nổi riêng. Khi sửa văn bản định dạng, bản lưu chuyển thành văn bản thuần; không sửa ảnh/tệp như văn bản.
- Ghi chú nổi: tiêu đề, nội dung, màu sắc, luôn nổi, ẩn/mở lại, lưu cục bộ. Windows vẫn cần kiểm thử.
- Tùy chỉnh 23 phím tắt bằng cách chọn phím hoặc gõ trực tiếp; tránh tổ hợp bị hệ điều hành giữ chỗ. Windows vẫn cần kiểm thử.
- Hàng đợi, theme nâng cao, sao lưu/khôi phục và đồng bộ thư mục: macOS có nhiều chức năng hơn; xem ma trận đối chiếu.



[Đối chiếu tính năng macOS / Windows](docs/PARITY.md)

## Ảnh chụp và kết quả kiểm thử

Stable v0.2.8 — CI screenshots: macOS and Windows x64, source `6c4a8aa`. [Release](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.8).

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.8/macos-screenshot.png" width="320" alt="macOS CI 6c4a8aa"> | <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.8/windows-x86_64.png" width="320" alt="Windows x64 CI 6c4a8aa"> |

[Danh sách kiểm thử](docs/TESTING.md)

## Dữ liệu và quyền riêng tư

macOS: ~/Library/Application Support/Open Clipboard Pro/ (lịch sử và ghi chú chưa mã hóa). Windows: %LOCALAPPDATA%\OpenClipboardPro\ (history.dat, notes.dat được DPAPI bảo vệ theo tài khoản). Bộ lọc nhạy cảm không tuyệt đối; tránh lưu mật khẩu và dữ liệu riêng tư. Đồng bộ thư mục Mac là tùy chọn, chưa mã hóa đầu cuối.

## Build từ mã nguồn

macOS: cài Xcode Command Line Tools, chạy `bash clipboard-lab/build.sh`. Windows: dùng MinGW-w64 theo lệnh trong workflow Windows. CI build cả hai kiến trúc. Release cần đồng bộ và kiểm thử.

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## Phát triển và hỗ trợ

Mọi thay đổi cần đối chiếu cả hai hệ điều hành; bảo toàn dữ liệu, tag và lịch sử mã nguồn. Báo lỗi kèm hệ điều hành, kiến trúc, phiên bản và build. Xem tài liệu bên dưới.

[Nhật ký thay đổi](clipboard-lab/CHANGELOG.md) · [Đóng góp](CONTRIBUTING.md) · [Bảo mật](SECURITY.md) · [MIT](LICENSE) · [Báo lỗi](https://github.com/trisanghy/open-clipboard-pro/issues)

Nguồn mã ban đầu: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).

### macOS: nhiều Desktop (Spaces)
Phím tắt mở clipboard sử dụng Desktop đang hoạt động thay vì chuyển về Desktop cũ. Bấm lại khi cửa sổ đang được chọn để ẩn. Cửa sổ ghi chú nổi giữ hành vi riêng. Cần xác minh thực tế với Mission Control và ứng dụng toàn màn hình.

## Cài đặt Stable mới nhất — macOS / Windows

Chỉ cài bản phát hành Stable công khai; không chọn Lab, Preview hoặc artifact CI. Các trình cài kiểm tra SHA-256 trước khi thay thế ứng dụng. Trình cài tự đóng ứng dụng cũ trước khi cập nhật, giữ dữ liệu rồi mở bản mới.

**macOS · Apple Silicon / Intel**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p" --stable'
```

**Windows · x64 / x86 (CMD / PowerShell)**

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))"
```

[GitHub Releases](https://github.com/trisanghy/open-clipboard-pro/releases)

## Hệ sinh thái Trisanghy

- [Open Media Player](https://github.com/trisanghy/open-media-player) — Trình phát nhạc và quản lý thư viện
- [Open IPTV Pro](https://github.com/trisanghy/open-iptv-pro) — Xem truyền hình trực tuyến
- [Keep Screen On](https://github.com/trisanghy/keep-screen-on-apps-schedule) — Quản lý màn hình và lịch trình
- [UE BOOM Control](https://github.com/trisanghy/ue-boom-control) — Quản lý và điều khiển loa
- [Open Clipboard Pro](https://github.com/trisanghy/open-clipboard-pro) — Lịch sử và đồng bộ clipboard

[Danh mục lệnh cài Stable dùng chung](https://github.com/trisanghy/open-clipboard-pro/blob/main/docs/ecosystem-credits.json)
