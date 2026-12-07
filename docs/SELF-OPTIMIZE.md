# OCP unified Self-Optimize v4.0

Run `launchers/OCP_Self_Optimize.command` (macOS). The one file contains the watcher, isolated benchmark mode, verified Chrome handoff, comparison ledger and existing signed installer. No Codex CLI. The old `tools/self-optimize.sh --benchmark` is a compatibility bridge for CI; historical implementation is archived.

- Benchmark runs in an isolated clone pinned to the experimental branch HEAD; report only synthetic metric allowlist and peak RSS.
- ChatGPT receives one direct report per source SHA. Five distinct application trees count as five measured rounds (including initial baseline). Tool-only commits do not count. All 20 metrics and self-test must pass before recording.
- Compare each candidate with the best using the existing 3% aggregate improvement, per-metric and RSS guards. After five trees, only the exact best application tree can be installed; if current HEAD is not best, ChatGPT must restore the best tree in a new fast-forward commit. Independently benchmark the exact checkout again before installing with persistent signing.
- State lives in the existing private local CONFIG directory, in direct-session.json and direct-pending-install.json. Legacy Hybrid pending-install state is ignored. The completed session stays completed; archive the direct-session file manually to start another session.
- Browser delivery uses existing pinned project/tab and duplicate protection; no arbitrary commands from chat. Chrome UI verification and macOS installation require a real local test. Real Word/Craft paste, shortcuts, TCC, multi-machine LAN and manual UI behavior are not certified by synthetic metrics.
- Main and release paths are unchanged. Historic documentation and Hybrid runner/report are archived.
