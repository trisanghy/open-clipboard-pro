# Cross-platform clipboard sync / Đồng bộ clipboard đa nền tảng

With Open Clipboard Pro, you can copy something on one computer and paste it on the other. New clipboard content travels directly between two trusted computers over a private IPv4 Wi-Fi or wired network, with encryption in both directions. The synchronization protocol is still experimental and has not been independently audited.

![Connection overview](assets/clipboard-sync.svg)

## Quick start / Hướng dẫn nhanh

| Step | macOS | Windows |
|---|---|---|
| Open settings | Settings → Data / Cài đặt → Dữ liệu | Gear or tray menu → Pair Wi-Fi / LAN |
| Host | Allow pairing / Cho phép ghép đôi | Allow pairing |
| Other device | Scan devices or private IP | Scan devices or private IP |
| Confirm | Enter the displayed six-digit code and approve on host | Same |
| Normal use | Copy new content; check Sync | Copy new content; check Sync |

You can start pairing from either a Mac or a Windows PC. The computer displaying the code must approve the request. You have two minutes and up to three attempts during the initial pairing window. Only accept requests you recognize. Once paired, the computers reconnect automatically when both apps are running on the same reachable private network. You can close Settings after pairing.

**Tiếng Việt:** Hãy kết nối hai máy vào cùng mạng nội bộ và mở Open Clipboard Pro trên cả hai. Trên một máy, bật Cho phép ghép đôi; trên máy còn lại, quét thiết bị hoặc nhập địa chỉ IP nội bộ, nhập mã 6 số rồi xác nhận yêu cầu trên máy đầu tiên. Sau khi kết nối, bạn có thể sao chép văn bản, ảnh hoặc tệp nhỏ trên máy này và dán trên máy kia. Ngưỡng tự gửi mặc định là 5 MiB; bạn có thể nhập số nguyên không âm hoặc nhập 0 để bỏ ngưỡng tự đặt, rồi bấm Lưu. Giới hạn kỹ thuật vẫn phụ thuộc RAM và máy đối diện, vì vậy hãy cập nhật ứng dụng trên cả hai máy. Bạn không cần giữ cửa sổ Cài đặt mở. Khi muốn ngừng đồng bộ, chọn Quên thiết bị trên cả hai máy.

## What is transferred

| Type | Current implementation |
|---|---|
| Plain text | UTF-8/UTF-16 compatible text exchange, 1 MiB encoded packet maximum |
| Formatted text | Plain-text representation in live sync, not original rich formatting |
| Images | PNG wire representation; compatible bitmaps converted; bounded dimensions (8192 each, 16M pixels) |
| Regular files | Contents transferred, saved in unique local LAN Received directories; up to 32 files per packet and total configured size |
| Size limit | Default 5 MiB; unrestricted nonnegative integer input, 0 disables the user threshold. Actual cap negotiated (about RAM/16, min 20 MiB, max 1,024 MiB 64-bit / 64 MiB x86) |
| Files beyond effective threshold / directories | Not auto-transferred; deferred/on-demand transfer not implemented |
| Existing history | Initial pairing may exchange favorite plain text (up to the initial protocol limit); new items sync thereafter, not full-history mirroring |
| Offline | In-memory queue, max 16 items and max(64 MiB, negotiated local frame capacity) per direction; large packets only queued while connected; not durable across exit |
| Devices | One paired peer; no multi-device or Internet relay |

Receiving content is designed to update local history and clipboard without echo. If newer local copying races a receive, local clipboard takes precedence and incoming content is retained in history when possible. Pause capture also pauses transfers and clears pending network queues; it does not delete the existing local history. Received files consume local disk space, reflected in the storage footer.

## Protocol update

Both computers must run the new authenticated v3 capability handshake. Existing pairing records are retained. Full streaming to disk and transfers on demand remain unimplemented. RAM-based ceilings are not measured throughput guarantees; image dimensions, regular-file count (32), and text packet (1 MiB) still apply.

## Security and privacy

- Pairing: ephemeral P-256 ECDH, transcript-bound derivation and six-digit confirmation, explicit host approval, AES-GCM; code is not the persistent encryption key.
- Reconnection: separate 256-bit trust secret, authenticated discovery, fresh session nonces, mutual encrypted proof, directional keys and sequence checking.
- Trust at rest: private 0600 file on Mac; current-user DPAPI protection on Windows. Mac local clipboard history is not encrypted by the app.
- Manual encrypted-file exchange UI has been removed; automatic link encryption remains.
- Avoid passwords, tokens and sensitive clipboard contents. Pause recording/sharing before copying sensitive data. Only pair computers you control and trust.
- Forget on **both** devices to remove local trust records. Do not expose ports through Internet port forwarding.
- New protocol has not been independently audited; denial of service, hostile LAN, restart persistence and end-to-end two-device behavior still need verification.

## Troubleshooting / Khắc phục sự cố

If scanning fails, check that both systems are on the same trusted private network, local-network permission on macOS, firewall policy on Windows, and access-point client isolation. For the initial pairing only, enter the host's private IPv4 address manually. Persistent reconnect uses authenticated broadcast discovery; some networks block it. Pairing uses UDP 43871 / TCP 43872; live sync uses UDP 43873 / TCP 43874. Allow only on trusted private networks where necessary, not on public networks.

If no data arrives, verify Sync connection, capture is not paused, content type and size are supported, and both apps are running. If a file exceeds the limit, use a normal file transfer workflow; it is not available on-demand yet. If text/PNG cannot be pasted, inspect clipboard history and target application support.

## Evidence and roadmap

Native crypto, framing, encrypted TCP loopback and bounded-queue self-tests are in CI; these are not substitutes for two physical computers. See [parity](PARITY.md) and [testing](TESTING.md). Planned: multiple trusted peers, deferred large-file requests, comprehensive cross-platform transfer tests, localization and performance audit. No latency or Internet-sync promise.
