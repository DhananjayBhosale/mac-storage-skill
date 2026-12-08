# Local overlay (example)

Facts about your own machine go in a private overlay. The skill reads the first of these that exists:

1. `~/.config/storage-skill/local.md` (or `$XDG_CONFIG_HOME/storage-skill/local.md`). Best choice: it survives plugin updates and re-installs.
2. `local.md` next to `SKILL.md`. Git ignores it, but a plugin update replaces that folder.

Copy this file to one of those places and edit it. It can add detail to the skill. It cannot relax the safety rules. Delete any section you do not need.

## Paths

Project folders to search for git repositories and worktrees, and extra paths to measure:

```bash
scripts/scan.sh \
  --roots "$HOME/Projects:$HOME/work" \
  --extra "$HOME/path/to/agent-tool-data:$HOME/path/to/large-folder"
```

The same values can come from the `STORAGE_ROOTS` and `STORAGE_EXTRA_PATHS` environment variables.

## Where agent worktrees live

- Example: `~/agent-tool/worktrees/<project>/<worktree>`, created and removed by the agent tool. Do not remove them by hand; close or archive the session in the tool instead.

## How to find and inform the owner of project data

`references/owners.md` covers T3 Code, Claude Code, Codex and Cursor. Add only what is special here.

- Example: several agent accounts exist, each with its own config folder (`~/.claude-work`, `~/.claude-personal`). Sessions under any of them can own project data.

## How to see what is in use right now

- Example: `<command>` prints the builds and simulators that are running. Leave everything it lists alone, and pass the matching targets to `scripts/clean.sh --skip`.

## Keep on purpose

Things that look deletable on this machine but must stay:

- Example: `~/Projects/app/release-records/`: release history, not rebuildable.
- Example: `~/Library/Caches/<editing app>`: holds work in progress.

## Notes from earlier runs

- Example: what filled the disk last time, and what was safe to clear.
