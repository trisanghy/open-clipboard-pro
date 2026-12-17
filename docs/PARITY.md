# Cross-platform feature parity / Đồng bộ Mac – Windows

This page tracks which features are available on macOS and Windows, and which ones still need work. Changes should reach both platforms, with temporary exceptions clearly documented. A Stable release requires the necessary features to be implemented and verified.

| Feature | macOS | Windows |
|---|---|---|
| Text/image/file/rich clipboard capture | Implemented | Implemented |
| Search and favorites | Implemented | Implemented |
| Configurable single click copy or direct paste / double click paste | Implemented; test pending | Implemented; test pending |
| Hover pin to top, persist pin | Implemented | Implemented; test pending |
| Edit text clipboard item | Implemented | Implemented; text only, test pending |
| Floating editable notes with colors | Implemented | Implemented: DPAPI persistence, restore, colors, PNG/DIB preview, note manager; test pending |
| Custom shortcut picker and recording, 23 bindings | Implemented | Implemented; test pending |
| Serial queue | Implemented | Implemented: view, reorder, remove, add, next, clear (snapshot semantics); test pending |
| Themes, language, display options | Implemented | Partial |
| Backup/restore, folder sync | Implemented | Partial: same-account DPAPI history export/import; folder sync and cross-platform interoperability pending |
| Privacy exclusions, history limits, startup | Implemented | Partial |
| Native interactive smoke verification | Pending | Pending |

In this table, “Implemented” means the feature exists in the source code. It does not mean that every behavior has been tested. The table should be updated with verification results for each release.

## Verified baseline (22b7fc4)

- macOS [CI 46797795996](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46797795996): Universal compilation, startup, real clipboard capture, pin, edit, duplicate rejection, note persistence, corrupt history protection and DMG verification.
- Windows [CI 46797796003](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46797796003): x86 and x64 compilation, DPAPI serialization, real clipboard capture, pin, edit, note restore, corrupt history protection, EXE/ZIP packaging and checksums.
- Screenshots of macOS, Windows x86/x64 and floating notes inspected; Windows layout still differs from macOS.
- These checks do not establish full keyboard, paste target, theme, backup/sync, legacy OS or visual parity. Later changes need their own CI evidence.

## Verified baseline (b1600b2)

- [macOS CI 46802767781](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46802767781): Universal build, storage self-test, real clipboard fixture, screenshot and DMG verification passed.
- [Windows CI 46802767789](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46802767789): both architectures passed, including queue reorder/remove and DPAPI backup round-trip self-test. The later Windows CI 46802880145 also passed.
- Eight README download tables reference the matching b1600b2 tested builds, not a mix of commits. Remaining parity and real-world checks still block Stable.

## Windows visual overhaul
Custom native main window header, toolbar, tabs and list rows added; visual and interaction verification pending. No Electron or .NET.

| Sound feedback (5 themes, 3 cues, independent controls, preview) | Source implemented; CI/audio verification pending | Source implemented; CI/audio verification pending |

Manual paste feedback is optional shortcut detection, not verification of external application paste completion.

## Cross-platform encrypted exchange (phase 1)
Mac and Windows share the OCP1 encrypted favorite-text packet format; manual export/import only. See `docs/PORTABLE_SYNC.md`. Native CI, two-device LAN/Internet verification and full automatic sync remain pending.

- Row hover favorite button adjacent to pin: implemented on both platforms; interactive verification pending.

Sound expansion: 50 themes / 250 cues on both platforms; system sound settings shortcuts and duplicate-audio guidance. No automatic global copy/paste-only mute; real audio testing pending.

## v0.2.7 candidate
- Core UI: eight languages on both OSes; residual English strings and layout audit pending.
- Latest matching baseline ffcb877 passed macOS/Windows CI (builds 46816556913 / 46816556928). Batch paste changed Windows selection API; previous Windows queue smoke failed, test adapted to extended selection and adds actual combined clipboard test. New result pending.
- One-peer LAN sync, text/image/small regular files; configurable 5 MiB default; free nonnegative input (0 disables the user threshold), RAM/peer-negotiated technical cap. Multi-peer and deferred large-file transfer remain blockers. Mac/Windows feature parity, live two-device tests, mixed-image target paste and actual legacy OS validation incomplete. Do not mark Stable.

## Current source updates
- Multi-selection, Cmd/Ctrl+A and Cmd/Ctrl+D, 1,000-item / 1 GiB batch paste (x86 64 MiB), file groups, five sound events, Vietnamese default; macOS current Space and right-aligned time. Native interaction verification pending.
- Matching successful CI at e9f3047: [macOS](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46822427617) and [Windows](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46822427627). Subsequent Windows e77c7e1 passed; later Mac self-test assertion failure corrected in source, new CI pending.

## macOS 0.2.57 phone manager layout
- macOS QR sharing sheet only: compact active layout and borderless controls. Windows has no equivalent phone manager UI to modify in this change; native screenshot and interaction verification pending. No Stable promotion.
