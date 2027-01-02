# Open Clipboard Pro Keyboard v0.4.18

Android keyboard and clipboard manager for Open Clipboard Pro (`io.github.trisanghy.ocp`). Based on a pinned MIT upstream base (see `assets/FUNPUT-LICENSE.txt` and `funput-revision.txt`).

## Highlights
- **Modern dark UI (`#11141C` / `#181C26` / `#E2C275` / `#A792FF`)** matching the OCP demo: search, quick filters (`Tất cả`, `Ghim`, `Yêu thích`, `URL`, `Code`, `Ghi chú`), bulk select/copy/delete, named queue sets, `WindowInsets` safe-area padding, and a **4-tab bottom navigation bar** (`Clipboard | Hàng đợi | LAN / Tệp | Cài đặt`).
- **Quick `@g` MCP toggle pill** on the keyboard toolbar: subtle translucent style matching Mic/Clipboard/Emoji buttons; auto-hides whenever suggestions are shown. When enabled in eligible chat fields, Enter switches to Send and auto-appends the configured tag (default `@g`).
- **Screenshots allowed** across all OCP screens (`FLAG_SECURE` removed from `OcpClipboardActivity`, `OcpTransferActivity`, `OcpImportActivity`).
- **Foreground LAN & file sharing**: authenticated UDP discovery (port `43873`), P-256 ECDH + OCP1 AES-GCM v3 TCP session, Keystore-encrypted trust, SAF/Sharesheet file import (up to 5 MiB send / 20 MiB receive, private storage 128 MiB / 200 files), PNG previews, optional foreground text auto-sync.
- **No upstream news or ML Kit speech**: the upstream News tab and `https://funput.app/blog/feed.json` fetcher are disabled/stubbed out; `mlkit.genai.speech` is removed in favor of Android's built-in system speech recognizer.
- **Fast CI & lean APK (`arm64-v8a` only)**: reuses prebuilt `libfunput_jni.so` + lexicon assets (~20.7 MiB APK vs ~28.2 MiB previously), signed with the permanent OCP keystore (`android/ocp-release.jks`, SHA-256 `22:F9:79:BA:AD:4F:00:0C:DA:AF:4E:43:09:8B:FB:55:7C:7A:CC:FE:EE:F3:87:23:30:B7:3A:0A:B4:F8:6A:94`, valid until 2054) so updates install cleanly without error `-7`.

## Build & CI
CI workflow: `.github/workflows/ocp-android.yml`. Runs `bash android/prepare.sh` and builds `:app:assembleDebug` / `:app:assembleRelease` (`arm64-v8a` only) using JDK 21 and Android SDK `37.2`, publishing `android-v${OCP_VERSION}` releases with `OCP-Android-${OCP_VERSION}.apk` and `SHA256SUMS`.

## Limits & Attribution
- No Internet relay, background clipboard/network service, automatic media sync, or multi-peer LAN connections.
- MIT license notice for the upstream keyboard engine is preserved in `assets/FUNPUT-LICENSE.txt`.
