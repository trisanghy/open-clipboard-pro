# OCP Self Optimize v2 (0.2.10 experimental)
Run macOS with Xcode command-line tools and Python 3:
```bash
bash tools/self-optimize.sh --benchmark
bash tools/self-optimize.sh --optimize 5
```
Benchmark: 1k/10k synthetic text clips, 70 mixed text/images, 64 MiB text, index, exact/fuzzy/miss search, paste composition, archive write/reload, edit, native hosted history/settings, scroll position, hide/reopen, event-loop timer gaps during burst persistence and idle CPU. Seven samples by default, fewer for expensive workloads. Native scroll and timer availability are explicitly marked SKIP, never treated as pass. Logs have raw samples, median/worst, CPU time per operation, process peak RSS and process wall/user/sys, CSV and JSON, screenshot if rendering succeeds. The idle test disables capture timers and LAN: it measures hosted process idle, not full background daemon cost. UI timing includes deliberate run-loop settling and is not FPS or physical input-to-display latency. Do not run during other heavy tasks; the app window can appear. No production clipboard writes, no real user history.
 
Codex runs in a disposable clone with timeouts and only source changes allowed. A candidate must pass self-test, all benchmark metrics, coverage, group-weighted aggregate gain >=3%, individual median/worst regression guards and peak RSS guard. The accepted patch is retained, never auto-installed/pushed. Report incomplete coverage explicitly. Real Word/Craft paste, shortcuts, accessibility consent, 2-machine LAN, cold startup with real history, actual FPS and all Settings tabs remain manual. 64 MiB is bounded to avoid memory pressure; no promise of zero system impact or 1 GiB real-world handling. 
 
## Persistent permission identity
Keep app at fixed path, same bundle ID and valid compatible signing identity. List certificates: `security find-identity -v -p codesigning`. First migration: `OCP_REQUIRE_PERSISTENT_SIGNING=1 OCP_SIGN_IDENTITY=YOUR_CERT_SHA1 bash clipboard-lab/build.sh`. Later updates reuse the existing certificate automatically if available; strict mode fails safely rather than downgrading. macOS may ask consent once after migration. Preview launcher supports explicit `--persistent` for verified CI preview; not self-optimize builds. No TCC/SIP edits.
 
Apply accepted patch only after reviewing: `git apply /path/to/accepted.patch` on this branch. Stable remains unchanged.

## One-click watcher v2.1
Run `launchers/OCP_Self_Optimize.command` on macOS. It polls the experimental branch every 15 seconds (plus network latency), cancels the old process group and starts from the new commit. On completed or failed runs it waits for another commit; no automatic push, install or release. Ctrl+C stops the watcher. Chrome project lookup uses exact OCP / Open Clipboard Pro sidebar link labels, then an exact known chat title in the verified project. Chrome may require Automation and Allow JavaScript from Apple Events. If unavailable, open the correct chat and run `launchers/OCP_Bind_Chat.command` once. Private URL stored only locally. No messages read or sent. Requires Codex CLI, Python and Xcode CLT. Native macOS validation pending.

## Launcher self-reload v2.2
The running launcher hashes its own file, checks the launcher in every new commit, validates shell and the embedded Python, stages it in the private local config directory, then replaces its own process using exec in the same Terminal after stopping the previous runner and cleaning the temporary clone. An unchanged launcher simply starts the new runner. Existing v2.1 watcher needs one manual restart to acquire this behavior; the previously distributed ZIP's bootstrap already fetches the current launcher. Local chat binding is retained. No production app or main changes. Do not publish unreviewed executable changes to this branch.

## Compact terminal v2.3
Default interactive terminal uses two live-updated lines (round number and progress). Progress is a discrete phase milestone (0 preparation, 5 optimization, 15 compilation, 45 functional test, 65 benchmark, 90 report, 100 evaluation); it is not an elapsed-time estimate or quality score. Baseline uses round 0. Full runner stdout/stderr and watcher logs are kept in the usual local log directory. Set OCP_VERBOSE=1 for verbose watcher output; detailed runner logs remain files. Failed runs report error and continue watching. The existing v2.2 live launcher reloads v2.3 automatically.

## Compact identity header v2.4
The terminal now displays three lines: project name, application version from `clipboard-lab/Info.plist`, and short SHA from the verified source checkout on the first line; round and stage progress below. Narrow terminals use OCP instead of the full name. No version or commit is guessed before checkout. Full SHA remains in logs. The header describes the checked-out base, not an uncommitted Codex candidate. Self-reload clears all three lines. The v2.3 live launcher receives this update automatically.

## v2.5 troubleshooting
Enumerate all existing Chrome tabs and match the exact OCP conversation title before opening a URL. If Chrome tab enumeration is denied, do not open duplicate tabs. Local binding is retained. The baseline bitmap initializer explicitly supplies isPlanar. The compact terminal shows the failing stage and writes `~/Library/Logs/OpenClipboardPro/SelfOptimize/latest-error.txt` with bounded synthetic runner diagnostics. Experimental native baseline CI runs without Codex or releases. Real local failure still needs its logs to confirm.

## v2.6 preparation and Chrome fix
Repair preview launcher signing policy (two accidentally corrupted shell conditions), validate every preparation script and policy parity in CI. Show the exact preparation step and keep its diagnostic log. Use local clone without hardlinks. Never open ChatGPT home or a project-only tab as a fallback; open only an exact verified conversation URL, otherwise retain existing tabs and log binding instructions. Do not re-run Chrome discovery during hot reload. Full native baseline pending.

## v2.7 OMP-style routing and error clipboard
Use verified project-name discovery from OMP, bind Chrome JS to exact tab ID/URL, reuse a matching conversation including scoped/unscoped aliases, discover exact OCP chat title only on verified project page. No blank ChatGPT home launch. If a runner or launcher execution fails, save a bounded, best-effort-redacted diagnostic report locally and copy it to clipboard (overwrites current clipboard, never sends automatically). User can paste with Cmd+V. Normal performance candidate rejection is not a fatal error. Fixed CI bytes/str assertion. Real macOS/Chrome validation pending.

## v2.8 four-line terminal
Four fixed rows: project/app version/commit, round, milestone percentage or error state, and actual current stage with elapsed stage time. Benchmark emits flushed STEP markers and completed METRIC records; the launcher shows an allowlisted Vietnamese metric label and observed count out of 20. C++/Swift/signing and patch validation have separate stages. The percentage remains a milestone, not a fabricated time estimate. No extra live log lines; failure clipboard behavior unchanged. Native validation pending.
