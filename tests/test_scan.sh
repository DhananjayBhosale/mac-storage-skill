#!/usr/bin/env bash
# Tests for skills/storage/scripts/scan.sh: it is read-only, its JSON is valid,
# and it reports git worktrees with the right state.

# shellcheck source=helpers.sh
. "$(dirname "$0")/helpers.sh"

mk "Library/Caches/SomeApp"
mk ".cache/uv"
mk ".gradle/caches/modules-2"
mk ".gradle/wrapper/dists/gradle-9.0-bin"
mk ".android/avd/Pixel.avd"
printf 'path=%s\n' "$H/.android/avd/Pixel.avd" > "$H/.android/avd/Pixel.ini"
echo "image.sysdir.1=system-images/android-36/google_apis/arm64-v8a/" > "$H/.android/avd/Pixel.avd/config.ini"
head -c 40000 /dev/zero > "$H/.android/avd/Pixel.avd/userdata.img"
printf 'path=%s\n' "$H/.android/avd/Gone.avd" > "$H/.android/avd/Gone.ini"
mk "Android/Sdk/system-images/android-36/google_apis/arm64-v8a"
mk "Android/Sdk/system-images/android-35/default/x86_64"
# ANDROID_HOME points both the macOS and the Linux rules at the same SDK.
export ANDROID_HOME="$H/Android/Sdk"

# A repository with a main checkout and one worktree.
git_q() { git -c user.name=test -c user.email=test@example.com -c init.defaultBranch=main "$@" >/dev/null 2>&1; }
HAVE_GIT=0; command -v git >/dev/null 2>&1 && HAVE_GIT=1
if [ "$HAVE_GIT" = 1 ]; then
  mkdir -p "$H/Projects/app"
  (
    cd "$H/Projects/app" || exit 1
    git_q init
    echo build/ > .gitignore; echo hi > README; git_q add -A; git_q commit -m one
    mkdir -p build && head -c 50000 /dev/zero > build/out.bin
    git_q worktree add -b feature "$H/Projects/app-feature"
    cd "$H/Projects/app-feature" && echo more > extra && git_q add extra && git_q commit -m two && echo wip > untracked
  )
fi

# A fingerprint of every file, its size and its time, to prove nothing changed.
fingerprint() { find "$H" -exec ls -ldT {} + 2>/dev/null || find "$H" -exec ls -ld --time-style=full-iso {} +; }
fingerprint > "$FAKE/before"

for os in Linux Darwin; do
  echo "-- text scan ($os)"
  STORAGE_SKILL_OS=$os run_scan --roots "$H/Projects"; rc=$?
  check "exits 0" [ "$rc" = 0 ]
  check "says nothing was changed" grep -q "scan finished. Nothing was changed." "$OUT/last"
  check "prints free space" grep -q "^free_kb=[0-9]" "$OUT/last"
  check "lists the Gradle caches" grep -q "Gradle caches" "$OUT/last"
  check "finds the dead emulator registration" grep -q "dead.*Gone" "$OUT/last"

  [ "$HAVE_JQ" = 1 ] || continue
  echo "-- JSON scan ($os)"
  STORAGE_SKILL_OS=$os run_scan --roots "$H/Projects" --json; rc=$?
  check "exits 0" [ "$rc" = 0 ]
  check "prints valid JSON" json_ok "$OUT/last"
  check "JSON names the tool and OS" jqt ".tool == \"scan\" and .schema == 1 and .os == \"$os\""
  check "JSON has free space" jqt '.free_kb > 0 and .disk_kb >= .free_kb'
  check "JSON lists the uv cache" jqt '[.consumers[] | select(.label == "uv cache")] | length == 1'
  check "JSON lists the emulator as stopped" jqt '[.emulators[] | select(.name == "Pixel" and .state == "stopped" and .kb > 8)] | length == 1'
  check "JSON marks system images used and unused" jqt '([.system_images[] | select(.used)] | length) == 1 and ([.system_images[] | select(.used | not)] | length) == 1'
  if [ "$HAVE_GIT" = 1 ]; then
    check "JSON lists both worktrees" jqt '.worktrees | length == 2'
    check "JSON: main checkout is merged, with build output" jqt "[.worktrees[] | select(.path == \"$H/Projects/app\" and .merged == \"merged\" and .build_kb > 0 and .dirty == 0)] | length == 1"
    check "JSON: worktree is unmerged, dirty and active" jqt "[.worktrees[] | select(.path == \"$H/Projects/app-feature\" and .merged == \"unmerged\" and .dirty == 1 and .active)] | length == 1"
  fi
  if [ "$os" = Linux ]; then
    check "JSON on Linux has no macOS cache folder" jqt '[.consumers[] | select(.label == "User caches (macOS)")] | length == 0'
  fi
done

echo "-- the scan is read-only"
fingerprint > "$FAKE/after"
check "no file in the home folder changed" cmp -s "$FAKE/before" "$FAKE/after"

echo "-- --no-worktrees skips git"
STORAGE_SKILL_OS=Linux run_scan --roots "$H/Projects" --no-worktrees
check "no repository section" not grep -q "^repository:" "$OUT/last"

echo "-- bad input is rejected"
run_scan --top 0; check "--top 0" [ $? = 2 ]
run_scan --idle-hours x; check "--idle-hours not a number" [ $? = 2 ]
run_scan --bogus; check "unknown option" [ $? = 2 ]
# shellcheck source=../skills/storage/scripts/lib.sh
. "$SCRIPTS/lib.sh"
with_timeout 10 env HOME="$H" "$TEST_BASH" "$SCAN" --roots >/dev/null 2>&1
check "a missing value fails at once instead of looping" [ $? = 2 ]

finish
