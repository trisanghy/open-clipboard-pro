# Test and release gate

- Build universal macOS, Win32 x86/x64; verify signature/checksums.
- Test clipboard capture Unicode, images, files and rich formats; search, favorite, pin, edit, duplicates, queue, copy and paste; test permissions and target activation.
- Test floating note create/edit/hide/restore/color and position; shortcut picker and physical key recording, conflicts and persistence.
- Test dark/light/AMOLED and Vietnamese/English, limits, exclusions, backup and restore.
- Verify upgrade preserves existing history on each OS; test Windows legacy on actual supported OS before claiming compatibility.
- Capture genuine current-version windows; manually review images.
- Stable release requires both platform builds and parity checklist complete. Do not publish unverified release.
