#!/usr/bin/env bash
# clean.sh - clear shared developer caches that rebuild on their own.
# DRY RUN BY DEFAULT: without --apply --yes it only prints what it would remove.
#
# Usage: clean.sh [--apply --yes] [--only a,b] [--skip a,b] [--idle-hours H]
#                 [--json] [--verbose] [--list] [--version]
#
#   --apply --yes   Really delete. --apply refuses without --yes: pass --yes only
#                   after the user has seen the dry run and said yes.
#   --only a,b      Run only these targets (see --list).
#   --skip a,b      Run every target except these.
#   --idle-hours H  Leave anything written in the last H hours (default 8, minimum 1).
#   --json          Print one JSON object instead of text.
#   --verbose       Print every item left alone, not only a count per reason.
#   --list          Print the targets and exit.
#
# It never touches anything outside a short fixed list of cache folders (see
# allowed_path in lib.sh, plus Gradle build-cache entries), anything a running
# process has open, anything written in the last --idle-hours, symbolic links,
# projects, simulators, emulators, archives, the Trash or documents.
# simctl-unavailable (deletes simulators that cannot boot) runs only when named
# in --only. Exit status: 0 done, 1 something failed or was refused, 2 bad
# usage, 3 another cleanup is running.

set -u

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd -P)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

APPLY=0
YES=0
IDLE_HOURS=8
ONLY=""
SKIP=""
VERBOSE=0
JSON=0
DEVICE_SUPPORT_DAYS=30
GRADLE_CACHE_DAYS=2
CMD_TIMEOUT=600

TARGETS="simctl-unavailable derived-data sim-caches device-support gradle-build-cache dev-caches npx-cache brew npm pnpm yarn bun pip uv cocoapods go-build docker"

list_targets() {
  cat <<'EOF'
simctl-unavailable  (macOS, only with --only) Delete simulators whose runtime is missing, with their apps and data
derived-data        (macOS) Xcode DerivedData folders nothing has written to recently
sim-caches          (macOS) Simulator dyld and symbol caches, only while no simulator is booted
device-support      (macOS) Old device debug symbols; keeps the newest copy per device model
gradle-build-cache  Gradle build-cache entries 2 days old or more, only inside the home folder
dev-caches          Electron, node-gyp, pnpm and TypeScript caches; on macOS also SwiftPM, Xcode and app-update downloads
npx-cache           Packages in the npm one-off run cache that no running process uses
brew                brew cleanup -s
npm                 npm cache clean --force
pnpm                pnpm store prune
yarn                yarn cache clean (Yarn 1 global cache)
bun                 bun pm cache rm
pip                 pip cache purge
uv                  uv cache clean (uv cache prune while uv is in use)
cocoapods           pod cache clean --all
go-build            go clean -cache
docker              docker builder prune -f and docker image prune -f (build cache and dangling images only)
EOF
}

need_arg() { [ $# -ge 2 ] && [ -n "$2" ] || { echo "clean.sh: $1 needs a value" >&2; exit 2; }; }
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) APPLY=1; shift ;;
    --yes) YES=1; shift ;;
    --only) need_arg "$@"; ONLY=$2; shift 2 ;;
    --skip) need_arg "$@"; SKIP=$2; shift 2 ;;
    --idle-hours) need_arg "$@"; IDLE_HOURS=$2; shift 2 ;;
    --json) JSON=1; shift ;;
    --verbose) VERBOSE=1; shift ;;
    --list) list_targets; exit 0 ;;
    --version) echo "storage-skill clean.sh $STORAGE_SKILL_VERSION"; exit 0 ;;
    -h|--help) sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "clean.sh: unknown option: $1" >&2; exit 2 ;;
  esac
done

is_uint "$IDLE_HOURS" || { echo "clean.sh: --idle-hours needs a whole number" >&2; exit 2; }
[ "$IDLE_HOURS" -ge 1 ] || { echo "clean.sh: --idle-hours must be at least 1" >&2; exit 2; }
IDLE_MIN=$((IDLE_HOURS * 60))

if [ "$APPLY" = 1 ] && [ "$YES" = 0 ]; then
  echo "clean.sh: --apply needs --yes. Run the dry run first, show it to the user, and add --yes only after they say yes." >&2
  exit 2
fi

case "${HOME:-}" in /?*) ;; *) echo "clean.sh: HOME is not set to an absolute path" >&2; exit 2 ;; esac
HOME=${HOME%/}
[ "$(id -u)" = 0 ] && { echo "clean.sh: do not run this as root" >&2; exit 2; }

old_ifs=$IFS; IFS=,
for t in $ONLY $SKIP; do
  case " $TARGETS " in *" $t "*) ;; *) echo "clean.sh: unknown target: $t (see --list)" >&2; exit 2 ;; esac
done
IFS=$old_ifs

set_paths

# Targets that run only when --only names them, because what they delete does not rebuild.
OPT_IN_TARGETS="simctl-unavailable"
wanted() {
  case ",$SKIP," in *",$1,"*) return 1 ;; esac
  if [ -z "$ONLY" ]; then
    case " $OPT_IN_TARGETS " in *" $1 "*) return 1 ;; esac
    return 0
  fi
  case ",$ONLY," in *",$1,"*) return 0 ;; esac
  return 1
}

WORK=$(mktemp -d "${TMPDIR:-/tmp}/storage-clean.XXXXXX") || exit 1
OPEN_FILES="$WORK/open-files"
TOTAL="$WORK/total"; : > "$TOTAL"
ACTIONS="$WORK/actions"; : > "$ACTIONS"
SKIPS="$WORK/skips"; : > "$SKIPS"
PROCS="$WORK/procs"
# Tests only: STORAGE_SKILL_PROCS names a file that stands in for the process
# list. It is honoured only together with STORAGE_SKILL_TEST=1, and announced.
PROCS_NOTE=""
if [ "${STORAGE_SKILL_TEST:-}" = 1 ] && [ -n "${STORAGE_SKILL_PROCS:-}" ]; then
  cp "$STORAGE_SKILL_PROCS" "$PROCS"; PROCS_NOTE="test mode: the process list comes from $STORAGE_SKILL_PROCS"
else
  ps -Ao command= > "$PROCS" 2>/dev/null
fi
LOCK_DIR=$(abs_or "${XDG_RUNTIME_DIR:-}" "${TMPDIR:-/tmp}")
LOCK="${LOCK_DIR%/}/storage-skill-clean-$(id -u).lock"
HAVE_LOCK=0
# shellcheck disable=SC2329 # called by the EXIT trap
cleanup() {
  rm -rf "$WORK"
  if [ "$HAVE_LOCK" = 1 ]; then rm -rf "$LOCK"; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

if [ "$APPLY" = 1 ]; then
  if ! mkdir "$LOCK" 2>/dev/null; then
    other=$(cat "$LOCK/pid" 2>/dev/null)
    if [ -n "$other" ] && kill -0 "$other" 2>/dev/null; then
      echo "clean.sh: another cleanup is already running (pid $other). Not starting a second one." >&2
      exit 3
    fi
    # Stale lock: move it aside (atomic), then take a new one. Two runs that
    # both found the same stale lock are caught by the pid check below.
    mv "$LOCK" "$LOCK.stale.$$" 2>/dev/null && rm -rf "$LOCK.stale.$$"
    mkdir "$LOCK" 2>/dev/null || { echo "clean.sh: another cleanup took the lock $LOCK" >&2; exit 3; }
  fi
  echo $$ > "$LOCK/pid"
  sleep 1
  [ "$(cat "$LOCK/pid" 2>/dev/null)" = "$$" ] || { echo "clean.sh: another cleanup took the lock $LOCK" >&2; exit 3; }
  HAVE_LOCK=1
fi

TARGET=""
out() { [ "$JSON" = 1 ] || printf '%s\n' "$*"; }
# record ACTION KB PATH DETAIL - log one action and print it.
#   ACTION: removed would_remove ran would_run skipped failed refused
record() {
  _a=$1 _kb=${2:-} _path=${3:-} _detail=${4:-}
  printf '%s\t%s\t%s\t%s\t%s\n' "$TARGET" "$_a" "$_kb" "$(clean_field "$_path")" "$(clean_field "$_detail")" >> "$ACTIONS"
  case "$_a" in removed|would_remove|ran) echo "${_kb:-0}" >> "$TOTAL" ;; esac
  case "$_a" in
    removed) out "[$TARGET] removed $(hr "$_kb"): $_path${_detail:+ ($_detail)}" ;;
    would_remove) out "[$TARGET] would remove $(hr "$_kb"): $_path${_detail:+ ($_detail)}" ;;
    ran) out "[$TARGET] ran: $_detail, freed about $(hr "$_kb")" ;;
    would_run) out "[$TARGET] would run: $_detail${_kb:+ (cache is $(hr "$_kb"): $_path)}" ;;
    skipped) out "[$TARGET] skipped: $_detail" ;;
    failed) out "[$TARGET] FAILED: $_detail${_path:+: $_path}" ;;
    refused) out "[$TARGET] REFUSED, not a known cache location: $_path" ;;
  esac
}
# skip REASON PATH - count one item left alone; print it only with --verbose.
skip() {
  printf '%s\t%s\t%s\n' "$TARGET" "$1" "$(clean_field "$2")" >> "$SKIPS"
  [ "$VERBOSE" = 1 ] && out "[$TARGET] left alone, $1: $2"
  return 0
}
proc_running() { grep -E -- "$1" "$PROCS" | grep -v -E 'grep|clean\.sh' >/dev/null; }

# open_check - true when the open-file snapshot works. The snapshot lists every
# file, folder and working directory the user's processes hold open. lsof is slow
# on a busy machine, so it is taken once, on first use, and kept in a file.
open_check() {
  if [ ! -f "$WORK/open-state" ]; then
    if have lsof && lsof -u "$(id -u)" -Fn 2>/dev/null | sed -n 's/^n\//\//p' > "$OPEN_FILES" && [ -s "$OPEN_FILES" ]; then
      echo 1 > "$WORK/open-state"
    else
      echo 0 > "$WORK/open-state"
    fi
  fi
  [ "$(cat "$WORK/open-state")" = 1 ]
}
# is_open PATH - true when a process holds PATH or anything inside it open. lsof
# prints physical paths, so a symlinked parent folder (or home) is resolved too.
is_open() {
  _o=${1%/}
  if grep -qF -- "$_o/" "$OPEN_FILES" || grep -qxF -- "$_o" "$OPEN_FILES"; then return 0; fi
  _r=$(phys "$_o") || return 0   # cannot resolve: treat as open
  [ "$_r" != "$_o" ] || return 1
  grep -qF -- "$_r/" "$OPEN_FILES" || grep -qxF -- "$_r" "$OPEN_FILES"
}
recently_written() { [ -n "$(find "$1" -mmin -"$IDLE_MIN" -print -quit 2>/dev/null)" ]; }

# remove_path PATH [DETAIL] - delete one cache item if every guard passes.
remove_path() {
  p=${1%/}
  [ -e "$p" ] || [ -L "$p" ] || return 0
  if ! allowed_path "$p"; then record refused "" "$p"; return 1; fi
  if [ -L "$p" ]; then skip "symbolic link" "$p"; return 0; fi
  if ! open_check; then skip "cannot check open files (lsof is missing)" "$p"; return 0; fi
  if is_open "$p"; then skip "a running process has it open" "$p"; return 0; fi
  if recently_written "$p"; then skip "written in the last ${IDLE_HOURS}h" "$p"; return 0; fi
  kb=$(size_kb "$p"); kb=${kb:-0}
  if [ "$APPLY" = 1 ]; then
    if rm -rf -- "$p" 2>/dev/null && [ ! -e "$p" ]; then
      record removed "$kb" "$p" "${2:-}"
    else
      record failed "" "$p" "could not fully remove"
    fi
  else
    record would_remove "$kb" "$p" "${2:-}"
  fi
}

# run_cmd DESCRIPTION CACHE_DIR-or-"" COMMAND... - run a tool's own cleanup command.
run_cmd() {
  desc=$1; cache_dir=$2; shift 2
  before=""; [ -n "$cache_dir" ] && [ -d "$cache_dir" ] && before=$(size_kb "$cache_dir")
  # Nothing to gain from an empty cache.
  [ "$before" = 0 ] && return 0
  if [ "$APPLY" != 1 ]; then
    record would_run "$before" "$cache_dir" "$desc"
    return 0
  fi
  free_before=$(free_kb)
  # Run from a neutral folder so no project's own settings change what the tool cleans.
  ( cd "$WORK" || exit 1; with_timeout "$CMD_TIMEOUT" "$@" ) > "$WORK/cmd.out" 2>&1; rc=$?
  if [ "$rc" != 0 ]; then
    record failed "" "" "$desc did not finish cleanly (exit $rc): $(tail -n 1 "$WORK/cmd.out" | cut -c1-200)"
    return 0
  fi
  if [ -n "$before" ]; then
    after=$(size_kb "$cache_dir"); after=${after:-0}
    freed=$((before - after))
  else
    freed=$(( $(free_kb) - free_before ))
  fi
  [ "$freed" -lt 0 ] && freed=0
  record ran "$freed" "$cache_dir" "$desc"
}

FREE_START=$(free_kb)
if [ "$APPLY" = 1 ]; then out "mode: APPLY (deleting)"; else out "mode: dry run (nothing is deleted; pass --apply --yes to delete)"; fi
out "free before: $(hr "$FREE_START")   idle guard: ${IDLE_HOURS}h"
out ""

UUID_RE='[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}'
BOOTED=""
BOOT_QUERY=0
if [ "$IS_MAC" = 1 ] && have xcrun; then
  if booted_out=$(xcrun simctl list devices booted 2>/dev/null); then
    BOOT_QUERY=1; BOOTED=$(printf '%s\n' "$booted_out" | grep -oE "$UUID_RE")
  fi
fi

# ------------------------------------------------------------ Apple targets
TARGET=simctl-unavailable
if wanted "$TARGET" && [ "$IS_MAC" = 1 ] && have xcrun && [ -d "$SIM_DEVICES" ]; then
  udids=$(xcrun simctl list devices unavailable 2>/dev/null | grep -oE "$UUID_RE")
  if [ -n "$udids" ]; then
    kb=0; for u in $udids; do k=$(size_kb "$SIM_DEVICES/$u"); kb=$((kb + ${k:-0})); done
    count=$(printf '%s\n' "$udids" | wc -l | tr -d ' ')
    if [ "$APPLY" = 1 ]; then
      if xcrun simctl delete unavailable >/dev/null 2>&1; then
        record removed "$kb" "$SIM_DEVICES" "$count unavailable simulators"
      else
        record failed "" "" "xcrun simctl delete unavailable"
      fi
    else
      record would_remove "$kb" "$SIM_DEVICES" "$count unavailable simulators"
    fi
  fi
fi

TARGET=derived-data
if wanted "$TARGET" && [ "$IS_MAC" = 1 ] && [ -d "$XCODE/DerivedData" ]; then
  for d in "$XCODE/DerivedData"/*/; do
    [ -d "$d" ] && remove_path "$d"
  done
fi

TARGET=sim-caches
if wanted "$TARGET" && [ "$IS_MAC" = 1 ] && have xcrun && [ "$BOOT_QUERY" != 1 ]; then
  record skipped "" "$SIM_CACHES" "cannot tell which simulators are booted (xcrun simctl failed)"
elif wanted "$TARGET" && [ "$IS_MAC" = 1 ] && have xcrun; then
  if [ -z "$BOOTED" ]; then
    for d in "$SIM_CACHES"/*/; do
      [ -d "$d" ] && remove_path "$d"
    done
  else
    record skipped "" "$SIM_CACHES" "shared simulator caches, a simulator is booted"
  fi
  for dev in "$SIM_DEVICES"/*/; do
    [ -d "$dev" ] || continue
    u=$(basename "$dev")
    grep -qxF -- "$u" <<< "$BOOTED" && continue
    c="${dev}data/Library/Caches/com.apple.coresymbolicationd"
    [ -d "$c" ] && remove_path "$c"
  done
fi

TARGET=device-support
if wanted "$TARGET" && [ "$IS_MAC" = 1 ]; then
  for ds in "$XCODE"/*" DeviceSupport"; do
    [ -d "$ds" ] || continue
    seen="|"
    # Newest first. Keep the newest copy for each device model, and anything newer than the age limit.
    for entry in "$ds"/*/; do
      [ -d "$entry" ] && printf '%s\t%s\n' "$(mtime "$entry")" "${entry%/}"
    done | sort -rn | while IFS="$(printf '\t')" read -r _ entry; do
      model=${entry##*/}; model=${model%% *}
      case "$seen" in *"|$model|"*) ;; *) seen="$seen$model|"; continue ;; esac
      [ -n "$(find "$entry" -maxdepth 0 -mtime +"$((DEVICE_SUPPORT_DAYS - 1))" -print 2>/dev/null)" ] || continue
      remove_path "$entry"
    done
  done
fi

# ------------------------------------------------------------- cache folders
TARGET=gradle-build-cache
# find -mtime +N means "at least N+1 whole days", so N is one less than the age limit.
GRADLE_MTIME=$((GRADLE_CACHE_DAYS - 1))
if wanted "$TARGET" && ! child_or_below "$HOME" "$GRADLE_HOME"; then
  record skipped "" "$GRADLE_HOME" "GRADLE_USER_HOME is outside the home folder"
elif wanted "$TARGET" && proc_running 'GradleDaemon|GradleWrapperMain|gradlew|org\.gradle\.launcher'; then
  record skipped "" "$GRADLE_HOME/caches" "a Gradle build or daemon is running"
elif wanted "$TARGET"; then
  for d in "$GRADLE_HOME"/caches/build-cache-*; do
    [ -d "$d" ] && [ ! -L "$d" ] || continue
    # find -exec du runs nothing when no file matches (xargs would measure the current folder).
    kb=$(find "$d" -type f -mtime +"$GRADLE_MTIME" ! -name '*.lock' ! -name 'gc.properties' -exec du -k {} + 2>/dev/null | awk '{s+=$1} END{print s+0}')
    [ "${kb:-0}" -gt 0 ] || continue
    if ! open_check; then skip "cannot check open files (lsof is missing)" "$d"; continue; fi
    if is_open "$d"; then skip "a running process has it open" "$d"; continue; fi
    if [ "$APPLY" = 1 ]; then
      find "$d" -type f -mtime +"$GRADLE_MTIME" ! -name '*.lock' ! -name 'gc.properties' -delete 2>/dev/null
      record removed "$kb" "$d" "entries $GRADLE_CACHE_DAYS days old or more"
    else
      record would_remove "$kb" "$d" "entries $GRADLE_CACHE_DAYS days old or more"
    fi
  done
fi

TARGET="dev-caches"
if wanted "$TARGET"; then
  prev_root=""
  for root in "$USER_CACHE" "$XDG_CACHE"; do
    # Quoted list: a home folder with spaces stays one path. On Linux both are the same folder.
    [ "$root" = "$prev_root" ] && continue
    prev_root=$root
    for name in $DEV_CACHE_NAMES; do
      [ -d "$root/$name" ] && remove_path "$root/$name"
    done
  done
  if [ "$IS_MAC" = 1 ]; then
    if [ -d "$USER_CACHE/org.swift.swiftpm" ]; then
      if proc_running '(^|/| )xcodebuild( |$)|swift-build|swift-package|Xcode[^/]*\.app/Contents/MacOS/Xcode'; then
        record skipped "" "$USER_CACHE/org.swift.swiftpm" "SwiftPM cache, Xcode or a Swift build is running"
      else
        remove_path "$USER_CACHE/org.swift.swiftpm"
      fi
    fi
    if [ -d "$USER_CACHE/com.apple.dt.Xcode" ]; then
      if proc_running '(^|/| )xcodebuild( |$)|Xcode[^/]*\.app/Contents/MacOS/Xcode'; then
        record skipped "" "$USER_CACHE/com.apple.dt.Xcode" "Xcode cache, Xcode is running"
      else
        remove_path "$USER_CACHE/com.apple.dt.Xcode"
      fi
    fi
    # Leftover downloads from app updaters. The app downloads them again when it next updates.
    # *-updater folders count only with electron-updater's "pending" download folder inside.
    for d in "$USER_CACHE"/*-updater "$USER_CACHE"/*.ShipIt "$USER_CACHE"/*/org.sparkle-project.Sparkle; do
      [ -d "$d" ] || continue
      case "$d" in *-updater) [ -d "$d/pending" ] || continue ;; esac
      remove_path "$d" "app update download"
    done
  fi
fi

TARGET=npx-cache
if wanted "$TARGET" && [ -d "$HOME/.npm/_npx" ]; then
  # Long-running tools can load their code from this folder, so skip any entry a process names.
  for d in "$HOME/.npm/_npx"/*/; do
    [ -d "$d" ] || continue
    d=${d%/}
    if grep -qF -- "$d/" "$PROCS"; then skip "a running process uses it" "$d"; continue; fi
    remove_path "$d"
  done
fi

# ------------------------------------------------ package managers and Docker
# Each runs the tool's own cleanup command, and only while that tool is idle.

TARGET=brew
if wanted "$TARGET" && have brew; then
  if proc_running '(^|/| )brew(\.rb)? (install|upgrade|reinstall|update|fetch|bundle|cleanup)'; then
    record skipped "" "" "Homebrew is working right now"
  else
    run_cmd "brew cleanup -s" "$(brew --cache 2>/dev/null)" brew cleanup -s
  fi
fi

TARGET=npm
if wanted "$TARGET" && have npm; then
  npm_dir=$( (cd "$WORK" && npm config get cache) 2>/dev/null); npm_dir=$(abs_or "$npm_dir" "$HOME/.npm")
  if [ ! -d "$npm_dir/_cacache" ]; then
    :
  elif proc_running '(^|/| )npm(-cli\.js)? (install|ci|i|update|cache)( |$)'; then
    record skipped "" "" "npm is installing right now"
  else
    run_cmd "npm cache clean --force" "$npm_dir/_cacache" npm cache clean --force
  fi
fi

TARGET=pnpm
if wanted "$TARGET" && have pnpm; then
  if proc_running '(^|/| )pnpm(\.c?js)? (install|i|add|update|up|store)( |$)'; then
    record skipped "" "" "pnpm is installing right now"
  else
    run_cmd "pnpm store prune (removes only packages no project links to)" "$(pnpm store path 2>/dev/null)" pnpm store prune
  fi
fi

TARGET=yarn
if wanted "$TARGET" && have yarn; then
  # Yarn 1 has one global cache. Yarn 2+ keeps its cache inside each project (project data).
  yarn_dir=$( (cd "$WORK" && yarn cache dir) 2>/dev/null | tail -n 1)
  case "$yarn_dir" in /?*) ;; *) yarn_dir="" ;; esac
  if [ -z "$yarn_dir" ] || [ ! -d "$yarn_dir" ]; then
    :
  elif proc_running '(^|/| )yarn( |$)|yarn\.js'; then
    record skipped "" "" "yarn is running"
  else
    run_cmd "yarn cache clean" "$yarn_dir" yarn cache clean
  fi
fi

TARGET=bun
if wanted "$TARGET" && have bun && [ -d "$HOME/.bun/install/cache" ]; then
  if proc_running '(^|/| )bun (install|i|add|update|pm)( |$)'; then
    record skipped "" "" "bun is installing right now"
  else
    run_cmd "bun pm cache rm" "$HOME/.bun/install/cache" bun pm cache rm
  fi
fi

TARGET=pip
if wanted "$TARGET" && have python3 && python3 -m pip --version >/dev/null 2>&1; then
  pip_dir=$(python3 -m pip cache dir 2>/dev/null)
  if proc_running '(^|/| )pip3? (install|cache)|-m pip (install|cache)'; then
    record skipped "" "" "pip is installing right now"
  elif [ -n "$pip_dir" ] && [ -d "$pip_dir" ]; then
    run_cmd "pip cache purge" "$pip_dir" python3 -m pip cache purge
  fi
fi

TARGET=uv
if wanted "$TARGET" && have uv; then
  uv_dir=$(uv cache dir 2>/dev/null)
  if [ -n "$uv_dir" ] && [ -d "$uv_dir" ]; then
    # uv tools read their files from this cache. While uv is busy, remove unused entries only.
    if proc_running '(^|/| )uvx? ' || { open_check && is_open "$uv_dir"; }; then
      CMD_TIMEOUT=120 run_cmd "uv cache prune (uv is in use, so only unused entries)" "$uv_dir" uv cache prune
    else
      run_cmd "uv cache clean" "$uv_dir" uv cache clean
    fi
  fi
fi

TARGET=cocoapods
if wanted "$TARGET" && have pod && [ -d "$USER_CACHE/CocoaPods" ]; then
  if proc_running '(^|/| )pod (install|update|cache)( |$)'; then
    record skipped "" "" "CocoaPods is installing right now"
  else
    run_cmd "pod cache clean --all" "$USER_CACHE/CocoaPods" pod cache clean --all
  fi
fi

TARGET=go-build
if wanted "$TARGET" && have go; then
  go_dir=$(go env GOCACHE 2>/dev/null)
  if proc_running '(^|/| )go (build|test|run|install|vet|clean)( |$)'; then
    record skipped "" "" "a Go build is running"
  elif [ -n "$go_dir" ] && [ -d "$go_dir" ]; then
    run_cmd "go clean -cache" "$go_dir" go clean -cache
  fi
fi

TARGET=docker
if wanted "$TARGET" && have docker; then
  # The docker CLI can hang when its daemon is not running, so probe it with a time limit.
  # Only a local Docker engine: a remote host or context belongs to someone else.
  docker_host=${DOCKER_HOST:-}
  [ -n "$docker_host" ] || docker_host=$(with_timeout 10 docker context inspect --format '{{.Endpoints.docker.Host}}' 2>/dev/null)
  case "$docker_host" in ""|unix://*|npipe://*) docker_local=1 ;; *) docker_local=0 ;; esac
  if [ "$docker_local" != 1 ]; then
    record skipped "" "" "Docker points at another machine ($docker_host)"
  elif proc_running '(^|/| )docker(-buildx)? (build|buildx|compose|builder|image|system|pull|push)( |$)'; then
    record skipped "" "" "Docker is building or pulling right now"
  elif with_timeout 10 docker info >/dev/null 2>&1; then
    run_cmd "docker builder prune -f (build cache)" "" docker builder prune -f
    run_cmd "docker image prune -f (dangling images only)" "" docker image prune -f
  else
    record skipped "" "" "the Docker daemon is not running"
  fi
fi

# ------------------------------------------------------------------ summary
sum=$(awk '{s+=$1} END{print s+0}' "$TOTAL")
STATUS=0
cut -f2 "$ACTIONS" | grep -qxE 'failed|refused' && STATUS=1
FREE_END=$(free_kb)

# true, false, or null when no folder needed the check. (A function, because
# bash 3.2 cannot parse a case statement inside $(...).)
open_state_json() {
  case "$(cat "$WORK/open-state" 2>/dev/null)" in 1) echo true ;; 0) echo false ;; *) echo null ;; esac
}

if [ "$JSON" = 1 ]; then
  printf '{"tool":"clean","version":%s,"schema":1,"os":%s,"mode":%s,"idle_hours":%s,' \
    "$(json_str "$STORAGE_SKILL_VERSION")" "$(json_str "$STORAGE_OS")" \
    "$(json_str "$([ "$APPLY" = 1 ] && echo apply || echo dry-run)")" "$IDLE_HOURS"
  printf '"open_file_check":%s,"free_before_kb":%s,"free_after_kb":%s,"total_kb":%s,' \
    "$(open_state_json)" "$(json_num "$FREE_START")" "$(json_num "$FREE_END")" "$sum"
  printf '"actions":%s,' "$(json_array "$ACTIONS" "target:s action:s kb:n path:s detail:s")"
  printf '"left_alone":%s}\n' "$(json_array "$SKIPS" "target:s reason:s path:s")"
  exit "$STATUS"
fi

if [ -s "$SKIPS" ]; then
  echo
  echo "left alone:"
  cut -f1,2 "$SKIPS" | sort | uniq -c | awk -F'\t' '{n=$1; sub(/^ +/,"",n); split(n,a," "); printf "  [%s] %s item(s): %s\n", a[2], a[1], $2}'
  [ "$VERBOSE" = 1 ] || echo "  (run with --verbose to list them)"
fi

echo
[ "$(cat "$WORK/open-state" 2>/dev/null)" = 0 ] && echo "warning: lsof is missing or failed, so no folder was removed (tool commands still ran)"
if [ "$APPLY" = 1 ]; then
  echo "removed about: $(hr "$sum")"
  echo "free before: $(hr "$FREE_START")   free after: $(hr "$FREE_END")"
else
  echo "a real run would remove at least: $(hr "$sum") (plus what the tool commands free; their current cache sizes are shown above)"
  echo "nothing was deleted. Review the list above; to delete it, run again with --apply --yes."
fi
[ -n "$PROCS_NOTE" ] && echo "$PROCS_NOTE"
exit "$STATUS"
