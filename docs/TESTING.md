# Test and release gate

- Build universal macOS, Win32 x86/x64; verify signature/checksums.
- Test clipboard capture Unicode, images, files and rich formats; search, favorite, pin, edit, duplicates, queue, copy and paste; test permissions and target activation.
- Test floating note create/edit/hide/restore/color and position; shortcut picker and physical key recording, conflicts and persistence.
- Test dark/light/AMOLED and Vietnamese/English, limits, exclusions, backup and restore.
- Verify upgrade preserves existing history on each OS; test Windows legacy on actual supported OS before claiming compatibility.
- Capture genuine current-version windows; manually review images.
- Stable release requires both platform builds and parity checklist complete. Do not publish unverified release.

## macOS Spaces regression

- Open Clipboard Pro on Desktop 2, switch to Desktop 3 with another editor active, invoke its global shortcut. Verify the main window appears on Desktop 3 and no desktop transition occurs.
- Invoke again to hide, switch to Desktop 1 and repeat. Check direct paste returns to the original editor, Settings follows the current Space, and floating notes remain unaffected.
- Repeat with a full-screen app, Dock and accessory activation modes, and multiple monitors where available. CI cannot establish real Mission Control behavior from a single desktop capture.

## LAN threshold regression
- Save 0, 5, 21, 1024 and a very large decimal; restart and verify persistence. Reject negative, decimal and empty input. Confirm old 5 MiB preference migration.
- Test updated peers with unequal RAM and x86/x64; verify smaller authenticated technical cap. Attempt above-cap send, and transfer >20 MiB while connected. Measure RAM and duration, ensure pause/reconnect works. Old v2 peer requires updating. Do not mark Stable without two-device tests.
