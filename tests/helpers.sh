# shellcheck shell=bash disable=SC2034 # the variables set here are used by the test files
# helpers.sh - shared setup for the tests. Each test file sources it.
# Every test works in a throwaway home folder, so no real data is touched.

set -u

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
SCRIPTS="$REPO/skills/storage/scripts"
CLEAN="$SCRIPTS/clean.sh"
SCAN="$SCRIPTS/scan.sh"
# TEST_BASH runs the scripts with a chosen bash, for example /bin/bash 3.2 on macOS.
TEST_BASH=${TEST_BASH:-bash}

FAKE=$(mktemp -d "${TMPDIR:-/tmp}/storage-test.XXXXXX") || exit 1
FAKE=$(cd "$FAKE" && pwd -P)
mkdir -p "$FAKE/my home" "$FAKE/tmp" "$FAKE/shims" "$FAKE/out"
# The home folder name has a space, so every test also checks quoting.
H="$FAKE/my home"
SHIMS="$FAKE/shims"
OUT="$FAKE/out"
# A short PATH keeps real tools (brew, npm, docker...) out of the tests.
TEST_PATH="$SHIMS:/usr/bin:/bin:/usr/sbin:/sbin"
printf '' > "$FAKE/procs"

HOLDERS=""
cleanup_test() {
  for pid in $HOLDERS; do kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; done
  rm -rf "$FAKE"
}
trap cleanup_test EXIT

FAILS=0
PASSES=0
ok() { PASSES=$((PASSES + 1)); printf 'ok    %s\n' "$1"; }
bad() { FAILS=$((FAILS + 1)); printf 'FAIL  %s\n' "$1"; }
# check DESCRIPTION COMMAND... - pass when the command succeeds.
check() { _d=$1; shift; if "$@"; then ok "$_d"; else bad "$_d"; fi; }
# not COMMAND... - succeed when the command fails.
not() { ! "$@"; }
exists() { if [ -e "$H/$1" ] || [ -L "$H/$1" ]; then ok "kept: $1"; else bad "should be kept: $1"; fi; }
gone() { if [ ! -e "$H/$1" ] && [ ! -L "$H/$1" ]; then ok "removed: $1"; else bad "should be removed: $1"; fi; }
mk() { mkdir -p "$H/$1" && echo data > "$H/$1/file"; }
# old PATH - make PATH and everything in it look untouched since 2020.
old() { find "$1" -exec touch -h -t 202001010000 {} + 2>/dev/null; }
# hold PATH - keep a file open in a background process, like a running tool.
hold() { tail -f "$1" >/dev/null 2>&1 & HOLDERS="$HOLDERS $!"; }

# run_clean ARGS... - run clean.sh against the fake home. Output goes to $OUT/last.
# RUN_HOME overrides the home folder for one run (for example a symlink to it).
run_clean() {
  env HOME="${RUN_HOME:-$H}" TMPDIR="$FAKE/tmp" XDG_RUNTIME_DIR="$FAKE/tmp" PATH="$TEST_PATH" \
    STORAGE_SKILL_TEST=1 STORAGE_SKILL_PROCS="$FAKE/procs" \
    "$TEST_BASH" "$CLEAN" "$@" > "$OUT/last" 2>&1
}
run_scan() {
  env HOME="$H" TMPDIR="$FAKE/tmp" PATH="$TEST_PATH" "$TEST_BASH" "$SCAN" "$@" > "$OUT/last" 2>"$OUT/last.err"
}

# json_ok FILE - true when FILE holds valid JSON.
HAVE_JQ=0; command -v jq >/dev/null 2>&1 && HAVE_JQ=1
json_ok() { jq -e . "$1" >/dev/null 2>&1; }
# jqt FILTER - run a jq test against the last output; true when it prints true.
jqt() { [ "$(jq -r "$1" "$OUT/last" 2>/dev/null)" = true ]; }

finish() {
  echo
  if [ "$FAILS" = 0 ]; then
    echo "$(basename "$0"): all $PASSES checks passed"
  else
    echo "$(basename "$0"): $FAILS of $((PASSES + FAILS)) checks failed"
    echo "--- last output:"; cat "$OUT/last" 2>/dev/null
    exit 1
  fi
}
