# Local overlay (example)

Copy this file to `local.md` in the same folder and edit it. `local.md` is ignored by git, so facts about your machine stay private. The skill reads `local.md` at the start of every run. It can add detail to the skill. It cannot relax the safety rules.

Delete any section you do not need.

## Paths

Project folders to search for git repositories and worktrees, and extra paths to measure:

```bash
scripts/scan.sh \
  --roots "$HOME/Projects:$HOME/work" \
  --extra "$HOME/path/to/agent-tool-data:$HOME/path/to/large-folder"
```

## Where agent worktrees live

- Example: `~/agent-tool/worktrees/<project>/<worktree>`, created and removed by the agent tool. Do not remove them by hand; close or archive the session in the tool instead.

## How to find the owner of project data

- Example: list sessions with `<tool or command>`, then search by project name, worktree folder name, simulator name or emulator name.

## How to inform an owner

- Example: send one message per owner with `<tool or command>`. Use the message template from `SKILL.md` unchanged.
- If a run cannot message anyone (a scheduled or headless run), list the owners in the report.

## How to see what is in use right now

- Example: `<command>` prints the builds and simulators that are running. Leave everything it lists alone.

## Keep on purpose

Things that look deletable on this machine but must stay:

- Example: `~/Projects/app/release-records/`: release history, not rebuildable.
- Example: `~/Library/Caches/<editing app>`: holds work in progress.

## Notes from earlier runs

- Example: what filled the disk last time, and what was safe to clear.
