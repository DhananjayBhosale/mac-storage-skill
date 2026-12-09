# Cleanup catalog

Who decides each kind of data, and how to clean it when cleaning is allowed.

- **script**: a shared cache that rebuilds on its own. `scripts/clean.sh` cleans it, with its guards. Nobody deletes it by hand.
- **owner**: project data. Inform the agent session or thread that owns it. Do not delete it. Do not tell them to delete it.
- **human**: put it in the decisions list with its size.
- **nobody**: leave it alone and do not report it as reclaimable.

## Apple development

| Location | What it is | Who decides | How |
|---|---|---|---|
| `~/Library/Developer/Xcode/DerivedData/*` | Build output and indexes. Xcode rebuilds them. | script | Folders idle for 8+ hours. Leave any project that is building or testing. |
| `~/Library/Developer/Xcode/* DeviceSupport/*` | Debug symbols copied from a connected device. Xcode copies them again in a few minutes. | script | The script keeps the newest copy per device model and removes older copies that are also more than 30 days old. |
| `~/Library/Developer/CoreSimulator/Caches` | Simulator dyld caches. They rebuild at the next boot. | script | Only when no simulator is booted. |
| Unavailable simulators | Devices whose runtime is missing. They cannot boot until the runtime is back, and they still hold their apps and data. | human | `clean.sh --apply --yes --only simctl-unavailable` runs `xcrun simctl delete unavailable`, only when the human asks. It is never part of a default run. |
| Symbol cache inside a shut-down simulator | `data/Library/Caches/com.apple.coresymbolicationd`. Rebuilds at the next boot. | script | Shut-down and idle simulators only. |
| `~/Library/Developer/CoreSimulator/Devices/<UDID>` | A simulator with its apps and data. | owner, or human if it has no owner | The owner may `xcrun simctl erase` or `delete` it. |
| Simulator runtimes | Several GB each. A new download is needed after removal. | human | `xcrun simctl runtime list`, then `xcrun simctl runtime delete <id>`. Never remove one that an existing simulator uses. |
| `~/Library/Developer/Xcode/Archives` | Release builds and their debug symbols. They do not rebuild. | human | Never clean on your own. |
| `~/Library/Developer/CoreDevice` | Often a virtual view of a device. Not real disk use. | nobody | Leave it. |
| `~/Library/Caches/com.apple.dt.Xcode`, `org.swift.swiftpm` | Xcode and SwiftPM caches. | script | Only when Xcode and Swift builds are not running. |

## Android and Gradle

| Location | What it is | Who decides | How |
|---|---|---|---|
| `~/.gradle/caches/build-cache-*` | Gradle build cache. | script | Entries 2 days old or more, only while no Gradle build or daemon runs and nothing has the cache open, and only when the Gradle home is inside the home folder. |
| `~/.gradle/caches` (the rest) | Downloaded dependencies and transforms. Gradle removes unused entries itself after about 30 days. | human, when it is very large | A full delete forces every project to download again. Only suggest it when no Gradle daemon is running. |
| `~/.gradle/wrapper/dists/*` | One Gradle install per version. | human | Downloads again when a project needs that version. List sizes, and say which versions no project's `gradle-wrapper.properties` names, if you checked. |
| `~/.android/avd/*.avd` | An emulator with its data. | owner, or human if it has no owner | The owner may run `avdmanager delete avd -n <name>`. Never delete a running one. |
| AVD registration without a folder | A dead entry. No space. | report only | Mention it. |
| `<sdk>/system-images/*` | Emulator system images. Shared between emulators. | human | Only images that no emulator's `config.ini` points at: `sdkmanager --uninstall "system-images;..."`. |
| Old SDK platforms, build-tools, NDK versions | Re-downloadable, but projects pin versions. | human | List sizes. |

## Package managers and tools

| Location | Who decides | How |
|---|---|---|
| Homebrew cache and old versions | script | `brew cleanup -s`. It also removes old versions of installed formulae (pinned ones are kept); reinstalling an old version needs a download. |
| npm cache `~/.npm/_cacache` | script | `npm cache clean --force` |
| `~/.npm/_npx/*` (one-off run cache) | script | Only folders that no running process names. |
| pnpm store | script | `pnpm store prune` removes only packages no project links to. |
| Yarn, Bun, pip, CocoaPods, Go build cache | script | `yarn cache clean`, `bun pm cache rm`, `pip cache purge`, `pod cache clean --all`, `go clean -cache` |
| uv cache | script | `uv cache clean`, or `uv cache prune` while uv tools are running. Never `--force`. |
| Cargo registry, Go module cache, Maven repository, Dart pub cache | human, when large | They download again, but every project pays for it. List sizes. |
| Rust toolchains, Node versions, Python versions, Ruby versions | human | List sizes. |
| Docker build cache and dangling images | script | `docker builder prune -f`, `docker image prune -f` |
| Docker images in use, stopped containers, volumes | human | Volumes hold data. Never prune them on your own. |
| Model and dataset caches (`~/.cache/huggingface`, `~/.ollama/models`) | human | Large downloads. List sizes. |
| Conda packages `~/.conda/pkgs` | human | `conda clean --all` removes unused packages. List sizes. |
| Browser test binaries (for example Playwright) | human | They need a manual reinstall. |

## User cache folders

`~/Library/Caches/*` and `~/.cache/*` are not all safe. Some apps keep work in progress there.

- The script clears a short list of known tool caches (`electron`, `electron-builder`, `node-gyp`, `pnpm`, `typescript`; on macOS also `org.swift.swiftpm` and `com.apple.dt.Xcode`), plus leftover app-update downloads on macOS (`*-updater`, `*.ShipIt`, `org.sparkle-project.Sparkle`).
- Every other large entry goes to the human with its size and, if you can tell, the app that owns it and whether it looks like a download cache or work in progress. Media, editing and creative apps often keep unsaved work in their cache folder.
- Never remove a browser profile, a mail store, or anything under `~/Library/Application Support`, `~/Library/Containers` or `~/Library/Group Containers`.

## Projects, worktrees and agent data

| Item | Who decides | Notes |
|---|---|---|
| Build folders inside a project or worktree (`build`, `.build`, `.gradle`, `node_modules`, `target`, `Pods`, or a `DerivedData` folder inside the project; Xcode's shared `~/Library/Developer/Xcode/DerivedData` is a script row) | owner | They rebuild, but a session may be mid-task. Give the owner the sizes. |
| A worktree that is clean, merged and idle | owner | The owner, or the tool that created it, removes it with `git worktree remove` (no `--force`). |
| A worktree with uncommitted or unmerged work, or a locked one | owner, then human | Never removed without the human. A safe offer to the human: save the changes as a patch file, check that the patch applies back, then remove. |
| Test output, screenshots, recordings, reports | owner | Reports and release records are usually kept. Raw screenshots of a finished run are usually not. The owner knows. |
| Release build records, signed builds | human | |
| Agent history and session transcripts | human | |
| Original media, exports, documents | human | Never clean. Report the size only. |
| The Trash | human | Cannot be undone. |

## When the numbers do not add up

Check these before deleting more:

- **Time Machine local snapshots** hold deleted data until they expire: `tmutil listlocalsnapshots /`. Removing them is the human's decision.
- **Swap** uses disk when memory is short: `sysctl vm.swapusage`. It shrinks when the heavy work stops.
- **Purgeable space**: Finder counts it as free, `df` does not. Report the `df` number and say which one it is.
- **Something is growing right now**: measure free space twice, 30 seconds apart. If it falls, find the running job and report it. Do not delete that job's files.
- **A large folder you have not measured**: measure the top level of specific folders, one at a time. Do not crawl the whole home folder.

## Linux

The scripts run on Linux too. The Apple rows do not apply. The rest maps like this:

| macOS | Linux |
|---|---|
| `~/Library/Caches` | `$XDG_CACHE_HOME`, usually `~/.cache` (only used when it is inside the home folder) |
| `~/Library/Android/sdk` | `~/Android/Sdk`, or `$ANDROID_HOME` |
| `~/.Trash` | `~/.local/share/Trash` |
| Yarn, pip, Go build caches in `~/Library/Caches` | `~/.cache/yarn`, `~/.cache/pip`, `~/.cache/go-build` |

`$GRADLE_USER_HOME`, `$ANDROID_HOME`, `$ANDROID_SDK_ROOT`, `$ANDROID_AVD_HOME` and `$ANDROID_USER_HOME` are honoured on both systems when they hold absolute paths. `~/.cache/JetBrains` (IDE indexes) is a human decision: the IDE rebuilds it, but slowly.
