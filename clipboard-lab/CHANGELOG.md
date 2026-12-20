# v0.3.0 Stable — Phone Manager, HTTP Parallel 8, and Windows parity

- Phone Manager (macOS): private QR sharing over local LAN or HTTPS Quick Tunnel (with DoH-resolved IPv4 TLS probe fallback when system DNS returns `-1003`).
- Fast uploads: HTTP Parallel 8 (4 MiB segments) as primary transport with exact-byte retry checks, `TCP_NODELAY`, materialized ArrayBuffer reads on iOS/WebKit, folder auto-ZIP, and persistent save destinations (Clipboard, Downloads, Desktop, Documents, Movies, Music, Pictures).
- Cleaner UI: removed protocol display, advanced diagnostics, and network speed test from the phone web UI; removed the manual cancel-upload button on Mac and automatically cancel in-flight uploads when switching sharing mode or selecting a new file.
- macOS desktop: bounded preview thumbnails for received files, ephemeral no-cache updater requests with GitHub ref resolution.
- Windows: aligned version 0.3.0 with verified native QR phone manager (local text sharing), themed popups, smooth scrolling, and UI parity updates.

## LAB V26 — HTTP engine candidate (device benchmark pending)

- Restore a fixed 4 MiB HTTP segment pipeline, starting at 8 logical lanes; cautiously probe 12/16/24/32 within memory and receiver limits.
- Remove QR file WebSocket transport, preconnect/tickets and whole-file hashing. Verify every HTTP segment including retransmissions, close and size-check the staging file, then move within its destination volume.
- Use scoped, device-bound restart and idempotent request IDs/finish acknowledgements; Legacy HTTP sends verified segments sequentially.
- Keep destination preferences, progress, ETA, and final receiver snapshot. Actual mobile throughput and macOS artifact verification remain release gates.

# macOS LAB 0.2.97 — multi-WebSocket extreme transfer

- Added real 1/2/4/6/8-lane Binary WebSocket uploads sharing one session, offset writer, bounded hash/disk pipeline and cumulative ACKs.
- Added adaptive worker/pipeline/window diagnostics and canonical submitted/received/written/acknowledged byte snapshots.
- Kept HTTP Parallel 8 and Legacy Compatibility independent fallbacks; fixed stale Browser capability diagnostics.
- Preserved direct-to-disk ordered SHA-256 verification, instant atomic finalization and persistent Clipboard/Downloads/Desktop/Documents destinations.

# macOS LAB 0.2.96 — instant finalization and persistent destinations
- Finalize all three upload transports directly to disk after the ordered in-pipeline SHA-256 check, using atomic rename and no whole-file reread; thumbnails and metadata remain asynchronous.
- Persist the upload destination in browser localStorage and Mac UserDefaults per stable paired-device ID. Restore Clipboard, Downloads, Desktop, or Documents across QR scans, network/transport changes, and restarts without storing the bearer token.
- Folder destinations publish a native file URL to the Mac clipboard for immediate paste while retaining direct-to-disk delivery.
- Keep the maximum-compatible RFC 6455 handshake, authenticated preconnect, Origin/session ownership checks, bounded memory, and duplicate-upload protection.

# macOS LAB 0.2.95 — maximum handshake compatibility
- Accept RFC 6455 header ordering/casing/list whitespace, fragmented HTTP upgrade reads, optional extensions/subprotocols for ticket-authenticated preconnects, and IPv6 ULA QR addresses.
- Add QR-session-bound WebSocket preconnect tickets with adaptive timeout/retry, ping/pong handling, and immediate HTTP Parallel fallback when the socket is not ready.
- Keep token/session ownership, Origin checks, Sec-WebSocket-Key/Accept, per-segment SHA-256, bounded receiver memory, and duplicate-upload protection unchanged.

# macOS LAB 0.2.94 — extreme transfer engine
- Add bounded Binary WebSocket continuous pipeline, cumulative ACK, whole-file SHA-256 verification and resumable reconnect.
- Add adaptive chunk/window tiers, sticky safe transport fallback, receiver diagnostics and 1–16 lane benchmark coverage.
- Publish verified ARM64 and Universal DMGs through the LAB OTA manifests.

# macOS LAB 0.2.91 — bounded continuous transfer engine
- Add a bounded Swift receiver pipeline with independent network parsing, SHA-256 verification and positional disk writing.
- Add cumulative ACK-safe finalization, whole-file SHA-256 verification and receiver diagnostics.
- Keep Binary WebSocket Fast Path capability-gated until device compatibility benchmarks prove it safe.

# macOS/Windows 0.2.83 — fix iOS upload CI expectations
- Update all iPhone/iPad upload assertions to the restored 4 MiB frame size.

# macOS/Windows 0.2.82 — update iOS upload test contract
- Align the CI upload test with the faster 4 MiB iOS frame size.

# macOS/Windows 0.2.81 — restore iOS upload speed
- Increase iOS Safari upload frames from 256 KiB to 4 MiB while retaining retries, timeout protection, and server offset confirmation.
- Keep Android/desktop at 8 MiB and remove the version mismatch from the app metadata.

# macOS/Windows 0.2.78 — Windows updater build fix
- Add the missing WinHTTP header required by the native Windows updater worker.

# macOS/Windows 0.2.77 — iOS large-file upload stability
- Safari iOS now sends 1 MiB resumable frames instead of large 8 MiB requests.
- Upload progress is reported during each frame and the per-frame timeout is extended to 180 seconds.

# macOS/Windows 0.2.76 — Windows Settings build fix
- Restore the Windows Settings update-toggle symbols required by the current settings panel, so x86/x64 builds and installers compile again.

# macOS/Windows 0.2.75 — Safari large-file upload fix
- Send each resumable upload chunk as a Blob instead of an ArrayBuffer. This fixes iOS Safari large `.mov`/`.ipa` uploads that stayed at 0 B while retaining 8 MiB retry/resume behavior.

# macOS/Windows 0.2.74 — Safari upload reliability and automatic LAN delivery
- Fix iOS Safari file selection and uploads stuck at 0 B. Reset the file picker before each selection, use resumable 8 MiB XHR chunks on Safari with a longer timeout, and retain direct streaming for supported desktop browsers.
- Keep the Mac and Windows build version aligned at 0.2.74.

# macOS — unified borderless controls
- Use sidebar-style soft fills for Settings and utility-window buttons, checkboxes, text fields and selection menus. Remove redundant privacy-list app placeholders and decorative outlines from theme cards and credits. Retain the color-wheel selection marker, native menu actions and existing settings bindings.

# Local build cache — v0.2.70
- Retain Swift exact binaries per source/toolchain key and stable incremental source paths across temporary checkouts; persist LAN objects and application icons under ~/Library/Caches/OpenClipboardPro. Serialize local builds; preserve signing and installation safeguards. First build or changed toolchain may need a full compile. CI adds a mock-compiler regression test for exact hits, changed-source invalidation and stable paths.

# macOS 0.2.70 — web drag and drop
- Drag files or folders from Finder into Add to Mac; optionally choose a folder. Regular files transfer unchanged. Folders are packaged client-side as stored ZIP/ZIP64 with UTF-8 paths and bounded CRC reads, then uploaded through existing authenticated chunk transfer. Empty directories are retained with drag/drop where the browser exposes them. No automatic extraction or execution; browser APIs do not preserve executable permissions or symlink metadata.

# macOS 0.2.69 — equal-size independent color rows
- Keep separate accent and application palette rows with identical compact swatches and custom-color buttons. Preview custom colors in an inline wheel; apply only on Save, discard on Cancel. Persist custom application palette and propagate it to native and phone UI; preserve independent accent choice. Custom canvas uses a dark tint for readability. Native visual verification pending.

# macOS 0.2.68 — compact appearance matching approved reference
- Fix standalone Command Line Tools builds by using the existing macro-free state wrapper in the phone manager and name editor; preserve bindings and initial values. Add a regression check for remaining SwiftUI State macros.
- Use one horizontal row of four display previews, reference-style window illustrations, a reset button and compact circular accent choices. Keep existing secondary theme palettes as small clickable dots with tooltips, not preview cards. Preserve existing wallpaper and sizing controls below. Retry transient DMG creation failures before aborting CI. Visual and native verification pending.

# macOS 0.2.67 — fullscreen dismissal and agreed appearance layout
- Handle external mouse clicks on all managed panels without relying on active-Space flags; use global/local mouse monitoring and a non-intercepting button-state fallback. Keep native dialogs and internal clicks protected. Match appearance reference with Light, Dark, System and AMOLED previews, accent circles, reset, and secondary palettes below. Preserve the 15-minute auto-update policy. Native interaction and visual verification pending.

# macOS 0.2.66 — redesigned appearance and immediate manual update check
- Group all themes into borderless appearance cards with larger window previews and dedicated accent, wallpaper and sizing sections. Outside clicks hide all managed windows, including notes, while preserving modal protection and clipboard capture. Restore 15-minute idle auto-update interval; manual refresh uses uncached verified pointers concurrently and does not block on historical builds. Native verification pending.

# macOS 0.2.65 — prompt verified updates
- Poll verified updates every 30 seconds in Updates and every minute when idle. Prefer immutable verified pointers, refresh mutable pointer cache keys, and select native ARM64 on Apple Silicon including Rosetta. Intel requires a compatible DMG. Preserve signing and installation gates. Native verification pending.

# macOS 0.2.64 — copy phone sharing link
- Add Copy link below the QR for the active LAN or Internet session, with copy feedback and transient pasteboard marking. Do not capture the session credential in clipboard history. Reset feedback on address changes; keep consent and expiration unchanged. Reduce QR display to 320 points to accommodate the new control. Native interaction verification pending.

# macOS 0.2.63 — theme consistency, updater catalog and fullscreen dismissal
- Show theme previews expanded by default with miniature palette previews and clear selection. Apply the selected canvas, scheme and tint to independent utility panels and notes as well as history and settings.
- Deduplicate verified macOS builds across ARM64/Universal, prefer newest compatible build and disable reinstall of the currently installed identity.
- Dismiss clipboard history on external clicks even in a nonactivating fullscreen Space; retain separately opened notes and auxiliary windows. Add regression tests for dismissal and Windows queue initialization. Preview only; interactive macOS verification pending.

# macOS 0.2.62 — small borderless overlay scrollbars
- Restore visible native scroll thumbs throughout OCP instead of hiding indicators; use small AppKit overlay scrollers without legacy rails or scroll-view borders. Preserve enabled axes, native dragging, wheel and trackpad behavior, and normal transient indicator visibility. Keep lazy history rows, current window behavior and approved QR layout unchanged. Preview only; native appearance/drag testing pending. Windows unchanged.

# macOS 0.2.61 — nonactivating panels and borderless history viewport
- Create history, every functional panel and floating notes with nonactivating NSPanel style from initialization; keep consistent all-Spaces/full-screen-auxiliary membership, order and key without switching the active app, accept first mouse and retry ordering once after the event. Restore levels on key loss and preserve independent windows. Replace the native history List with lazy scroll rows to eliminate its legacy rail; strip recreated native scrollers at hosting-window layout and key changes. QR layout unchanged. Preview only; native interactive fullscreen and scroll visual verification pending. Windows unchanged.

# macOS 0.2.60 — centered large QR and current-Space utility panels
- Center the 360 pt QR with its white quiet zone; place connection status below it. Keep existing button styles and the duration/action rows unchanged. Remove native scroll-view and clip-view background chrome in addition to the existing scrollbar/border suppression. Order QR/settings utility panels in the current Space before activation, keep them above history while OCP is active, restore the normal level on resign and recover off-screen saved positions on the history display. Preview only; macOS Full Screen and scroll visuals require device verification. Windows unchanged.

# macOS 0.2.59 — independent windows and full-screen row context menu
- Settings, QR, preview, editor, notes, rename, bulk-delete selection and queue name dialogs use independent movable native panels with restored positions. Closing history does not close them; QR sharing remains active when its panel is hidden. Retain modal destructive confirmations. Remove competing SwiftUI row context menu and preserve Space/level during native context-menu tracking; support Control-click. Native full-screen and dragging verification pending. Preview only; Windows unchanged (macOS-specific sheet/Space behavior).

# macOS 0.2.58 — connect directly using the private QR
- Initial explicit sharing consent authorizes the current session; remove the duplicate phone approval button and wait state. The fresh 256-bit bearer, active/expiry checks, mode consent, selected scope, one-time download tickets and stop revocation remain. Keep QR private: a device possessing it can access this session without a second prompt. Borderless controls from 0.2.57 retained. Preview only; real two-device verification pending.

# macOS 0.2.57 — compact borderless phone manager
- Compact active QR sheet with side-by-side QR and connection/approval/countdown status; grouped duration controls and separate retry row. Remove decorative button/input/connection outlines and active separators; retain native sheet presentation, readable QR quiet zone and all sharing permissions. macOS-only phone manager; native visual verification pending. Preview only.

# macOS — in-app version selection and DMG updater
- Add Settings → Updates with official releases and up to five recent immutable Preview builds; explicit version selection including downgrade/reinstall. Download or choose a local DMG matching the selected checksum, verify SHA-256, disk image, bundle ID, signature, version and preview revision/build. Stage in the existing writable application folder before exiting; local installer waits for quit, swaps bundles, relaunches and attempts rollback on failure. Preserve user data, avoid administrator privileges, warn on older-version compatibility and macOS permission reapproval. External Finder DMGs are not silently installed; select a verified DMG in the updater. Add metadata regression tests; real installation and rollback tests pending. Stable unchanged.

# macOS — reusable sequential paste queues
- Add persistent ordered queue and named reusable queue sets, drag reordering, individual removal without deleting history, and clipping labels. Protect referenced history items from automatic pruning; explicit deletion removes references. Queue mode is opt-in per session and turns off when empty. Cmd+V forwards the original key event after staging the next item; direct-paste synthetic events are excluded. Direct queue paste consumes only after sending the command (target acceptance cannot be confirmed). Requires Accessibility and possibly Input Monitoring; native interaction tests pending. Add storage/reorder/restore regression tests. Stable unchanged.

# macOS — quiet login startup
- Detect login launch via the launch Apple event, with a fallback for eventless SMAppService launches. Do not open the main window or restore floating notes at login; keep clipboard capture, menu icon, hotkeys, sync and storage monitoring running. Manual opening and temporary preview launch still reveal the window. Add startup-policy regression assertions. Real macOS login/reboot verification pending.

# LAN threshold, documentation and regression fix
- Remove the 1–20 MiB user-input restriction. Store free decimal text on both platforms; migrate old saved value, default 5 MiB, 0 removes the user threshold. Authenticated v3 live handshake negotiates RAM/architecture-derived packet capacity (up to 1 GiB x64 / 64 MiB x86), with bounded queues and longer progress-aware transfer timeout. Requires both apps updated; no unlimited disk streaming or deferred transfer. Keep text and image safety limits. Correct macOS batch-error assertion case and Windows image selection for sync. Update all eight language READMEs, LAN docs, parity, test checklist and verified screenshot provenance. Current CI/two-device tests pending.

# Deselect all shortcut
- Cmd+D (macOS) / Ctrl+D (Windows) clears all history selections and the range anchor. Prevent implicit selection of the first item after explicit deselection; empty copy/paste is a no-op. Windows keeps deselection through automatic refresh. macOS does not intercept Cmd+D in the search field. Native interaction test pending.

# Batch paste: 1 GiB input limit
- Increase normalized batch input to 1,024 MiB on macOS and 64-bit Windows; retain 64 MiB for 32-bit Windows to avoid address-space exhaustion. Keep the 1,000-item limit. Avoid constructing unused HTML/RTF(D) for text-only batches, and bound individual rich output formats to about 2 GiB. History capture and LAN transfer limits are unchanged; Windows history capacity may constrain actual selections. Add limit assertions, not a full 1 GiB allocation test. Real large mixed-image paste and memory usage still require validation.

# macOS — open clipboard in the current desktop
- Set main and Settings windows to AppKit moveToActiveSpace with fullScreenAuxiliary; order the requested window before activating the app. The hotkey only hides a focused window on the active Space, and otherwise reveals it. Retain previous foreground app for direct paste. Floating notes retain their existing all-Spaces behavior. Add configuration regression assertion; manual multi-Space and full-screen interaction tests remain required.

# Batch paste: larger groups and native file references
- Raise batch limits to 1,000 items and 128 MiB normalized input (64 MiB on 32-bit Windows). File-only groups use native file references; mixed file/text/image batches explicitly confirm path insertion rather than file contents. Report unreadable item index or size limit. Preserve HTML when RTFD serialization fails. Add regression tests for 53 items exceeding the old 16 MiB limit; native testing pending.

# Expanded sound library — 50 themes, 250 cues
- Add 30 original offline synthesized sound themes covering sci-fi, arcade, mechanical, ASMR, nature, instruments and playful effects. Each new theme has independent wave shaping and event-specific articulation for all five cues. Preserve old theme indices and saved choices. Vietnamese labels and English names on both platforms. Extend native self-tests to all 250 unique waveforms; listening and platform CI still required.

# Cut sound and right-aligned row time
- Add independent enabled-by-default Cut cue (Cmd+X / Ctrl+X), local and global shortcut observation, Listen and saved setting. Suppress the subsequent clipboard capture's copy sound for 600 ms after a cut cue to avoid double feedback. macOS history timestamps now sit in a trailing column above favorite/pin actions. Native interaction and audio testing pending.

# Multi-selection interaction fix
- macOS uses explicit row selection with the modifiers captured from the original mouse event, stable range anchor, visible selection highlighting, Cmd+A and batch paste. Modified clicks never copy or paste; existing multi-selection is retained when clicking a selected row. Windows remembers Ctrl/Shift from mouse-down through mouse-up to avoid accidental copy/paste if a modifier is released early. Native interaction verification is still required.

# Select All sound — macOS and Windows
- Add a distinct fourth cue to all 20 sound themes (80 effects), with its own enabled-by-default preference and Listen button. Observe exact Cmd+A on macOS and Ctrl+A on Windows, inside or outside the app; never swallow shortcuts, retain keys or capture selected text. Ignore held-key repeats and injected Windows events. macOS global shortcuts require Accessibility and possibly Input Monitoring. Existing master mute is unchanged. Native self-tests cover synthesis of all 80 cues; audible interaction tests remain required.

# Default language migration
- Reset previously saved English to Vietnamese once on macOS and Windows; other languages remain unchanged. Later explicit language choices are retained. Clipboard data and sync settings are untouched.

# Vietnamese default and paste sound hotfix
- Keep Vietnamese as the fresh-install language on both platforms and preserve a valid saved choice; macOS also falls back to Vietnamese for unsupported language codes.
- Enable manual paste sounds by default, with a one-time migration of the old paste-only setting (the master sound switch is unchanged). Later manual mute choices remain saved.
- Separate copy/paste/direct-paste cue debounce so a rapid copy does not suppress paste; macOS retains playback independently for each cue. Windows retains its single audio channel.
- macOS rechecks the shortcut observer on app activation and provides Accessibility/Input Monitoring guidance in sound settings. Windows retries failed observer installation. The cue indicates a shortcut, not confirmed paste completion; no key contents are stored. Native CI and audible device verification required.

# v0.2.7 release candidate — multilingual core UI
- Eight language choices on both platforms: Vietnamese, English, Simplified Chinese, Japanese, Korean, Russian, Spanish and French. Translate 134 common labels and controls; untranslated long/dynamic messages fall back to English. Windows persists language selection separately and migrates old preferences. No claim of full localization.
- Includes multi-selection, batch text/image paste, smart search, 60 sound cues, wallpaper, storage footer and one-peer live LAN sync with configurable auto-send size. Deferred large files and multi-peer remain incomplete.
- Release candidate only; Stable gate remains unchanged.

# Multi-selection and one-action mixed paste
- macOS native Cmd/Shift list selection; Windows extended Ctrl/Shift selection and Ctrl+A; selection with modifiers does not copy/paste. Toolbar, context and Enter can combine selected text and images into a single clipboard payload and send one paste event. Text is joined in visible order; image-containing batches use native RTFD/HTML on Mac and RTF/CF_HTML on Windows, with plain text fallback. Target editors must support embedded images. Text styling is not preserved in combined batches; original clipboard items remain unchanged. Up to 100 items and 16 MiB source payload; files are not supported in batch mode. Native CI and target editor interaction tests pending.

# Bulk deletion and editable auto-sync limit
- Add a dedicated multi-item delete selector to both row and overflow menus; choose all, deselect and confirm count, without copying or pasting while selecting. Mac also preserves explicit Cmd/Shift selections for context deletion and snapshots IDs before confirmation. Windows uses a filtered content snapshot and Ctrl/Shift range selection, removes matching queued copies. Explicit deletion affects local history, including selected pins/favorites, not original files.
- Replace preset automatic media threshold with numeric input and Save, default 5 MB, any integer from 1 to 20 MB within the current wire limit. Persist on both OSes; invalid input does not change the saved threshold. Deferred large file transfer and multiple peers still pending.

# Configurable automatic media size (preview)
- Both platforms expose a persisted 1/2/5/10/20 MB automatic image/file send threshold, default 5 MB (MiB internally). Small regular files and PNG images use encrypted LAN frames; files are copied to unique local receive folders with path/name checks. Text retains its 1 MB encoded limit. Bound network queues by count and total bytes. Larger files are not sent automatically; deferred paste and multiple peers remain unimplemented. Native builds and cross-platform clipboard/file tests pending.

# Storage indicator and simplified sync settings
- Both platforms display LAN status and app data file size in the main footer, with a background scan every 3 seconds (no RAM measurement; skips symlinks/reparse points).
- Remove manual encrypted file exchange UI; keep transport cryptography and backup/folder sync.
- Multi-peer, media transfer and on-demand large file delivery are separate pending changes.

# Live LAN reliability follow-up
- Retry host listener after bind failures, disable Nagle for low-latency small frames, include plain-text representation of rich clipboard items, keep received item in history if a new local copy races incoming data. Pause clears queued items; key handoff is wiped when consumed.
- Added native encrypted TCP loopback, sequence, duplicate and pause self-test on both platforms. This does not prove full two-device discovery, restart persistence or real-world latency. CI pending.

# Persistent LAN live sync (experimental)
- One trusted peer, save a separate 256-bit secret after confirmed pairing. Mac stores in private user app directory with 0600 file permissions; Windows DPAPI. Automatically reconnect via authenticated IPv4 LAN discovery, fresh session nonces and mutual encrypted proof. New text only (1 MB encoded per item), bounded RAM queue of 16 items while disconnected, no old history broadcast beyond initial favorites exchange. Received text updates history and system clipboard without echo. Capture pause also pauses transfer; forget removes local credential. Both endpoints must forget/re-pair to revoke the pair completely. No cloud or internet sync, no images/files yet. LAN live transport and security not independently tested; CI pending.

# macOS settings responsiveness
- Render only the active settings pane; leaving LAN closes the pairing session as before. Prevent unchanged LAN timer state from triggering redraws. Avoid unnecessary shortcut re-registration when no key capture is active.
- All five appearance/audio sliders use local drag values, save on release, and debounce keyboard adjustments. Keep native controls and visible live value labels.
- Cache filtered history by history revision, filter options, queue and minute for time filters; appearance-only changes do not repeat fuzzy search or image metadata parsing.
- System sound preference writes no longer block the main thread waiting for the process. Buttons disabled until completion. No change to the Windows native UI. CI and physical interaction measurements pending.

# Smooth macOS color wheel
- Local draft color updates during native wheel tracking; commit to global appearance only after 150 ms idle, or when leaving the picker. Avoid redundant preference writes and repeated custom mode updates.
- Compute filtered history once per main body render; avoid decoding text/image metadata when the search query is empty. Retain original filtering, pin priority and selection behavior.
- Native Windows color chooser already applies only on confirmation; no Windows interaction change needed. Actual Mac drag performance still needs verification.

# Menu bar and tray icon visibility
- macOS: persistent General setting, right-click status menu Hide, and main-window overflow toggle. Keep Dock access when hidden to avoid locking out users with disabled or conflicting shortcuts. Hiding does not stop capture.
- Windows: persistent tray visibility, right-click toggle and tray settings from the main gear menu; launching the EXE again reopens the existing instance. Restore visible tray icon after Explorer restarts.
- New CI and real interaction checks pending.

# Search, appearance and sound controls
- Accent-insensitive search including Vietnamese đ, word matching and bounded typo/transposition matching on Mac and Windows. Exact matches preferred while preserving pins and queue order.
- Mac custom color picker, local wallpaper import with downsampling, opacity and removal; Windows native color dialog and local wallpaper on main header and list rows. Windows wallpaper opacity currently fixed, empty list background remains solid.
- Mac explicit system interface sounds off/on controls and settings shortcut; Windows Sound settings accessible in menu. No claim of copy/paste-specific global mute. New builds and real interaction testing pending.

# LAN pairing follow-up
- Add live session countdown and native ECDH / directional key / AES-GCM / tamper self-tests on both OSes. These tests do not replace real network and adversarial testing.
- Fix Mac tab and toolbar hit regions: entire button surface is clickable, minimum height 44.

# LAN pairing preview
- Explicit scan/connect over local IPv4, ephemeral P-256 ECDH with committed public keys/nonces, six-digit session authentication code, host approval, AES-GCM directional exchange. Two-minute host window, maximum three admitted connections, client max three code submissions. No PIN-derived encryption key, no cloud server, no background listener or persistent trust. Favorite plain text only; no automatic history transfer. Windows raw ECDH support requires modern Windows (file exchange remains available on older Windows). Security and cross-platform live tests pending.

# Expanded sound library
- 20 original offline themes, 60 cues; same synthesis parameters on Mac and Windows. Preserve existing theme IDs/preferences; stop playback when master toggle is disabled.
- Add system sound settings shortcuts and clear guidance for duplicate audio. No universal per-copy/paste system mute API has been verified; do not silently modify OS-wide alert or sound settings. External clipboard manager sounds require disabling in that app.
- Extend sound self-tests to all 60 cues; real playback and system sound behavior require manual verification.

# Favorite action beside row pin (Mac + Windows)
- Hover reveals a star immediately left of the pin. Filled yellow star remains visible for favorites; pin retains its existing accent. Both actions are independent of normal copy/paste.
- Windows uses distinct row hit zones and rolls back favorite state on save failure. Native CI and interactive hover/click verification pending.

# Encrypted cross-platform exchange — phase 1
- Both native apps can generate a private 256-bit key, export favorite plain text and import/merge an authenticated encrypted packet. Choose a shared LAN/SMB folder or existing cloud folder in the file dialog. No account, server, automatic clipboard overwrite or background upload is added.
- Common AES-256-GCM format and known-answer, round-trip and tamper self-tests. Keep the key outside the shared folder. Existing plaintext Mac-only folder sync remains separate and must not be confused with encrypted exchange.
- Manual exchange only, no device discovery, direct LAN transport, P2P, automatic replication, deletion propagation, images/files/notes or remote-offline queue yet. CI and actual two-device interoperability pending; no Stable release.

# Original sound themes — macOS and Windows
- Five matching synthesized offline sound themes (Minimal, Mechanical, Digital, Water, Bell), three event cues, volume, master toggle, independent toggles, preview and saved preferences.
- Copy cue on accepted external clipboard capture or successful in-app copy; direct paste cue on sending input to the intended destination (no duplicate copy cue). Optional manual paste shortcut observation is off by default, does not store keystrokes or text, and is not proof of paste completion. On macOS permissions may be required; Windows ignores injected keyboard events. No third-party audio or downloads.
- Add 15-wave self-tests on both platforms. Actual playback and interactive verification pending CI.

# Configurable single-click direct paste (macOS + Windows)
- Opt-in one-click direct paste, persisted per platform; default remains single click copy / double click paste. macOS General settings and Windows tray / toolbar menu expose the toggle.
- macOS modifier clicks do not trigger a copy or paste; Windows suppresses the duplicate double-click paste notification in one-click mode. Existing pin and context menu actions remain separate.
- Test on both platforms with a real text editor, both modes, double click, restart persistence, and missing paste permission/target. Native build and interactive evidence pending; no Stable release.

# Resizable settings windows
- macOS: replace fixed modal sheet with independent native resizable settings window, restore its size and position, keep close separate from app quit, allow flexible tab sizing and scroll privacy/data. Restore main window geometry instead of always centering.
- Windows: make shortcut settings window resizable and stretch the key/action selectors and status area. Existing queue and floating notes are already resizable. CI pending.

# Windows icon rendering audit
- Replace pixel-aligned GDI icons with anti-aliased GDI+ vector paths, shared 24px grid, round caps and consistent strokes. Pin, toolbar, search, settings, note palette and delete use the same renderer. CI screenshot review pending.
- Public README installation commands now target official stable releases only, without public preview-launch instructions.

# Windows UI polish
- Match empty list background and status bar with Mac palette, improve search placeholder rendering, vector search/palette/delete icons and Vietnamese source label. Prior visual main-window build passed both Windows architectures; final note/visual refinements await CI.

# Windows floating note visual refresh
- Flat native note header, borderless text editor, Segoe UI, paper-colored controls, custom close and topmost toggle. Same persisted notes and native action IDs.
- CI and screenshot review pending.

# Windows visual overhaul — native
- Replace legacy chrome and white controls with custom dark header, flat vector toolbar, history/favorite/queue navigation, integrated search, richer rows, purple pins and collapsible preview. Preserve native Win32 x86/x64 and existing action IDs for integration tests.
- New screenshots and CI verification required; no claim of pixel-perfect parity.

# macOS CI isolation
- Use a fresh test-only history directory for the real clipboard capture smoke test. Poll for a unique fixture, retry clipboard writes within a bounded interval, and fail if capture is not observed. Previous flaky missing-history failure was not treated as a pass.

# Expanded Windows release checks
- Verify actual queue window count, reordering and removal in x86/x64 native UI smoke tests; capture queue screenshots.
- Self-test writes and reloads an isolated encrypted backup file, including pin and favorite metadata. UI file-dialog and cross-account restore remain untested.

# Windows parity: queue manager and encrypted history backup
- View/reorder/remove queued items; add/next/clear available in context/tray menu. Cap queue at 200 snapshots.
- Export/import same-account DPAPI encrypted history backup, merge duplicates and preserve pins/favorites. Reject unreadable archives and over-limit imports; notes and cross-platform sync remain separate.
- Both previous builds at 22b7fc4 passed CI. New changes await verification.

# Clipboard contention audit
- Windows x64 reached edited-copy assertion after pin succeeded; x86 passed. Add bounded retry for clipboard ownership, preallocate formats before clearing, report failures, and synchronize copy commands in CI to avoid competing reads.
- Re-run both architectures; no release until evidence passes.

# Reliability audit
- Separate Windows CI history and notes per architecture; test corrupt-file preservation on both systems.
- Prevent writing an empty history over unreadable data; retain original archive. Avoid direct paste into this app or after clipboard changes; keep queued item if copying fails.
- macOS storage self-test covers pins, edit, duplicate rejection, note persistence and unreadable archive protection. Windows note copy ignores global plain-text mode.
- Verification pending CI; no Stable release.

# Documentation and CI audit
- Rename Windows shortcut dialog control IDs to avoid SDK symbol collisions (SC_ACTION, SC_CLOSE).
- Add separate localized READMEs; make platform parity, preview provenance and release limitations explicit.
- Publish Windows EXE/portable ZIP/checksums to a dedicated preview branch only after smoke tests. No stable release.

# Windows parity follow-up: floating notes
- Native independent note windows, editable text/title, PNG/DIB display, six colors, topmost, hide/reopen and delete, position/visibility persistence, DPAPI-protected notes.dat; extended serialization self-test. Actual visual/interactive verification pending.

# Windows parity follow-up
- Add 23 individually configurable global shortcuts, manual modifier/key picker, direct keyboard recording, disable and reset, registry persistence, conflict handling. Queue add/next/clear actions and hotkeys. Tests pending.

# 0.2.6 Windows parity pass
- Add native hover pin-to-top, backward-compatible history schema, protect pins from pruning and clear, single click copy and double click paste, text edit dialog and separate floating editable text window.
- Extend DPAPI self-test to check pin metadata. Remaining parity and real UI verification required. No release yet.

# 0.2.6 macOS Preview
- Separate pin-to-top from floating notes. Hover over any clipboard row to show its pin button; pinned items retain purple pin indicator and are ordered most recently pinned first in history/favorites, independent of sort. Queue retains serial order. Pins persist in history and are protected from automatic pruning and bulk clear. Optional pinnedAt preserves backward decoding.
- Context menu Edit content opens a text editor for text/RTF/HTML/URL items, saves changed contents as plain text, preserves ID, favorite, pin and creation date, rejects duplicate payloads. No image/file editing.
- Toolbar and context menu Open floating window retain prior editable desktop note feature and manager; notes remain independent copies.
- CI and interactive verification pending; macOS only.

# 0.2.5 macOS Preview
- Pin a clipboard item as an editable independent desktop note (toolbar or context menu); create blank notes from note manager or tray menu.
- Floating native panels, resize, move, six paper colors, toggle always-on-top, copy note text or image, hide/reopen, confirmed delete. File paths are stored as text; images up to 10 MiB per note, larger images fall back to summary.
- Notes stored separately in local notes.json, atomic writes, owner-only file permissions, restore visible notes on app start. No automatic cloud sync; notes are not included in history backup and not encrypted. Existing history and hotkeys retained.
- Pending CI and interactive verification. macOS only.

# 0.2.4 macOS Preview
- All 23 global shortcuts support both direct keyboard recording and manual key selection with independent Cmd/Ctrl/Option/Shift toggles, preview and Save/Cancel.
- Manual key list includes A–Z, 0–9, F1–F20, navigation, punctuation and keypad. Both paths use same validation and conflict handling. Ordinary typing keys require Cmd/Ctrl/Option; OS-reserved shortcuts may remain unavailable. Bare F keys allowed.
- Existing history, themes, click behaviors and launcher retained. CI and interactive verification pending.

# 0.2.3 macOS Preview
- Individually record or disable all 23 global shortcuts, including each recent/favorite slot; scrollable shortcut settings, persisted assignments, reset defaults and conflict checks.
- Allow bare F1–F20 and modified Escape; ordinary typing keys require Command, Control or Option to avoid intercepting normal input. Escape alone cancels recording. OS-reserved shortcuts may not be available.
- Existing clipboard data, themes and launcher retained. CI and interactive verification pending.

# 0.2.2 macOS Preview
- Remove sidebar and restore horizontal history, favorites and queue tabs; compact default window width; retain theme and version display.
- Relative timestamps in whole minutes/hours/days, no seconds or second-by-second animation.
- Single click copies to clipboard; double-click pastes directly (Accessibility permission required). Preserve context menus and multi-selection keyboard modifiers.
- Record custom global shortcuts for show/hide, plain-text toggle and queue-next; check conflicts, keep old shortcut if registration fails; restore defaults. Existing 20 numeric hotkeys remain optional.
- Pending CI compilation, launch and interactive verification. Windows unchanged in this round.

# 0.2.1 Preview
- Display version, CI build number and source commit in macOS window title, header and settings; Windows title includes version and build.
- Publish a tested Universal DMG and SHA256 to a dedicated artifact-only branch, experiment/open-clipboard-builds, before publishing a GitHub Release. No changes to main.
- Windows: disambiguate searchBox from std::search (previous CI compilation error).
- CI and actual UI verification pending.

# Open Clipboard Pro 0.2.0 Preview
- macOS: Vietnamese and English UI selector, persistent collapsible navigation, Open IPTV Pro navy/purple design tokens, System/Light/Dark/AMOLED plus six color palettes, configurable accent, sorting, source/date filtering, trim/uppercase/lowercase copy.
- Windows: Vietnamese/English and Light/Dark/AMOLED via notification-area context menu, persisted preferences. Native button chrome remains system-controlled on legacy Windows.
- Mac launch smoke now runs in temporary mode. Windows CI uses smaller targeted MinGW packages.
- Reference: Open IPTV Pro web/online commit f28a2ebdb0286893c063bf0c8515d18d8805b726, styles.css, theme-boot.js, web-three-theme-consistency-20261122.css.
- Pending: actual compilation, screenshot verification, complete localization including dynamic messages, legacy Windows runtime verification, full Pro parity. No Stable release.
