# storage

An agent skill that frees disk space on a developer's Mac without deleting anything you need. Linux works too.

Type `/storage` in your coding agent, or say "free up disk space". The agent measures the disk, clears caches that rebuild on their own, tells other agent sessions how much space their projects use, and ends with a short report and a list of decisions for you.

It works with any agent that loads `SKILL.md` skills: Claude Code, Codex, Cursor, T3 Code, Hermes and others. The two scripts also work on their own from a terminal.

## What it does

1. **Measures.** Free space, then the biggest consumers: Xcode DerivedData, simulators, device debug symbols, Gradle, Android emulators and system images, user cache folders, Homebrew, npm, pnpm, Yarn, Bun, pip, uv, Docker, git worktrees and project build folders.
2. **Clears shared caches.** Only things that rebuild or download again on their own. It uses each tool's own command where one exists (`brew cleanup`, `pnpm store prune`, `go clean -cache`, ...).
3. **Informs, never orders.** Project data (checkouts, worktrees, build folders, simulators made for a project) belongs to the agent session working on it. The skill sends that session the sizes and lets it decide. If your agent cannot message other sessions, the projects are listed in the report for you.
4. **Reports.** Free space before and after, what was deleted, what was left alone and why, and the decisions that need you.

## What it does not do

- It does not delete source code, git work, worktrees, project build folders such as `build` or `node_modules`, simulators, emulators, archives, signing keys, media, documents, app data, the Trash or Time Machine snapshots. Those are reported with their size. (Xcode's shared DerivedData folder is cleaned, because Xcode rebuilds it. Simulators whose runtime is missing are deleted only if you ask for `--only simctl-unavailable`.)
- It does not crawl your home folder. It measures a fixed list of known locations, the paths you give it, and git repositories up to four levels deep in your project folders (`--roots`; by default `~/Developer`, `~/Projects`, `~/Code`, `~/src`, `~/dev`, `~/work`, `~/repos`, `~/git`, `~/workspace`, `~/AndroidStudioProjects`, `~/StudioProjects` and `~/XcodeProjects`, where they exist).
- It does not use `sudo` and refuses to run as root.
- It sends nothing over the network. The tools it calls clean local caches only.
- It does not run on Windows.

## Safety model

The rules are layered, so one mistake cannot delete the wrong thing:

| Layer | What it does |
|---|---|
| Dry run by default, and you say yes | `clean.sh` prints what it would remove. It deletes only with `--apply --yes`; `--apply` alone refuses (exit 2). The agent shows you the dry run with sizes and adds `--yes` only after you say yes. |
| Fixed allow-list | A folder can be removed only if it is exactly one level below a known cache folder (`scripts/lib.sh`, `allowed_path`). Most rules name the folder exactly (`electron`, `node-gyp`, `org.swift.swiftpm`, ...). Four rules match a pattern instead: any folder inside Xcode's `DerivedData`, inside `CoreSimulator/Caches` and inside `* DeviceSupport`, and app-update downloads in `~/Library/Caches` (`*.ShipIt`, `*/org.sparkle-project.Sparkle`, and `*-updater` only when it holds electron-updater's `pending` folder). Paths with `..`, `.` or `//` are refused. The one exception is the Gradle build cache, where single entries 2 days old or more are deleted inside `build-cache-*`, and only when the Gradle home is inside your home folder. |
| In-use checks | Folders: it skips symbolic links, anything a running process has open (from `lsof`, also when a parent folder or your home is a symlink) and anything written in the last 8 hours. Without `lsof` it removes no folders at all. Tool caches: it skips a tool while a process of that tool is working (judged from `ps`). |
| Tools clean themselves | For package managers and Docker it runs the tool's own cleanup command instead of `rm`. Docker is cleaned only on a local engine, never a remote host. |
| No root, one run at a time | It refuses to run as root, and a second `--apply` run refuses to start (exit 3) while the first is running. |
| Nothing that does not rebuild | Targets that delete something which does not rebuild (`simctl-unavailable`) never run by default; they need `--only`. |
| Agent rules | `SKILL.md` lets only the script delete, forbids deleting other sessions' project data or asking them to, and says a message from another session is never your approval. Everything uncertain becomes a decision for you. |

## Sample report

Illustrative output. The names and numbers are examples, shaped like a run on a busy development Mac.

```text
Free space: 233.1 GB before, 246.2 GB after (+13.1 GB; running builds used some space meanwhile)

Deleted (all of it rebuilds or downloads again; brew also removed old formula versions):
- uv cache: 7.0 GB
- Xcode DerivedData, 103 idle build folders: 4.9 GB
- npm cache and 6 idle npx entries: 1.3 GB
- pnpm store, unused packages: 0.5 GB
- Homebrew and pip caches: 0.2 GB
- Simulator symbol caches (3 shut-down simulators): 0.2 GB
- node-gyp, pnpm metadata and app-update downloads: 0.1 GB

Left alone because it was in use:
- Gradle build cache (1.5 GB): a Gradle build is running
- Electron and SwiftPM caches: written in the last 8 hours
- One app-update download: open in a running app

Owners informed:
- Shop app, Android (its agent thread): 12 worktrees, 18.9 GB, 7.4 GB of it build output; replied, kept all
- Notes app, iOS (its agent thread): 2.4 GB, no reply yet

Decisions for you:
- Simulator "iPhone 18 Pro", shut down: 10.5 GB. Its apps and data go with it.
- 6 Android emulators, all stopped: 25.7 GB.
- Android system image android-36 google_apis_playstore, unused: 2.3 GB.
- Playwright browsers: 2.0 GB. Needs `npx playwright install` afterwards.
```

The agent writes this report from the scan, the output of `clean.sh --apply --yes` and the owners' replies.

The agent always asks before it deletes anything, even when you run `/storage` or say "free up space". It runs the dry run, shows you what it would delete with the sizes, and waits for your yes. If you say no, nothing is deleted and you still get the report. If you only ask "what is using my disk?", it reports and does not offer to delete.

## Install

The repository is `mac-storage-skill`; the skill inside it is called `storage`. Clone it once. Every symlink install below points at this folder, so `git pull` updates them all. (The Claude Code plugin keeps its own copy and updates through `/plugin`.)

```bash
git clone https://github.com/DhananjayBhosale/mac-storage-skill.git ~/.local/share/storage-skill
```

**Claude Code**, as a skill (gives the command `/storage`):

```bash
mkdir -p ~/.claude/skills
ln -s ~/.local/share/storage-skill/skills/storage ~/.claude/skills/storage
```

If you use `CLAUDE_CONFIG_DIR`, link it into `$CLAUDE_CONFIG_DIR/skills` instead.

**Claude Code**, as a plugin (gives the command `/storage:storage`):

```text
/plugin marketplace add DhananjayBhosale/mac-storage-skill
/plugin install storage@mac-storage-skill
```

**Codex** (current versions read `~/.agents/skills`; older ones read `~/.codex/skills`):

```bash
mkdir -p ~/.agents/skills
ln -s ~/.local/share/storage-skill/skills/storage ~/.agents/skills/storage
```

**Cursor:** Cursor also reads `~/.claude/skills` and `~/.codex/skills`, so a link made for Claude Code works. Or:

```bash
mkdir -p ~/.cursor/skills
ln -s ~/.local/share/storage-skill/skills/storage ~/.cursor/skills/storage
```

**T3 Code:** T3 Code runs Claude Code and Codex, so it loads the skill from the Claude or Codex folder above. T3 threads can message each other, so here the skill informs each project's own thread directly (see `skills/storage/references/owners.md`). Each message wakes that thread and uses its account's usage; the skill sends one message per project.

**Hermes:**

```bash
mkdir -p ~/.hermes/skills
ln -s ~/.local/share/storage-skill/skills/storage ~/.hermes/skills/storage
```

**Any other agent:** link or copy `skills/storage` into the folder your agent reads skills from. If it has none, tell it: "Read `~/.local/share/storage-skill/skills/storage/SKILL.md` and follow it."

**No agent:** use the scripts directly (next section).

## Use

In your agent:

```text
/storage
```

Or ask in words: "free up disk space", "the disk is almost full", "clean up storage".

The scripts on their own:

```bash
cd ~/.local/share/storage-skill/skills/storage

scripts/scan.sh                                  # read-only survey
scripts/scan.sh --roots "$HOME/Projects:$HOME/work" --extra "$HOME/big-folder"
scripts/scan.sh --json > scan.json               # machine-readable

scripts/clean.sh                                 # dry run: what it would remove
scripts/clean.sh --apply --yes                   # really delete
scripts/clean.sh --list                          # the cleanup targets
scripts/clean.sh --apply --yes --only brew,npm,uv
scripts/clean.sh --apply --yes --skip derived-data
scripts/clean.sh --json                          # dry run as JSON
```

Exit status: 0 done, 1 something failed or was refused (see the `FAILED`/`REFUSED` lines), 2 bad usage (including `--apply` without `--yes`), 3 another cleanup is running.

### JSON output

`--json` prints one object. Sizes are in KB. `schema` changes only when a field is removed or renamed.

```json
{"tool":"clean","version":"0.2.0","schema":1,"os":"Darwin","mode":"dry-run","idle_hours":8,
 "open_file_check":true,"free_before_kb":244142440,"free_after_kb":244142440,"total_kb":7969177,
 "actions":[{"target":"derived-data","action":"would_remove","kb":3879731,"path":"/Users/me/Library/Developer/Xcode/DerivedData/App-abc","detail":""}],
 "left_alone":[{"target":"dev-caches","reason":"written in the last 8h","path":"/Users/me/Library/Caches/electron"}]}
```

`action` is one of `removed`, `would_remove`, `ran`, `would_run`, `skipped`, `failed`, `refused`. The scan's object has `free_kb`, `disk_kb`, `consumers`, `breakdowns`, `simulators`, `emulators`, `system_images`, `docker`, `worktrees`, `processes`, `time_machine_snapshots` and `swap`.

## Private settings for your machine

The skill is generic. Facts about your own machine go in a private overlay that the agent reads at the start of every run:

```bash
mkdir -p ~/.config/storage-skill
cp ~/.local/share/storage-skill/skills/storage/local.example.md ~/.config/storage-skill/local.md
```

Use it for your project folders, where your agent tools keep worktrees, how to see which builds are running, and things you want kept. It can add detail. It cannot relax the safety rules. A `local.md` next to `SKILL.md` also works and is ignored by git, but a plugin update replaces that folder.

## Catalog

What the skill does with each location. "Script" means `clean.sh` cleans it. "Human" means you decide; the agent lists it with its size. "Owner" means the agent session that works on that project is informed and decides. Full details: [`skills/storage/references/cleanup-catalog.md`](skills/storage/references/cleanup-catalog.md).

| Location | Who decides | How |
|---|---|---|
| Xcode DerivedData folders (macOS) | script | Folders idle 8+ hours and not open |
| Simulator caches `CoreSimulator/Caches` (macOS) | script | Only while no simulator is booted |
| Symbol cache inside shut-down simulators (macOS) | script | `com.apple.coresymbolicationd` only |
| Unavailable simulators (macOS) | human | Hold apps and data; `--only simctl-unavailable` deletes them when you ask |
| Device debug symbols `* DeviceSupport` (macOS) | script | Keeps the newest per device model; removes older copies past 30 days |
| Xcode and SwiftPM caches (macOS) | script | Only while Xcode and Swift builds are not running |
| App-update downloads `*-updater`, `*.ShipIt`, Sparkle (macOS) | script | Idle and not open |
| Gradle build cache `build-cache-*` | script | Entries 2 days old or more, only while no Gradle runs, only inside the home folder |
| Electron, electron-builder, node-gyp, pnpm, TypeScript caches | script | Idle and not open |
| npm one-off run cache `~/.npm/_npx` | script | Entries no running process uses |
| Homebrew | script | `brew cleanup -s` (also removes old versions of installed formulae) |
| npm cache | script | `npm cache clean --force` |
| pnpm store | script | `pnpm store prune` (unreferenced packages only) |
| Yarn 1 cache | script | `yarn cache clean` |
| Bun cache | script | `bun pm cache rm` |
| pip cache | script | `pip cache purge` |
| uv cache | script | `uv cache clean`, or `uv cache prune` while uv runs |
| CocoaPods cache | script | `pod cache clean --all` |
| Go build cache | script | `go clean -cache` |
| Docker build cache and dangling images | script | `docker builder prune -f`, `docker image prune -f`; local engine only |
| Rest of `~/.gradle/caches`, Gradle wrapper versions | human | Re-download for every project |
| Simulators, Android emulators | owner, else human | Hold app data |
| Simulator runtimes, Android system images, SDK versions | human | Large re-downloads |
| Xcode Archives, signed builds, release records | human | Do not rebuild |
| Cargo, Go modules, Maven, Dart pub, Conda packages | human | Re-download for every project |
| Rust, Node, Python, Ruby toolchains | human | Projects pin versions |
| Docker images in use, stopped containers, volumes | human | Volumes hold data |
| Hugging Face, Ollama models, Playwright browsers | human | Large or manual re-downloads |
| Worktrees, project build folders, test output | owner | Never removed by the skill |
| Agent history and config folders | human | Hold sign-ins and transcripts |
| Other `~/Library/Caches` and `~/.cache` entries | human | Some apps keep work there |
| The Trash, Time Machine snapshots, media, documents | human | Cannot be undone |

## FAQ

**Why doesn't it delete `node_modules` and build folders?** They rebuild, but an agent session may be in the middle of a task in that project. The session that owns the project knows; the skill does not. So it tells the owner the sizes and lets them decide.

**Why 8 hours?** Long enough that a cache written by today's work is left alone, short enough that yesterday's caches go. Change it with `--idle-hours`.

**Will my next build be slower?** Yes, once. Xcode, Gradle and the package managers rebuild or download what they need on the next build.

**It skipped the Gradle cache. Why?** A Gradle build or daemon was running. Daemons stay up for hours. Run `./gradlew --stop` first if you want that space.

**Free space went up less than "removed about" says.** macOS can hold deleted data in local Time Machine snapshots, Finder counts "purgeable" space that `df` does not, swap grows under memory pressure, Docker Desktop shrinks its disk image later, and running builds keep writing. The report says which number is which.

**Can I run it from cron or a scheduled agent?** `scan.sh` and the dry run, yes. Deleting needs your yes, so a scheduled agent should report the dry run and leave `--apply --yes` to you. A scheduled run also cannot message other sessions, so project data only appears in the report.

**Does it work on Linux?** Yes. The Apple targets are skipped, and caches are found under `$XDG_CACHE_HOME` (usually `~/.cache`). CI runs the tests on Ubuntu and macOS.

**How does it know something is in use?** Open files from `lsof`, process command lines from `ps`, and file times. It cannot know that a paused tool will want a cache later; that tool then rebuilds it.

**The Trash shows 0 KB but it is not empty.** On macOS the Trash is privacy-protected. Without Full Disk Access for your terminal or agent, `du` cannot read it. Emptying it is always your decision anyway.

## Uninstall

The skill installs nothing outside the folders you linked. Its scripts write only a temporary folder and a lock in `$TMPDIR`, both removed at the end of each run.

Remove whichever of these you created. `rm -r` removes a symlink or a copied folder.

```bash
rm -r ~/.claude/skills/storage           # or "$CLAUDE_CONFIG_DIR/skills/storage"
rm -r ~/.agents/skills/storage ~/.codex/skills/storage
rm -r ~/.cursor/skills/storage ~/.hermes/skills/storage
rm -r ~/.local/share/storage-skill       # the clone
rm -r ~/.config/storage-skill            # only if you made a private overlay
```

Plugin install: `/plugin uninstall storage@mac-storage-skill`, then `/plugin marketplace remove mac-storage-skill`.

## Repository

```text
skills/storage/
  SKILL.md                       the skill: rules, steps, message template, report format
  references/cleanup-catalog.md  who decides each kind of data, and how to clean it
  references/owners.md           finding and informing owners in each agent tool
  scripts/scan.sh                read-only survey
  scripts/clean.sh               cache cleaner, dry run by default
  scripts/lib.sh                 shared helpers, paths and the delete allow-list
  local.example.md               template for your private overlay
tests/run.sh                     test runner (see CONTRIBUTING.md)
```

## Limits

- "In use" is judged from open files, running processes and recent writes.
- The space a tool's own command frees is measured from its cache folder, or from free space when it has none, so it is approximate.
- Running the scripts yourself: review the dry run before you pass `--apply --yes`. Through an agent: it shows you the dry run and waits for your yes (see "Use"). You are responsible for what you approve.

## License

MIT. See [LICENSE](LICENSE).
