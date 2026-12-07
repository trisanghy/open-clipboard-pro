# OCP Self Optimize v1 (0.2.9 experimental)
Run on macOS with Xcode command-line tools and Python 3:
```bash
bash tools/self-optimize.sh --benchmark
bash tools/self-optimize.sh --optimize 5
```
The second command uses an installed/authenticated Codex CLI, tests proposed changes in a disposable clone, keeps only a passing candidate with median aggregate improvement >=3%, no individual median regression >15%, no worst-sample regression >25%. No auto-push/install. Logs, screenshot (if AppKit renders), and accepted.patch remain in ~/Library/Logs/OpenClipboardPro/SelfOptimize. Baseline uses 1000 synthetic clips, 70-item batch, existing storage and functional tests, history/settings layout. Seven measured iterations after warmup. UI layout time is not frame rate or real input latency; manually validate scrolling, keyboard shortcuts, multi-selection, Word/Craft paste, Spaces and two-device LAN before stable.
 
## Persistent permission identity
The old temporary launcher intentionally deletes its app and cannot promise consent reuse. Use a fixed installed path and a legitimate signing certificate with its private key in your own Keychain. List identities: `security find-identity -v -p codesigning`. For one-time migration, explicitly select the 40-character fingerprint and run `OCP_REQUIRE_PERSISTENT_SIGNING=1 OCP_SIGN_IDENTITY=YOUR_CERT_SHA1 bash clipboard-lab/build.sh`. Quit the app first. On later updates omit the fingerprint: the existing certificate is reused automatically if available; compatible distribution signatures are preserved. If identity unavailable, the strict mode stops before replacing the old app. macOS may ask for consent once after migration; never edit TCC or disable SIP.
 
For the verified CI Preview (not self-optimize builds), `bash launchers/Mo_Open_Clipboard_Pro.command --persistent` installs at the existing path rather than launching a disposable copy. This is opt-in and replaces the installed app; do not use if you want to keep Stable. Set OCP_SIGN_IDENTITY for first ad-hoc migration. The current CI workflow remains main-only.
 
## Apply after review
Use `git apply /path/to/accepted.patch` on this branch if a patch was accepted, then review/test and commit normally. Benchmark runner does not upload clipboard content or request any permissions.
