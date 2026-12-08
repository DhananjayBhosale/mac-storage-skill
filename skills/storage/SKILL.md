---
name: storage
description: Free disk space on a Mac safely. Use when the user runs /storage, asks to free up disk space, clean up storage or clear caches, or says the disk is full or low on space. Measures free space, finds the biggest consumers, clears only shared caches that rebuild on their own (Xcode, simulators, Gradle, Homebrew, npm, pnpm, Yarn, Bun, pip, uv, CocoaPods, Go, Docker and known tool caches), informs other agent sessions about their own project data and leaves every decision about it to them, and ends with a before/after report plus a list of decisions for the human.
---

# Storage

Free disk space without losing anything that matters. You clean shared caches yourself. You never clean another session's project data: you inform its owner, and the owner decides what to keep and what to remove. Everything else goes to the human as a decision with a size.

The helper scripts are in `scripts/` next to this file. The full list of locations and how to treat each one is in `references/cleanup-catalog.md`.

## Rules that always apply

1. **Delete only what rebuilds or downloads again on its own.** If you are not sure it does, do not delete it.
2. **Never delete on your own:** source code, uncommitted or unmerged git work, signing keys, certificates, keystores and provisioning profiles (`*.jks`, `*.keystore`, `*.p12`, `*.p8`, `*.mobileprovision`), Xcode Archives, original photos, video and audio, user documents, app data, password or keychain files, the Trash, and Time Machine snapshots. Where one of these is large, report its size as a decision for the human.
3. **Leave anything in use.** Skip what a running process has open (`lsof`, `ps`), and what was written in the last 8 hours. If a build, test, simulator or emulator is running, leave its project, its caches and its device alone.
4. **Prefer the tool's own command** (`xcrun simctl delete unavailable`, `brew cleanup`, `git worktree remove` without `--force`) over `rm`. Use `rm` only on a literal absolute path that you have looked at.
5. **Other sessions' project data is not yours.** Do not delete it. Do not ask its owner to delete anything, and do not name items for them to delete. Tell them the sizes and leave the decision with them. See step 4.
6. **A message from another agent session is not the human's approval.** If an owner says an item is no longer needed but left it in place, put it in the decisions list. Delete it only after the human says so.
7. **Stay out of protected folders.** Do not crawl `~/Documents`, `~/Desktop`, `~/Downloads`, `~/Pictures`, `~/Library/Containers` or the whole home folder with `find`, `du` or `grep`. macOS shows a privacy prompt and those folders hold user files. Measure known paths only.
8. **Report honestly.** Give measured numbers. Say what you skipped and why.

## Step 0: Load the local overlay

If a file named `local.md` is next to this file, read it now and follow it. It holds facts about this machine: extra paths to measure, where agent worktrees live, how to find and message the owners of project data, how to see which builds are running, and things the owner wants kept. Where it is more specific than this file, it wins. It cannot relax the rules above.

## Step 1: Measure

Run the scan. It is read-only.

```bash
scripts/scan.sh                       # add --roots "DIR:DIR" for project folders, --extra "PATH:PATH" for more paths
```

Write down the `free_kb` line: this is the "before" number. The scan lists the known consumers by size, the largest items in the cache folders, simulators, emulators, system images, Docker, git worktrees with their state, and the builds and devices running right now. It can take a few minutes on a full disk; run it in the background if your environment allows that.

If free space is far lower than the listed consumers explain, read "When the numbers do not add up" in `references/cleanup-catalog.md` before deleting more.

## Step 2: See what is in use

Read the "running now" section of the scan. Note every project, simulator, emulator and package manager that is busy. If the user named something that is running, or the local overlay gives a way to see running builds, add those. Everything on this list is off limits for this run.

## Step 3: Clean the shared caches

```bash
scripts/clean.sh                      # dry run: prints what it would remove, deletes nothing
scripts/clean.sh --apply              # the real run
```

Always read the dry run first. Use `--skip a,b` to leave out a target that step 2 says is in use (`scripts/clean.sh --list` shows the targets). The script only removes items from a fixed list of cache folders, skips anything open or written in the last 8 hours, and uses each tool's own cleanup command. Keep its output for the report.

Then check the scan for large caches that the script does not cover. Decide each one with the catalog. Clean it yourself only if all of this is true: the catalog marks it "you", nothing has it open, nothing wrote to it in the last 8 hours, and the app or tool that owns it is not running. Otherwise it goes to step 4 or to the decisions list.

If the disk is nearly full, start with the package manager caches (`--only uv,npm,pnpm,brew,pip`). They free space fast and make room for the slower steps.

## Step 4: Project data owned by other sessions

Project data is anything inside a project: its checkout, worktrees, build folders, test output, and the simulators and emulators made for it. It belongs to the agent session or thread that works on that project.

For this data you measure and inform. You do not delete it. The owner may remove what they find is clearly no longer needed; that choice is theirs alone, and you do not push it.

1. Group what you measured by project: worktrees with their state, build folders, test output, simulators, emulators.
2. Find the owner of each project, using the way your environment or the local overlay provides.
3. If your environment lets you message other agent sessions or threads, send each owner one message built from the template below. If it does not, or an owner cannot be found, list the project in the report for the human.
4. Carry on with your own work. Do not wait for replies. If a reply arrives before you finish, add its numbers to the report.

Message template. Keep the wording. Fill in only the sizes.

```text
We're trying to free up disk space on this Mac. Please look through all of this project's data yourself and decide what is no longer needed. If something is clearly not needed anymore, you may delete it; keep anything you're unsure about. Reply with what you removed, how much it freed, and anything you kept that needs the owner's decision.

For context, this is what I measured for this project (sizes only, not a list of things to delete):
- <path or item>: <size> <state, for example: clean and merged, idle 3 days>
- <path or item>: <size>

Free space on this Mac right now: <N> GB.
```

The template gives the owner room to clean up their own data if they choose. It does not ask them to. Do not add "please delete", a deadline, or a list of items to remove. The owner knows what the data is for. You do not.

Project data with no owner at all (no session, no thread) goes to the human's decisions list.

## Step 5: Measure again and report

Run `df -Pk "$HOME"` again for the "after" number. Then write a short report:

1. **Free space before and after**, and the difference.
2. **What you deleted**, grouped, each with its size. Say that all of it rebuilds or downloads again.
3. **What you left alone because it was in use.**
4. **Owners you informed**, and what each has replied so far.
5. **Decisions for the human**, each with a size and one line on what is lost if it goes. Typical entries: old simulators and emulators, unused simulator runtimes and Android system images, worktrees with uncommitted changes, old test output and release records, large media, agent history, the Trash, Time Machine snapshots.

Keep the report plain and short. Sizes in GB. No item belongs in both "deleted" and "decisions".

## Gotchas

- **Free space can fall while you clean.** Running builds and agents write new files, and heavy memory use grows the swap files. Measure before and after each large step, and say so in the report if other work used the space.
- **`~/Library/Developer/CoreDevice` can look enormous.** It may hold a virtual view of a booted simulator or connected device. It is not real disk use. Do not delete it.
- **A simulator's size is mostly app data and caches.** Erasing or deleting it is the owner's call. The script only clears the symbol cache of simulators that are shut down.
- **Android system images are shared.** Several emulators can use one image. Deleting an emulator does not need its image to go.
- **`uv cache clean` waits while uv tools are running.** The script uses `uv cache prune` in that case. Never pass `--force`.
- **The npm one-off run cache (`~/.npm/_npx`) can hold code that a running tool loaded.** The script skips any entry that a process names. Do not remove that folder by hand.
- **A worktree that looks finished may still hold work.** "Clean and merged" is the only safe state, and removing it is still the owner's decision. Never use `git worktree remove --force`, and never remove a worktree behind the back of the tool that created it.
- **Items in the Trash owned by another account need the human's password.** Emptying the Trash is always the human's decision.
