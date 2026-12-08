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
mk "Library/Caches/thing-updater"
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

old "$H"
# Things that must look recent.
touch "$H/$DD/NewApp-bbb/file"
echo x > "$H/.gradle/caches/build-cache-1/new-entry"
# Device symbols: 27.1 is newer than 27.0; both are older than the age limit.
touch -t 202101010000 "$H/$DS/iPhone18,2 27.1 (B)"
# A running process holds a file open inside OpenApp-ccc.
hold "$H/$DD/OpenApp-ccc/file"
# A process runs code from one npx entry.
echo "node $H/.npm/_npx/inuse456/node_modules/tool/cli.js" > "$FAKE/procs"
sleep 1

TARGETS="derived-data,dev-caches,npx-cache,gradle-build-cache,device-support"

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

echo "-- apply removes only idle, closed, allow-listed caches"
check "apply exits 0" run_clean --apply --only "$TARGETS"
gone "$DD/OldApp-aaa"
exists "$DD/NewApp-bbb"
exists "$DD/OpenApp-ccc/file"
exists "$DD/Link-ddd"
exists "Projects/app/build/file"
gone "Library/Caches/electron"
gone "Library/Caches/thing-updater"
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

echo "-- a running Gradle build protects the Gradle cache"
echo x > "$H/.gradle/caches/build-cache-1/old-entry-2"; old "$H/.gradle/caches/build-cache-1/old-entry-2"
echo "/usr/bin/java -cp gradle.jar org.gradle.launcher.daemon.bootstrap.GradleDaemon 9.0" > "$FAKE/procs"
run_clean --apply --only gradle-build-cache
exists ".gradle/caches/build-cache-1/old-entry-2"
check "says Gradle is running" grep -q "Gradle build or daemon is running" "$OUT/last"
: > "$FAKE/procs"
hold "$H/.gradle/caches/build-cache-1/old-entry-2"; sleep 1
run_clean --apply --only gradle-build-cache
exists ".gradle/caches/build-cache-1/old-entry-2"

echo "-- Linux rules"
mk "$DD/LinuxIgnores-eee"
mk ".cache/electron"
mkdir -p "$FAKE/outside/electron" && echo data > "$FAKE/outside/electron/file"
old "$H"; old "$FAKE/outside"
STORAGE_SKILL_OS=Linux XDG_CACHE_HOME="$FAKE/outside" run_clean --apply --only derived-data,dev-caches,device-support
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
run_clean --apply --only npm
check "a busy npm is left alone" not grep -q "cache clean" "$FAKE/npm.log"
check "says npm is busy" grep -q "npm is installing right now" "$OUT/last"
: > "$FAKE/procs"
run_clean --apply --only npm,go-build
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
run_clean --apply --only docker
check "a remote Docker context is left alone" grep -q "Docker points at another machine" "$OUT/last"
check "nothing is pruned on a remote engine" not grep -q "prune" "$FAKE/docker.log"
echo "docker buildx build -t app ." > "$FAKE/procs"
DOCKER_HOST=unix:///var/run/docker.sock run_clean --apply --only docker
check "a busy Docker is left alone" grep -q "Docker is building or pulling right now" "$OUT/last"
: > "$FAKE/procs"
DOCKER_HOST=unix:///var/run/docker.sock run_clean --apply --only docker
check "a local idle Docker is pruned" grep -q "docker builder prune -f" "$FAKE/docker.log"
check "only dangling images are pruned" grep -q "docker image prune -f$" "$FAKE/docker.log"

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
run_clean --apply --only npx-cache; check "a second --apply run stops with exit 3" [ $? = 3 ]
run_clean --only npx-cache; check "a dry run does not need the lock" [ $? = 0 ]
echo 999999 > "$FAKE/tmp/storage-skill-clean-$(id -u).lock/pid"
run_clean --apply --only npx-cache; check "a stale lock is replaced" [ $? = 0 ]
check "the lock is released afterwards" [ ! -e "$FAKE/tmp/storage-skill-clean-$(id -u).lock" ]

finish
