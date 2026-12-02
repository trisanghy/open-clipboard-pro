# Cross-platform feature parity / Đồng bộ Mac – Windows

Rule: implement changes on both platforms, or document a temporary exception. No stable release while any required feature is missing or unverified.

| Feature | macOS | Windows |
|---|---|---|
| Text/image/file/rich clipboard capture | Implemented | Implemented |
| Search and favorites | Implemented | Implemented |
| Single click copy / double click paste | Implemented | Implemented; test pending |
| Hover pin to top, persist pin | Implemented | Implemented; test pending |
| Edit text clipboard item | Implemented | Implemented; text only, test pending |
| Floating editable notes with colors | Implemented | Implemented: DPAPI persistence, restore, colors, PNG/DIB preview, note manager; test pending |
| Custom shortcut picker and recording, 23 bindings | Implemented | Implemented; test pending |
| Serial queue | Implemented | Implemented: view, reorder, remove, add, next, clear (snapshot semantics); test pending |
| Themes, language, display options | Implemented | Partial |
| Backup/restore, folder sync | Implemented | Partial: same-account DPAPI history export/import; folder sync and cross-platform interoperability pending |
| Privacy exclusions, history limits, startup | Implemented | Partial |
| Native interactive smoke verification | Pending | Pending |

Implemented means source present, not all behavior tested. Update this matrix with evidence for each release.
