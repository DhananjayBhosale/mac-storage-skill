# Changelog

## 0.2.0 - 2026-12-08

### Added
- `--json` on `scan.sh` and `clean.sh`: one JSON object per run (schema 1), for agents and scripts.
- Linux support: XDG cache folder, `~/Android/Sdk`, `~/.local/share/Trash`, `/proc/swaps`. Apple targets are skipped on Linux.
- `$GRADLE_USER_HOME`, `$ANDROID_HOME`, `$ANDROID_SDK_ROOT`, `$ANDROID_AVD_HOME` and `$ANDROID_USER_HOME` are honoured when they hold absolute paths.
- `references/owners.md`: how to find and inform the owners of project data in T3 Code, Claude Code, Codex, Cursor, or with no agent tool.
- The private overlay can live in `~/.config/storage-skill/local.md`, so it survives plugin updates.
- Scan entries for Ollama models, Conda packages and JetBrains caches (reported only, never cleaned).
- `--version` on both scripts.
- Test suite (`tests/run.sh`): allow-list unit tests, cleaner and scanner tests against a throwaway home folder, read-only proof for the scan, bash 3.2 compatibility. GitHub Actions runs ShellCheck and the tests on macOS and Ubuntu.
- README sections: safety model, sample report, full catalog, FAQ, uninstall. CONTRIBUTING.

### Changed
- The delete allow-list names exact cache folders instead of all of `~/Library/Caches` and `~/.cache`, and accepts only one level below each cache root.
- `clean-tools.sh` is merged into `clean.sh`; shared helpers moved to `scripts/lib.sh`.
- The Gradle build cache is skipped while any Gradle build or daemon runs, or while a process has it open.
- Docker is cleaned only on a local engine (never a remote `DOCKER_HOST` or context) and not while it builds or pulls.
- Tool commands are skipped when their cache is empty.
- `SKILL.md`: only the script deletes; the agent no longer removes uncovered caches by hand. The agent always shows the dry run with sizes and waits for the user's yes before deleting, even for `/storage` or "free up space"; when they only ask what uses space, it stops at the dry run.
- `clean.sh --apply` refuses (exit 2) unless `--yes` is also given, so a delete needs an explicit confirmation step.
- The owner message says it is not a request from the user, that doing nothing is fine, and never to remove uncommitted or unmerged work.
- Catalog: "you" is now "script", "owner", "human" or "nobody"; Gradle wrapper versions and unknown cache entries are human decisions.
- The open-file snapshot (`lsof`) is taken only when a folder is about to be removed, which makes runs that only call tool commands much faster.
- A failing tool command is reported as `FAILED` instead of a quiet note.
- The cleanup lock is per user.
- `scan.sh` runs git with `GIT_OPTIONAL_LOCKS=0`, so `git status` cannot rewrite an index during the scan.
- Yarn is cleaned only when Yarn 1's global cache exists; Yarn 2+ caches belong to their projects.

### Fixed (independent review, round 1)
- The open-file check missed open folders when a parent folder or the home folder was a symlink (`lsof` prints physical paths). Both the path and its resolved form are checked now.
- `simctl-unavailable` deleted simulators, with their apps and data, in every default run. It now runs only with `--only simctl-unavailable`.
- The skill let an agent apply after a mere "my disk is full". It now always asks first (see Changed).
- `dev-caches` silently skipped its folders when the home path had a space.
- A failed `xcrun simctl list devices booted` was read as "nothing booted"; simulator caches are now skipped then.
- The Gradle rule now cleans only a Gradle home inside the home folder, and "2 days" means 2 days (`find -mtime` counted 3); same fix for the 30-day DeviceSupport limit.
- `*-updater` cache folders count as app-update downloads only when they hold electron-updater's `pending` folder.
- `STORAGE_SKILL_PROCS` needs `STORAGE_SKILL_TEST=1` and is announced, so a stray value cannot switch off the busy checks.
- Exit status 1 when an action failed or was refused.
- The lock uses `$XDG_RUNTIME_DIR` when set, and a stale-lock takeover re-checks the pid so two runs cannot both proceed.
- Timeouts also stop the command's direct child processes.
- `npm config get cache` runs from the same neutral folder as the cleanup.
- Tests: the fake home folder name has a space; new tests for a symlinked home and DerivedData, no `lsof`, root refusal, unset `HOME`, `--skip`, unavailable simulators, a failing simctl query, Gradle outside home, and test mode.

### Fixed
- An option without its value (`--only`, `--skip`, `--roots`, ...) looped forever. It now exits with status 2.
- On Linux, the Gradle size estimate measured the current folder when no entry was old enough (`xargs` ran `du` with no arguments).
- Timeout helpers left a `sleep` process running for up to 10 minutes after each tool command.
- A running emulator was detected by substring, so `Pixel_7` also matched `Pixel_7_Pro`.

## 0.1.0 - 2026-11-17

First release.

- `storage` skill: measure, clean shared caches, inform owners of project data, report.
- `scripts/scan.sh`: read-only survey of free space, known consumers, simulators, emulators, git worktrees and running builds.
- `scripts/clean.sh` (with `scripts/clean-tools.sh`): dry run by default; `--apply` clears a fixed list of rebuildable caches, skipping anything open or recently written.
- `references/cleanup-catalog.md`: who decides each kind of data and how to clean it.
- `local.md` overlay for private, machine-specific facts (ignored by git), with `local.example.md` as a template.
- `tests/test_clean.sh`: safety tests that run the cleaner against a throwaway home folder.
