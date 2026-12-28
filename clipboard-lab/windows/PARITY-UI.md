# Windows 0.3.1 UI & Phone Manager parity

Reference: Windows and macOS application source on `main` (`clipboard-lab/main.swift`, `clipboard-lab/PhoneManager.swift`, `OCPTheme`, `OCPSettingsView`, `OCPPhoneManagerView`).

- **Smooth, zero-flicker Win32 rendering**:
  - Full offscreen double buffering (`DoubleBuf`) for the main window (`WM_PAINT`), owner-drawn list rows (`LIST` & `UI_QUEUE_LIST`), owner-drawn buttons (`buttonFace`), Settings pages (`OCPSettings`), QR / Phone Manager (`OCPPhoneManager`), Preview (`OCPNativePreview`), and Notes Manager (`OCPNotesManager`).
  - Cached window-sized gradient + wallpaper surface (`BgCache`) blitted in O(1) instead of per-control GDI+ rescaling, plus an LRU image thumbnail cache (`ThumbCache`, 64 entries) and atomic `BeginDeferWindowPos` layout.
  - Suppressed background erase flicker (`WM_ERASEBKGND`) on main, settings, phone manager, and owner-drawn listboxes (painting only unused trailing area), with native `DarkMode_Explorer` scrollbars matching the selected theme.
- **Main window & Settings macOS parity**:
  - Compact header, 8-action responsive `OCPAdaptiveToolbar` with disabled states and genuine 3-finder QR icon, navigation tabs with icons + live count badges (`All`, `Favorites`, `Queue`), search pill with clear button + vertical dividers, 3 filter dropdowns with chevrons, multi-select batch action bar (`Paste selected`, `Deselect`), right-click text transforms (`Paste as plain text`, `Copy trimmed`, `Copy UPPERCASE`, `Copy lowercase`), owner-drawn rounded Queue cards, and full macOS-style footer (status dot, Sync cloud status, Drive storage indicator, shortcut pill).
  - Dedicated 8-page Settings window with `OCPThemeGrid` miniature window previews, `OCPFlatToggle` rounded checkboxes, `OCPFlatMenu` up/down chevrons, custom history limit prompt, centered Done/action buttons, and upgraded Preview (with Copy/Paste) and Notes Manager (owner-drawn rounded cards).
- **Full macOS QR / Phone Manager parity (`phone_manager.inc` + `qr_matrix.h`)**:
  - ISO/IEC 18004 QR Model 2 encoder (Versions 1–15, ECC Level M, optimal 8-mask penalty scoring) supporting long HTTPS tunnel URLs.
  - Exact macOS `OCPPhoneManagerView` flow: Auto / Local / Internet mode picker, shared-content picker with search, type filter, thumbnails and circular checkmarks, consent + 15s automatic local fallback, crisp 300×300 QR card, transient Copy link, duration (`minutes` + `Unlimited`), Switch Mode, Stop Sharing, Retry, Connected Devices list, and Hide (keeping session alive in background).
  - Real physical LAN IP detection via `GetAdaptersAddresses`, Cloudflare Quick Tunnel (`cloudflared` 2026.12.0 verified by pinned SHA-256 and bound to a Win32 Job Object with `KILL_ON_JOB_CLOSE`), and multi-threaded HTTP/1.1 keep-alive server serving the exact macOS mobile web UI, all clip types (text, rich text, images, files), 640px cached thumbnails, one-time download tickets, and parallel 8-connection multi-GB chunked uploads with destination selection (`Clipboard`, `Downloads`, `Desktop`, `Documents`, `Videos`, `Music`, `Pictures`) and orphaned-file cleanup.
- **Verification**: Cross-compiled cleanly for both `i686` and `x86_64`, verified via `--self-test` and GitHub Actions native Windows smoke tests (`windows-ui-check.yml` / `clipboard-windows.yml`) with visual screenshot inspection.

