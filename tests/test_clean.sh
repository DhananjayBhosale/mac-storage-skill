#!/usr/bin/env bash
# Safety tests for skills/storage/scripts/clean.sh, run against a throwaway home folder.

# shellcheck source=helpers.sh
. "$(dirname "$0")/helpers.sh"

# The main cases use the macOS rules on every machine; the Linux section switches.
export STORAGE_SKILL_OS=Darwin
DD="Library/Developer/Xcode/DerivedData"
DS="Library/Developer/Xcode/iOS DeviceSupport"

mk "$DD/OldApp-aaa"
mk "$DD/NewApp-bbb"
mk "$DD/OpenApp-ccc"
mk "Library/Caches/electron"
mk "Library/Caches/SomeApp"
mk "Library/Caches/thing-updater/pending"
mk "Library/Caches/other-updater"
mk ".cache/node-gyp"
mk ".cache/SomeTool"
mk ".npm/_npx/abc123"
mk ".npm/_npx/inuse456"
mk "Documents"
mk "Projects/app/build"
mk ".gradle/caches/build-cache-1"
echo x > "$H/.gradle/caches/build-cache-1/old-entry"
echo x > "$H/.gradle/caches/build-cache-1/gc.properties"
mk "$DS/iPhone18,2 27.0 (A)"
mk "$DS/iPhone18,2 27.1 (B)"
mk "$DS/iPad16,1 26.3 (C)"
ln -s "$H/Projects/app" "$H/$DD/Link-ddd"
# DerivedData moved to another disk and linked back, as many people do.
mkdir -p "$FAKE/ext-dd/OpenExt-eee" "$FAKE/ext-dd/IdleExt-fff"
echo data > "$FAKE/ext-dd/OpenExt-eee/file"; echo data > "$FAKE/ext-dd/IdleExt-fff/file"

old "$H"
# Things that must look recent.
touch "$H/$DD/NewApp-bbb/file"
echo x > "$H/.gradle/caches/build-cache-1/new-entry"
# Device symbols: 27.1 is newer than 27.0; both are older than the age limit.
touch -t 202101010000 "$H/$DS/iPhone18,2 27.1 (B)"
old "$FAKE/ext-dd"
# A running process holds a file open inside OpenApp-ccc.
hold "$H/$DD/OpenApp-ccc/file"
hold "$FAKE/ext-dd/OpenExt-eee/file"
# A process runs code from one npx entry.
echo "node $H/.npm/_npx/inuse456/node_modules/tool/cli.js" > "$FAKE/procs"
sleep 1

TARGETS="derived-data,dev-caches,npx-cache,gradle-build-cache,device-support"

echo "-- a symlink on the path does not hide an open folder"
ln -s "$H" "$FAKE/homelink"
RUN_HOME="$FAKE/homelink" run_clean --only derived-data,dev-caches --verbose
check "through a symlinked home, the open folder is left alone" grep -q "left alone, a running process has it open: $FAKE/homelink/$DD/OpenApp-ccc" "$OUT/last"
check "through a symlinked home, idle caches are still found" grep -q "would remove .*: $FAKE/homelink/Library/Caches/electron" "$OUT/last"

echo "-- dry run deletes nothing"
check "dry run exits 0" run_clean --only "$TARGETS"
exists "$DD/OldApp-aaa"
exists "Library/Caches/electron"
exists ".npm/_npx/abc123"
exists ".gradle/caches/build-cache-1/old-entry"
exists "$DS/iPhone18,2 27.0 (A)"
check "dry run lists candidates" grep -q "would remove" "$OUT/last"
check "dry run says nothing was deleted" grep -q "nothing was deleted" "$OUT/last"

if [ "$HAVE_JQ" = 1 ]; then
  echo "-- JSON dry run"
  check "--json exits 0" run_clean --only "$TARGETS" --json
  check "--json prints valid JSON" json_ok "$OUT/last"
  check "JSON says dry-run" jqt '.mode == "dry-run" and .tool == "clean" and .schema == 1'
  check "JSON lists OldApp as would_remove" jqt "[.actions[] | select(.action == \"would_remove\" and (.path | endswith(\"OldApp-aaa\")))] | length == 1"
  check "JSON lists the open folder as left alone" jqt "[.left_alone[] | select(.reason | test(\"open\"))] | length >= 1"
  check "JSON total counts the candidates" jqt '.total_kb > 0'
  exists "$DD/OldApp-aaa"
fi

echo "-- --apply without --yes deletes nothing"
run_clean --apply --only "$TARGETS"; rc=$?
check "--apply without --yes stops with exit 2" [ "$rc" = 2 ]
check "it says the user must say yes first" grep -q "only after they say yes" "$OUT/last"
exists "$DD/OldApp-aaa"
exists "Library/Caches/electron"
exists ".npm/_npx/abc123"
run_clean --apply --json --only "$TARGETS"; rc=$?
check "--apply --json without --yes also stops with exit 2" [ "$rc" = 2 ]
exists "$DD/OldApp-aaa"
run_clean --yes --only "$TARGETS"
check "--yes alone is still a dry run" grep -q "mode: dry run" "$OUT/last"
exists "$DD/OldApp-aaa"

echo "-- apply removes only idle, closed, allow-listed caches"
check "apply exits 0" run_clean --apply --yes --only "$TARGETS"
gone "$DD/OldApp-aaa"
exists "$DD/NewApp-bbb"
exists "$DD/OpenApp-ccc/file"
exists "$DD/Link-ddd"
exists "Projects/app/build/file"
gone "Library/Caches/electron"
gone "Library/Caches/thing-updater"
exists "Library/Caches/other-updater/file"
exists "Library/Caches/SomeApp/file"
gone ".cache/node-gyp"
exists ".cache/SomeTool/file"
gone ".npm/_npx/abc123"
exists ".npm/_npx/inuse456/file"
exists "Documents/file"
gone ".gradle/caches/build-cache-1/old-entry"
exists ".gradle/caches/build-cache-1/new-entry"
exists ".gradle/caches/build-cache-1/gc.properties"
gone "$DS/iPhone18,2 27.0 (A)"
exists "$DS/iPhone18,2 27.1 (B)"
exists "$DS/iPad16,1 26.3 (C)"
check "apply reports what it removed" grep -q "removed about" "$OUT/last"

echo "-- a symlinked DerivedData folder"
mv "$H/$DD" "$FAKE/dd-moved" && ln -s "$FAKE/ext-dd" "$H/$DD"
run_clean --apply --yes --only derived-data
check "an open folder inside a symlinked DerivedData is kept" [ -e "$FAKE/ext-dd/OpenExt-eee/file" ]
check "an idle folder inside a symlinked DerivedData is removed" [ ! -e "$FAKE/ext-dd/IdleExt-fff" ]
rm "$H/$DD" && mv "$FAKE/dd-moved" "$H/$DD"

echo "-- without lsof no folder is removed"
mkdir -p "$FAKE/nolsof" && printf '#!/bin/sh\nexit 1\n' > "$FAKE/nolsof/lsof" && chmod +x "$FAKE/nolsof/lsof"
mk "Library/Caches/node-gyp"; old "$H/Library/Caches/node-gyp"
TEST_PATH="$FAKE/nolsof:$TEST_PATH" run_clean --apply --yes --only dev-caches
exists "Library/Caches/node-gyp/file"
check "warns that lsof is missing" grep -q "lsof is missing or failed" "$OUT/last"

echo "-- --skip leaves a target out"
mk ".npm/_npx/skipme"; old "$H/.npm/_npx/skipme"
run_clean --apply --yes --only dev-caches,npx-cache --skip npx-cache
exists ".npm/_npx/skipme/file"
gone "Library/Caches/node-gyp"

echo "-- Gradle outside the home folder is not cleaned"
mkdir -p "$FAKE/outside-gradle/caches/build-cache-1" && echo x > "$FAKE/outside-gradle/caches/build-cache-1/old"; old "$FAKE/outside-gradle"
GRADLE_USER_HOME="$FAKE/outside-gradle" run_clean --apply --yes --only gradle-build-cache
check "an outside GRADLE_USER_HOME is left alone" [ -e "$FAKE/outside-gradle/caches/build-cache-1/old" ]
check "says why" grep -q "GRADLE_USER_HOME is outside the home folder" "$OUT/last"

echo "-- a running Gradle build protects the Gradle cache"
echo x > "$H/.gradle/caches/build-cache-1/old-entry-2"; old "$H/.gradle/caches/build-cache-1/old-entry-2"
echo "/usr/bin/java -cp gradle.jar org.gradle.launcher.daemon.bootstrap.GradleDaemon 9.0" > "$FAKE/procs"
run_clean --apply --yes --only gradle-build-cache
exists ".gradle/caches/build-cache-1/old-entry-2"
check "says Gradle is running" grep -q "Gradle build or daemon is running" "$OUT/last"
: > "$FAKE/procs"
hold "$H/.gradle/caches/build-cache-1/old-entry-2"; sleep 1
run_clean --apply --yes --only gradle-build-cache
exists ".gradle/caches/build-cache-1/old-entry-2"

echo "-- Linux rules"
mk "$DD/LinuxIgnores-eee"
mk ".cache/electron"
mkdir -p "$FAKE/outside/electron" && echo data > "$FAKE/outside/electron/file"
old "$H"; old "$FAKE/outside"
STORAGE_SKILL_OS=Linux XDG_CACHE_HOME="$FAKE/outside" run_clean --apply --yes --only derived-data,dev-caches,device-support
exists "$DD/LinuxIgnores-eee"
gone ".cache/electron"
check "an XDG cache folder outside the home folder is left alone" [ -e "$FAKE/outside/electron/file" ]

echo "-- package manager commands run only with --apply, and only while idle"
mkdir -p "$H/.npm/_cacache/content" && head -c 300000 /dev/zero > "$H/.npm/_cacache/content/blob"
cat > "$SHIMS/npm" <<'EOF'
#!/bin/sh
echo "npm $*" >> "$HOME/../npm.log"
case "$*" in
  "config get cache") echo "$HOME/.npm" ;;
  "cache clean --force") rm -rf "$HOME/.npm/_cacache/content" ;;
esac
EOF
cat > "$SHIMS/go" <<'EOF'
#!/bin/sh
case "$*" in
  "env GOCACHE") echo "$HOME/gocache" ;;
  "clean -cache") echo "go: permission denied" >&2; exit 3 ;;
esac
EOF
chmod +x "$SHIMS/npm" "$SHIMS/go"
mkdir -p "$H/gocache" && echo x > "$H/gocache/f"
run_clean --only npm,go-build
check "dry run does not run the tool's cleanup" not grep -q "cache clean" "$FAKE/npm.log"
check "dry run says what it would run" grep -q "would run: npm cache clean --force" "$OUT/last"
echo "node /usr/lib/node_modules/npm/bin/npm-cli.js install left-pad" > "$FAKE/procs"
run_clean --apply --yes --only npm
check "a busy npm is left alone" not grep -q "cache clean" "$FAKE/npm.log"
check "says npm is busy" grep -q "npm is installing right now" "$OUT/last"
: > "$FAKE/procs"
run_clean --apply --yes --only npm,go-build; rc=$?
check "a failed tool command makes the exit status 1" [ "$rc" = 1 ]
check "apply runs npm cache clean --force" grep -q "npm cache clean --force" "$FAKE/npm.log"
check "apply reports what npm freed" grep -q "ran: npm cache clean --force, freed about" "$OUT/last"
check "a failing tool is reported, not hidden" grep -q "FAILED: go clean -cache did not finish cleanly (exit 3)" "$OUT/last"

echo "-- Docker: local engine only, and only while idle"
cat > "$SHIMS/docker" <<'EOF2'
#!/bin/sh
echo "docker $*" >> "$HOME/../docker.log"
case "$1 $2" in "context inspect") echo "tcp://10.0.0.5:2376" ;; esac
exit 0
EOF2
chmod +x "$SHIMS/docker"
run_clean --apply --yes --only docker
check "a remote Docker context is left alone" grep -q "Docker points at another machine" "$OUT/last"
check "nothing is pruned on a remote engine" not grep -q "prune" "$FAKE/docker.log"
echo "docker buildx build -t app ." > "$FAKE/procs"
DOCKER_HOST=unix:///var/run/docker.sock run_clean --apply --yes --only docker
check "a busy Docker is left alone" grep -q "Docker is building or pulling right now" "$OUT/last"
: > "$FAKE/procs"
DOCKER_HOST=unix:///var/run/docker.sock run_clean --apply --yes --only docker
check "a local idle Docker is pruned" grep -q "docker builder prune -f" "$FAKE/docker.log"
check "only dangling images are pruned" grep -q "docker image prune -f$" "$FAKE/docker.log"

echo "-- simulators: deleting unavailable ones needs --only"
mkdir -p "$H/Library/Developer/CoreSimulator/Devices/11111111-2222-3333-4444-555555555555/data/Library/Caches/com.apple.coresymbolicationd"
old "$H/Library/Developer/CoreSimulator"
cat > "$SHIMS/xcrun" <<'EOF2'
#!/bin/sh
echo "xcrun $*" >> "$HOME/../xcrun.log"
case "$*" in
  "simctl list devices booted") [ -e "$HOME/../xcrun-fail" ] && exit 1; echo "== Devices ==" ;;
  "simctl list devices unavailable") echo "    Old Phone (11111111-2222-3333-4444-555555555555) (Shutdown) (unavailable, runtime profile not found)" ;;
esac
exit 0
EOF2
chmod +x "$SHIMS/xcrun"
run_clean --skip npm,go-build,docker
check "a default run does not offer to delete simulators" not grep -q "simctl-unavailable" "$OUT/last"
run_clean --only simctl-unavailable
check "--only simctl-unavailable lists them" grep -q "would remove .*1 unavailable simulators" "$OUT/last"
check "a dry run never calls simctl delete" not grep -q "simctl delete" "$FAKE/xcrun.log"
run_clean --apply --yes --only simctl-unavailable
check "--apply --only simctl-unavailable deletes them" grep -q "simctl delete unavailable" "$FAKE/xcrun.log"
touch "$FAKE/xcrun-fail"
run_clean --apply --yes --only sim-caches
check "if simctl cannot list booted simulators, simulator caches are left alone" grep -q "cannot tell which simulators are booted" "$OUT/last"
check "the per-simulator cache is kept too" [ -e "$H/Library/Developer/CoreSimulator/Devices/11111111-2222-3333-4444-555555555555/data/Library/Caches/com.apple.coresymbolicationd" ]
rm -f "$FAKE/xcrun-fail" "$SHIMS/xcrun"

echo "-- the test process list needs test mode"
run_clean --only npx-cache
check "test mode is announced" grep -q "test mode: the process list comes from" "$OUT/last"
env HOME="$H" TMPDIR="$FAKE/tmp" PATH="$TEST_PATH" STORAGE_SKILL_PROCS="$FAKE/procs" "$TEST_BASH" "$CLEAN" --only npx-cache > "$OUT/last" 2>&1
check "without STORAGE_SKILL_TEST the file is ignored" not grep -q "test mode" "$OUT/last"

echo "-- refusals"
cat > "$FAKE/nolsof/id" <<'EOF2'
#!/bin/sh
[ "$1" = -u ] && { echo 0; exit 0; }
exec /usr/bin/id "$@"
EOF2
chmod +x "$FAKE/nolsof/id"
TEST_PATH="$FAKE/nolsof:$TEST_PATH" run_clean --only npx-cache; check "refuses to run as root" [ $? = 2 ]
check "says why" grep -q "do not run this as root" "$OUT/last"
env -u HOME PATH="$TEST_PATH" "$TEST_BASH" "$CLEAN" >/dev/null 2>&1; check "an unset HOME exits 2" [ $? = 2 ]

echo "-- bad input is rejected"
run_clean --only nope; check "unknown target" [ $? = 2 ]
run_clean --idle-hours 0; check "idle-hours 0" [ $? = 2 ]
run_clean --idle-hours x; check "idle-hours not a number" [ $? = 2 ]
run_clean --bogus; check "unknown option" [ $? = 2 ]
# shellcheck source=../skills/storage/scripts/lib.sh
. "$SCRIPTS/lib.sh"
with_timeout 10 env HOME="$H" TMPDIR="$FAKE/tmp" "$TEST_BASH" "$CLEAN" --only >/dev/null 2>&1
check "a missing value fails at once instead of looping" [ $? = 2 ]
env HOME="relative" "$TEST_BASH" "$CLEAN" >/dev/null 2>&1; check "relative HOME" [ $? = 2 ]
run_clean --list; check "--list prints the targets" grep -q "^gradle-build-cache" "$OUT/last"
run_clean --version; check "--version prints a version" grep -q "clean.sh [0-9]" "$OUT/last"

echo "-- only one cleanup at a time"
sleep 60 & HOLDERS="$HOLDERS $!"
mkdir -p "$FAKE/tmp/storage-skill-clean-$(id -u).lock" && echo "$!" > "$FAKE/tmp/storage-skill-clean-$(id -u).lock/pid"
run_clean --apply --yes --only npx-cache; check "a second --apply run stops with exit 3" [ $? = 3 ]
run_clean --only npx-cache; check "a dry run does not need the lock" [ $? = 0 ]
echo 999999 > "$FAKE/tmp/storage-skill-clean-$(id -u).lock/pid"
run_clean --apply --yes --only npx-cache; check "a stale lock is replaced" [ $? = 0 ]
check "the lock is released afterwards" [ ! -e "$FAKE/tmp/storage-skill-clean-$(id -u).lock" ]

finish
