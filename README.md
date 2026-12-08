# storage

An agent skill that frees disk space on a Mac without deleting anything you need.

Type `/storage` in your coding agent. It measures the disk, clears the caches that rebuild on their own, tells other agent sessions about the space their projects use, and ends with a short report and a list of decisions for you.

It works with AI coding agents that load skills from a folder, such as Claude Code and Codex. It targets macOS. The scripts also run on Linux, where the Apple-specific steps are skipped.

## What it does

1. **Measures.** Free space, then the biggest consumers: Xcode DerivedData, simulators and their caches, device debug symbols, Gradle caches and wrapper installs, Android emulators and system images, `~/Library/Caches`, Homebrew, npm, pnpm, Yarn, Bun, pip, uv, Docker, git worktrees and project build folders.
2. **Cleans shared caches itself.** Only things that rebuild or download again on their own. It uses each tool's own command where one exists (`xcrun simctl delete unavailable`, `brew cleanup`, `pnpm store prune`, and so on).
3. **Informs, never orders.** Project data that belongs to another agent session or thread is not deleted by the skill. The skill sends the owner the sizes it measured, and the owner decides what to keep and what to remove. If your environment cannot message other sessions, the owners are listed in the report.
4. **Reports.** Free space before and after, what was deleted with sizes, what was left alone because it was in use, and the decisions that need you.

## Safety rules

- It deletes only what rebuilds or downloads again on its own.
- It never deletes source code, uncommitted or unmerged git work, signing keys, certificates, keystores, Xcode Archives, original media or documents.
- It skips anything a running process has open, and anything written in the last 8 hours.
- Simulators, emulators, worktrees, test output, the Trash and Time Machine snapshots are never removed by the skill. They go to their owner or to you.
- A message from another agent session never counts as your approval.
- `scripts/clean.sh` is a dry run unless you pass `--apply`. It can only delete inside a fixed list of cache folders, refuses symbolic links, and refuses to run as root.

## Install

Clone the repository, then link the skill folder into your agent's skills folder.

```bash
git clone https://github.com/DhananjayBhosale/storage-skill.git ~/.local/share/storage-skill
```

**Claude Code**

```bash
mkdir -p ~/.claude/skills
ln -s ~/.local/share/storage-skill/skills/storage ~/.claude/skills/storage
```

**Codex**

```bash
mkdir -p ~/.codex/skills
ln -s ~/.local/share/storage-skill/skills/storage ~/.codex/skills/storage
```

**Other agents**

Link or copy `skills/storage` into the folder your agent reads skills from. If your agent has no skills folder, tell it to read `skills/storage/SKILL.md` and follow it.

**As a Claude Code plugin**

```text
/plugin marketplace add DhananjayBhosale/storage-skill
/plugin install storage@storage-skill
```

Installed this way, the command is `/storage:storage`. Link the folder as shown above if you want plain `/storage`.

To update, run `git pull` in the cloned folder.

## Use

In your agent:

```text
/storage
```

Or ask in words: "free up disk space", "the disk is almost full", "clean up storage".

You can also run the scripts yourself:

```bash
cd ~/.local/share/storage-skill/skills/storage

scripts/scan.sh                  # read-only survey
scripts/scan.sh --roots "$HOME/Projects:$HOME/work"

scripts/clean.sh                 # dry run: shows what it would remove
scripts/clean.sh --apply         # really delete
scripts/clean.sh --list          # the cleanup targets
scripts/clean.sh --apply --only brew,npm,uv
scripts/clean.sh --apply --skip derived-data
```

## Private settings for your machine

The skill is generic. Facts about your own machine go in `skills/storage/local.md`, which git ignores:

```bash
cd ~/.local/share/storage-skill/skills/storage
cp local.example.md local.md
```

Use it for your project folders, where your agent tool keeps worktrees, how to find and message the sessions that own project data, how to see which builds are running, and things you want kept. The skill reads it at the start of every run. It can add detail. It cannot relax the safety rules.

## What is in the repository

```text
skills/storage/
  SKILL.md                       the skill: steps, rules, message template, report format
  references/cleanup-catalog.md  who decides each kind of data, and how to clean it
  scripts/scan.sh                read-only survey
  scripts/clean.sh               cache cleaner, dry run by default
  scripts/clean-tools.sh         package manager and Docker targets, loaded by clean.sh
  local.example.md               template for your private overlay
tests/test_clean.sh              safety tests for clean.sh
```

## Tests

```bash
tests/test_clean.sh
```

The tests build a throwaway home folder and check that the cleaner removes only idle, closed, allow-listed caches, and that a dry run deletes nothing.

## Limits

- "In use" is judged from open files, running processes and recent writes. A cache that a paused tool will want again is still removed, and the tool then rebuilds it.
- The size a tool's own command frees is measured from its cache folder, or from free space when it has none, so it is approximate.
- Review the dry run before you pass `--apply`. You are responsible for what you delete.

## License

MIT. Copyright (c) 2026 Dhananjay Bhosale. See [LICENSE](LICENSE).
