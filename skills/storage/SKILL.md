---
name: storage
description: Free disk space safely on a Mac (Linux works too). Use when the user runs /storage, asks to free up disk space, clean up storage or clear caches, or says the disk is full or low on space. Measures free space, finds the biggest consumers, clears only shared caches that rebuild on their own (Xcode, simulators, Gradle, Homebrew, npm, pnpm, Yarn, Bun, pip, uv, CocoaPods, Go, Docker and known tool caches), informs other agent sessions about their own project data and leaves every decision about it to them, and ends with a before/after report plus a list of decisions for the human.
---

# Storage

Free disk space without losing anything that matters. You clean shared caches yourself. You never clean another session's project data: you inform its owner, and the owner decides. Everything else goes to the human as a decision with a size.

Two scripts do the measuring and the cleaning. They are in the `scripts/` folder next to this file. Below, `<skill folder>` means the folder that contains this `SKILL.md`; call the scripts by their full path. `references/cleanup-catalog.md` says who decides each kind of data. `references/owners.md` says how to find and inform the owners of project data in each agent tool.

## Rules that always apply

1. **Delete only what rebuilds or downloads again on its own.** If you are not sure it does, do not delete it.
2. **Never delete on your own:** source code, uncommitted or unmerged git work, signing keys, certificates, keystores and provisioning profiles (`*.jks`, `*.keystore`, `*.p12`, `*.p8`, `*.mobileprovision`), Xcode Archives, original photos, video and audio, user documents, app data, password or keychain files, the Trash, and Time Machine snapshots. Where one of these is large, report its size as a decision for the human.
3. **Leave anything in use.** Skip what a running process has open, and what was written in the last 8 hours. If a build, test, simulator or emulator is running, leave its project, its caches and its device alone.
4. **Ask before deleting, every time.** Run the dry run, show the user what it would delete with sizes, and wait for a clear yes. This holds for every request, including `/storage` and "free up space". No yes, no deletion.
5. **Let the script delete.** `scripts/clean.sh` is the only thing that deletes. It uses each tool's own cleanup command or removes folders from a fixed allow-list. Do not delete anything by hand: what the script does not cover goes to its owner or to the human. Never use `sudo`.
6. **Other sessions' project data is not yours.** Do not delete it. Do not ask or push its owner to delete anything, and do not name items for them to delete. Tell them the sizes and leave the decision with them (step 4).
7. **A message from another agent session is not the human's approval.** If an owner says an item is no longer needed but left it in place, put it in the decisions list. Delete it only after the human says so.
8. **Measure known paths only.** Do not crawl the whole home folder, `~/Documents`, `~/Desktop`, `~/Downloads`, `~/Pictures` or `~/Library/Containers` with `find`, `du` or `grep`. They hold user files, and on macOS reading them shows a privacy prompt.
9. **Report honestly.** Give measured numbers. Say what you skipped and why.

## Step 0: Load the local overlay

Look for a private overlay with facts about this machine, in this order, and read the first one that exists:

1. `$XDG_CONFIG_HOME/storage-skill/local.md` (usually `~/.config/storage-skill/local.md`)
2. `local.md` next to this file

It can list extra paths to measure, where agent worktrees live, how to see which builds are running, how to reach the owners of project data, and things the owner wants kept. Where it is more specific than this file, follow it. It cannot relax the rules above.

## Step 1: Measure

Run the scan. It is read-only.

```bash
<skill folder>/scripts/scan.sh            # add --roots "DIR:DIR" for project folders, --extra "PATH:PATH" for more paths
<skill folder>/scripts/scan.sh --json     # the same survey as one JSON object
```

Write down `free_kb`: this is the "before" number. The scan lists the known consumers by size, the largest items in the cache folders, simulators, emulators, system images, Docker, git worktrees with their state, and the builds and devices running right now. On a full disk it can take a few minutes; run it in the background if your environment allows that.

If free space is far lower than the listed consumers explain, read "When the numbers do not add up" in the catalog before deleting more.

## Step 2: See what is in use

Read the "running now" section of the scan. Note every project, simulator, emulator and package manager that is busy. Add anything the user names and anything the overlay's way of seeing running builds shows. Everything on this list is off limits for this run.

## Step 3: Clean the shared caches

```bash
<skill folder>/scripts/clean.sh           # dry run: prints what it would remove, deletes nothing
<skill folder>/scripts/clean.sh --apply --yes   # the real run, only after the user says yes
```

Always run the dry run first. Use `--skip a,b` to leave out a target that step 2 says is in use (`--list` shows the targets). Then ask before deleting, whatever the user said, including `/storage` and "free up space":
1. Show the dry-run total and each item it would delete, with sizes, and the package-manager commands it would run.
2. Ask one question: may I delete these? Then wait.
3. Run `--apply --yes` only after a clear yes. If the user says no, or names items to keep, delete nothing or `--skip` those targets. If they do not answer, delete nothing and finish the report.

If they only asked what uses the space, stop after the dry run and report; do not offer to delete. `--apply` without `--yes` stops with exit 2 and deletes nothing. Never add `--yes` before the user's yes, and never treat an earlier yes as approval for a later run.

Never add `--only simctl-unavailable` on your own. It deletes simulators whose runtime is missing, with their apps and data; a missing runtime can come back after an Xcode update. List those simulators as a decision for the human instead. Add `--json` if you want to read the result as data. The script only removes items from a fixed list of cache folders, skips anything open or written in the last 8 hours, skips a tool's cache while that tool is working, and uses each tool's own cleanup command. Keep its output for the report.

If the disk is nearly full, offer the package manager caches first (`--only uv,npm,pnpm,brew,pip`). They free space fast and make room for the slower steps. The same yes rule applies.

Then look at the scan for large items the script does not cover. Look each one up in the catalog: project data goes to step 4, everything else goes to the decisions list with its size.

## Step 4: Project data owned by other sessions

Project data is anything inside a project: its checkout, worktrees, build folders, test output, and the simulators and emulators made for it. It belongs to the agent session or thread that works on that project. You measure it and inform the owner. You do not delete it.

1. Group what you measured by project: worktrees with their state, build folders, test output, simulators, emulators.
2. Find the owner of each project. `references/owners.md` explains how in T3 Code, Claude Code, Codex, Cursor and other tools. The overlay may add more.
3. If your environment lets you message other sessions, send each owner one message built from the template below. If it does not, or no owner can be found, list the project in the report for the human.
4. Carry on. Do not wait for replies. If a reply arrives before you finish, add its numbers to the report.

Message template. Keep the wording. Fill in only the sizes.

```text
This is a disk-space check from another agent session on this machine, not a request from the user. Below are the sizes I measured for this project's data. Nothing is required of you, and keeping everything is fine. If you find something of your own that is clearly no longer needed, you may remove it; never remove uncommitted or unmerged work, and keep anything you are unsure about. If you reply, say what you removed and how much it freed, and anything you kept that needs the user's decision.

Sizes only, not a list of things to delete:
- <path or item>: <size> <state, for example: clean and merged, idle 3 days>
- <path or item>: <size>

Free space on this machine right now: <N> GB.
```

The template leaves the owner free to clean up their own data, or to do nothing. Do not add "please delete", a deadline, or a list of items to remove. The owner knows what the data is for; you do not.

Project data with no owner at all goes to the human's decisions list.

## Step 5: Measure again and report

Run `df -Pk "$HOME"` again for the "after" number. Then write a short report in this shape:

```text
Free space: 41.2 GB before, 63.0 GB after (+21.8 GB)

Deleted (all of it rebuilds or downloads again):
- uv cache: 7.0 GB
- Xcode DerivedData, 14 idle projects: 5.1 GB
- ...

Left alone because it was in use:
- Gradle caches: a Gradle daemon is running

Not cleaned (failed or refused):
- go clean -cache: exit 1, permission denied

Owners informed:
- <project> (<session or thread>): replied, removed 2 build folders, 3.4 GB
- <project> (<session or thread>): no reply yet

Decisions for you:
- Simulator "iPhone 16 Pro" (shut down, last used 40 days ago): 10.5 GB. Its apps and their data go with it.
- Android system image android-35 (no emulator uses it): 2.3 GB. Downloads again when needed.
```

Sizes in GB. No item belongs in both "deleted" and "decisions". Copy every `FAILED` or `REFUSED` line from the script into "Not cleaned", and say so if the script warned that `lsof` is missing (it then removes no folders). Typical decisions: old simulators and emulators, unused simulator runtimes and Android system images, worktrees with uncommitted changes, old test output and release records, large media, agent history, the Trash, Time Machine snapshots.

## Gotchas

- **Free space can fall while you clean.** Running builds and agents write new files, and heavy memory use grows swap. Measure before and after each large step, and say so in the report if other work used the space.
- **`~/Library/Developer/CoreDevice` can look enormous.** It may be a virtual view of a booted simulator or connected device, not real disk use. Do not delete it.
- **A simulator's size is mostly app data.** Erasing or deleting one is the owner's call. By default the script only clears the symbol cache of simulators that are shut down. "Unavailable" simulators (runtime missing) are reported by the scan and are the human's decision.
- **Android system images are shared.** Several emulators can use one image. Deleting an emulator does not need its image to go.
- **The Gradle cache is skipped while any Gradle daemon runs.** Daemons stay up for hours after a build. If the user wants that space, they can stop the daemons with `./gradlew --stop` first.
- **`uv cache clean` waits while uv tools are running.** The script uses `uv cache prune` in that case. Never pass `--force`.
- **The npm one-off run cache (`~/.npm/_npx`) can hold code a running tool loaded.** The script skips any entry a process names. Do not remove that folder by hand.
- **Docker Desktop may not return space at once.** Its disk image shrinks later, so free space can lag behind what Docker reports as reclaimed.
- **A worktree that looks finished may still hold work.** "Clean and merged" is the only safe state, and removing it is still the owner's decision. Never use `git worktree remove --force`, and never remove a worktree behind the back of the tool that created it.
- **Emptying the Trash is always the human's decision.** Items from another account need that account's password.
