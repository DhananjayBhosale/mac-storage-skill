# Changelog

## 0.1.0 - 2026-11-17

First release.

- `storage` skill: measure, clean shared caches, inform owners of project data, report.
- `scripts/scan.sh`: read-only survey of free space, known consumers, simulators, emulators, git worktrees and running builds.
- `scripts/clean.sh` (with `scripts/clean-tools.sh`): dry run by default; `--apply` clears a fixed list of rebuildable caches, skipping anything open or recently written.
- `references/cleanup-catalog.md`: who decides each kind of data and how to clean it.
- `local.md` overlay for private, machine-specific facts (ignored by git), with `local.example.md` as a template.
- `tests/test_clean.sh`: safety tests that run the cleaner against a throwaway home folder.
