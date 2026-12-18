# OCP Android — kế hoạch port từ desktop sang Funput

Trạng thái: kế hoạch, chưa import/build APK. Nhánh `android` tách từ main tại `2ca925426e2cde96653b3cc59cd2dc7e2bd0ce08`. Không thay đổi main, lab, tag Stable hoặc updater desktop trong giai đoạn này.

## Nền tảng
- [ ] P0 — Import Android shell của [Funput](https://github.com/Funput/Funput) cùng funput-jni, funput-engine, từ một commit upstream cố định đã kiểm tra. Giữ MIT, copyright, thông báo giấy phép phụ thuộc; package ID riêng, không giả danh Funput. Giữ layout/theme/bộ gõ nguyên bản; Android 8+ nếu phụ thuộc cho phép.
- [ ] P0 — Giữ Telex/VNI, Anh–Việt, phục hồi từ, kiểm tra chính tả, gợi ý/học từ cục bộ, emoji, tùy chỉnh và rung/âm phím sẵn có theo audit nguồn. Không truyền ký tự đang gõ, từ điển học hoặc nội dung editor.
- [ ] P0 — Onboarding bật/chọn IME, trang cài đặt riêng, nút OCP trong toolbar, panel clipboard trong IME, ứng dụng quản lý độc lập.

## Clipboard và thao tác
- [ ] P0 — Ghi nhận clipboard hệ thống khi được Android cho phép (IME mặc định hoặc app có focus); chọn bật ghi nhận và chia sẻ riêng; tạm dừng, xóa lịch sử; chặn nội dung nhạy cảm, ô mật khẩu, FLAG/EXTRA_IS_SENSITIVE, mã ghép đôi; bộ lọc OTP không tuyệt đối.
- [ ] P0 — Văn bản, URL, mã nguồn, Unicode; timestamp, loại và nguồn thiết bị, chống trùng, giới hạn dung lượng/số mục/thời hạn; bảo toàn mục ghim.
- [ ] P0 — Tìm chính xác, không dấu, gần đúng, đảo ký tự; lọc tất cả/văn bản/ảnh/tệp/ghim/yêu thích/theo thiết bị; copy lại, chạm để dán vào editor, xem trước, chỉnh sửa/đổi tên, ghim, yêu thích, xóa, chọn nhiều, xác nhận xóa hàng loạt.
- [ ] P1 — Lưu HTML/formatted text khi Android và editor hỗ trợ, fallback plain text; hình ảnh (PNG), preview/thumbnail; đọc URI có quyền và lưu tệp thực vào app-private storage, không chỉ đường dẫn desktop; nhận/gửi qua Sharesheet, SAF, FileProvider; không đòi quyền toàn bộ bộ nhớ.
- [ ] P1 — Dán ảnh/tệp qua commitContent và MIME/URI grants nếu editor hỗ trợ; nếu không, copy hoặc Share/Open/Save. Không giả lập dán thành công.
- [ ] P1 — Dán gộp văn bản với dấu phân cách/đổi thứ tự, chọn tất cả/bỏ chọn; hỗn hợp ảnh/tệp chỉ khi đích hỗ trợ hoặc dùng chia sẻ, xác nhận khi chuyển thành tên/đường dẫn; giới hạn nhỏ phù hợp heap Android, không port mức 1 GiB nguyên xi.
- [ ] P1 — Hàng đợi tuần tự, kéo sắp xếp, thêm/bỏ/clear, next, lưu bộ queue có tên, bảo vệ tham chiếu khi dọn lịch sử; chỉ tiêu thụ sau thao tác dán được gửi, không coi đó là xác nhận editor.
- [ ] P1 — Ghi chú màu, tiêu đề, nội dung, sửa/lưu cục bộ, pin, copy/dán từ panel, notification/widget tùy chọn; không yêu cầu overlay mặc định.

## Đồng bộ và truyền tệp
- [ ] P0 — OCP LAN v3 tương thích dây truyền desktop: discovery IPv4, nhập IP, ghép đôi hai chiều PIN 6 số/2 phút/3 lần, host xác nhận, P-256 ECDH, transcript binding, AES-GCM, trust secret 256-bit, mutual auth, directional keys, sequence checks. Port bằng test vector từ nguồn, không tự chế crypto hoặc coi QR là PIN.
- [ ] P0 — Đồng bộ văn bản Mac↔Android, Windows↔Android (từng cặp), 1 MiB encoded cap; trạng thái online/offline/đang gửi/lỗi, reconnect, forget/revoke, tạm dừng xóa queue chờ; dedupe/echo suppression, race với clipboard local, không ghi đè nội dung mới khi đến chậm.
- [ ] P1 — PNG wire format, giới hạn kích thước ảnh, tệp thực tối đa 32/tin theo desktop v3, ngưỡng tự gửi mặc định 5 MiB tùy chỉnh (0 chỉ bỏ ngưỡng người dùng), thương lượng giới hạn an toàn theo heap/disk/peer, queue bounded, progress/cancel/retry; không OOM, không path traversal. Favorite plain text initial exchange nếu tương thích và được đồng ý; không tự mirror toàn bộ history.
- [ ] P1 — Quản lý điện thoại/QR macOS hiện có: audit giao thức web riêng, mở/scan QR theo thao tác rõ ràng, quản lý phiên LAN/Internet nếu phiên bản hỗ trợ, consent/phạm vi/expiry/revoke, download/upload được chọn, tiến độ; không lưu bearer/link phiên vào history/log; dùng HTTPS với Internet và kiểm tra mô hình bảo mật. Không nhầm với LAN v3, không tuyên bố Windows có sẵn phone manager.
- [ ] P2 — Truyền tệp lớn theo chunk vào đĩa/resume, folder/ZIP an toàn, tải theo nhu cầu (khác cơ chế web upload chunk sẵn trên Mac); nâng cấp giao thức có version/capabilities và desktop tương ứng trước khi phát hành.
- [ ] P2 — Nhiều thiết bị Mac+Windows+Android đồng thời, danh sách thiết bị tin cậy/định tuyến, ID sự kiện, TTL chống vòng lặp, xung đột, opt-in per peer, desktop migration tương thích ngược. Không quảng cáo 3-way hay sync nền qua Internet khi chưa có.
- [ ] P1 — Lifecycle: mạng thay đổi, sleep/Doze, reboot, tiến trình bị kill, notification rõ ràng; foreground service chỉ khi đúng loại/quyền và có thao tác hợp lệ, không bảo đảm luôn online; local-network permission theo API/target SDK; không root, Accessibility, VPN hoặc mở port Internet để lách quyền.

## Cài đặt, cá nhân hóa, dữ liệu
- [ ] P1 — Chủ đề Light/Dark/System/AMOLED, palette và accent riêng, hình nền, cỡ/chiều cao, độ tương phản, accessibility, responsive tablet/landscape; giữ giao diện gõ Funput.
- [ ] P1 — 50 theme/250 hiệu ứng OCP (copy/paste/direct-paste/select-all/cut); công tắc từng loại/master, preview/volume; chỉ phát thao tác quan sát được trong app/IME, không theo dõi phím toàn hệ thống; tránh trùng âm Funput.
- [ ] P1 — Việt mặc định và 8 ngôn ngữ OCP (vi/en/zh-CN/ja/ko/ru/es/fr), localize lỗi, onboarding, settings. Phím tắt desktop 23 binding chuyển sang nút/gesture tùy chỉnh và phím cứng được IME nhận, không hook toàn hệ thống.
- [ ] P1 — App exclusion best-effort theo editor đã biết, chế độ riêng tư, khóa UI khi cần, thiết lập retention/quota, dung lượng/cleanup cache, thumbnail lazy, storage DB có migration và corruption recovery. Khóa/trust dùng Android Keystore; mã hóa dữ liệu nhạy cảm, loại khỏi auto backup và redact log.
- [ ] P1 — Backup/restore qua SAF có version/integrity và tùy chọn mã hóa; không xuất trust secret hoặc OTP. Folder sync desktop chuyển sang thư mục người dùng chọn (SAF), P2 sau kiểm tra định dạng/xung đột.
- [ ] P1 — Hỗ trợ notification tùy chọn, diagnostics không chứa clipboard, phiên bản/build, help, credits, licenses. Cập nhật qua Google Play hoặc APK ký đúng package/cert, checksum và xác nhận người dùng, không silent install; dữ liệu giữ qua update, downgrade chỉ nếu schema tương thích.

## Kiến trúc và kiểm thử
- [ ] P0 — Tách IME/UI, clipboard/storage, sync/crypto/transport, settings; không I/O mạng/đĩa nặng trên luồng gõ, không sửa engine Rust nếu không cần. Pin upstream SHA và phương thức cập nhật upstream; kiểm tra phụ thuộc và license.
- [ ] P0 — CI Gradle/Rust/JNI build, unit/lint, APK debug, artifact checksum, versionCode tăng khi đổi bản build; release ký bằng key riêng ngoài repo, không ghi secret. Test vectors crypto/handshake/framing, mock peer desktop, malformed packets/limits/replay/revoke/echo.
- [ ] P0 — Instrumentation + emulator API 26/29/33 và target mới; Telex regression, latency/RAM/CPU/pin so với Funput gốc; real-device Samsung/Pixel/Xiaomi và clipboard text/ảnh/tệp với Zalo, Messenger, Telegram, Chrome, Docs; test 2 chiều Mac và Windows, mạng mất/khôi phục, rotate, process death, screen lock, password, OTP, pause, uninstall/update; phân biệt CI với test thật.
- [ ] P0 — Không gọi Stable trước khi các test bắt buộc và kiểm thử máy thật đạt; cập nhật ma trận parity và changelog; không merge main tự động.

P0 = nền/MVP; P1 = hoàn thiện parity phù hợp Android; P2 = tính năng mới hoặc cần nâng cấp desktop. Nguồn đối chiếu: README.md, docs/PARITY.md, docs/LAN-PAIRING.md, clipboard-lab/CHANGELOG.md tại baseline; [Android clipboard](https://developer.android.com/about/versions/10/privacy/changes), [IME rich content](https://developer.android.com/develop/ui/views/touch-and-input/image-keyboard), [Funput Android](https://docs.funput.app/docs/install/android/).
