#!/usr/bin/env bash
# Safety tests for skills/storage/scripts/clean.sh.
# They run the script against a throwaway home folder, so no real data is touched.
# Usage: tests/test_clean.sh

set -u

REPO=$(cd "$(dirname "$0")/.." && pwd -P)
CLEAN="$REPO/skills/storage/scripts/clean.sh"
FAKE=$(mktemp -d "${TMPDIR:-/tmp}/storage-test.XXXXXX") || exit 1
FAKE=$(cd "$FAKE" && pwd -P)
HOLDER_PID=""
trap '[ -n "$HOLDER_PID" ] && { kill "$HOLDER_PID"; wait "$HOLDER_PID"; } 2>/dev/null; rm -rf "$FAKE"' EXIT

fails=0
ok() { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fails=$((fails + 1)); }
exists() { if [ -e "$FAKE/$1" ]; then ok "kept: $1"; else bad "should be kept: $1"; fi; }
gone() { if [ ! -e "$FAKE/$1" ]; then ok "removed: $1"; else bad "should be removed: $1"; fi; }
old() { find "$1" -exec touch -h -t 202001010000 {} + 2>/dev/null; }

DD="Library/Developer/Xcode/DerivedData"
DS="Library/Developer/Xcode/iOS DeviceSupport"
mk() { mkdir -p "$FAKE/$1" && echo data > "$FAKE/$1/file"; }

mk "$DD/OldApp-aaa"
mk "$DD/NewApp-bbb"
mk "$DD/OpenApp-ccc"
mk "Library/Caches/electron"
mk "Library/Caches/SomeApp"
mk "Library/Caches/thing-updater"
mk ".npm/_npx/abc123"
mk "Documents"
mk "Projects/app/build"
mk ".gradle/caches/build-cache-1"
echo x > "$FAKE/.gradle/caches/build-cache-1/old-entry"
echo x > "$FAKE/.gradle/caches/build-cache-1/gc.properties"
mk "$DS/iPhone18,2 27.0 (A)"
mk "$DS/iPhone18,2 27.1 (B)"
mk "$DS/iPad16,1 26.3 (C)"
ln -s "$FAKE/Projects/app" "$FAKE/$DD/Link-ddd"

old "$FAKE"
# Things that must look recent.
touch "$FAKE/$DD/NewApp-bbb/file"
echo x > "$FAKE/.gradle/caches/build-cache-1/new-entry"
# Device symbols: 27.1 is newer than 27.0, both older than the age limit.
touch -t 202101010000 "$FAKE/$DS/iPhone18,2 27.1 (B)"
# A running process holds a file open inside OpenApp-ccc.
tail -f "$FAKE/$DD/OpenApp-ccc/file" >/dev/null 2>&1 &
HOLDER_PID=$!
sleep 1

TARGETS="derived-data,dev-caches,npx-cache,gradle-build-cache,device-support"

echo "-- dry run deletes nothing"
HOME="$FAKE" "$CLEAN" --only "$TARGETS" > "$FAKE/dry.out" 2>&1 || bad "dry run exit code"
exists "$DD/OldApp-aaa"
exists "Library/Caches/electron"
exists ".npm/_npx/abc123"
exists ".gradle/caches/build-cache-1/old-entry"
exists "$DS/iPhone18,2 27.0 (A)"
if grep -q "would remove" "$FAKE/dry.out"; then ok "dry run lists candidates"; else bad "dry run lists candidates"; fi

echo "-- apply removes only idle, closed, allow-listed caches"
HOME="$FAKE" "$CLEAN" --apply --only "$TARGETS" > "$FAKE/apply.out" 2>&1 || bad "apply exit code"
gone "$DD/OldApp-aaa"
exists "$DD/NewApp-bbb"
exists "$DD/OpenApp-ccc/file"
exists "$DD/Link-ddd"
exists "Projects/app/build/file"
gone "Library/Caches/electron"
gone "Library/Caches/thing-updater"
exists "Library/Caches/SomeApp/file"
gone ".npm/_npx/abc123"
exists "Documents/file"
gone ".gradle/caches/build-cache-1/old-entry"
exists ".gradle/caches/build-cache-1/new-entry"
exists ".gradle/caches/build-cache-1/gc.properties"
gone "$DS/iPhone18,2 27.0 (A)"
exists "$DS/iPhone18,2 27.1 (B)"
exists "$DS/iPad16,1 26.3 (C)"

echo "-- bad input is rejected"
HOME="$FAKE" "$CLEAN" --only nope >/dev/null 2>&1; [ $? = 2 ] && ok "unknown target" || bad "unknown target"
HOME="$FAKE" "$CLEAN" --idle-hours 0 >/dev/null 2>&1; [ $? = 2 ] && ok "idle-hours 0" || bad "idle-hours 0"
HOME="relative" "$CLEAN" >/dev/null 2>&1; [ $? = 2 ] && ok "relative HOME" || bad "relative HOME"

echo
if [ "$fails" = 0 ]; then echo "all tests passed"; else echo "$fails test(s) failed"; cat "$FAKE/apply.out"; exit 1; fi
