#!/usr/bin/env bash
# clean.sh - clear shared, rebuildable developer caches. DRY RUN BY DEFAULT.
#
# Without --apply it only prints what it would remove. Nothing is deleted.
#
# Usage: clean.sh [--apply] [--only a,b] [--skip a,b] [--idle-hours H] [--verbose] [--list]
#
#   --apply         Really delete. Without it this is a dry run.
#   --only a,b      Run only these targets.
#   --skip a,b      Run every target except these.
#   --idle-hours H  Leave anything written in the last H hours (default 8, minimum 1).
#   --verbose       Print every skipped item, not only a count per reason.
#   --list          Print the targets and exit.
#
# What it will never touch: anything outside a short fixed list of cache folders
# (see allowed_path and the Gradle build cache below), anything a running process
# has open, anything written in the last --idle-hours, symbolic links, project
# folders, simulators that can still boot, emulators, archives, the Trash and
# user documents.

set -u

APPLY=0
IDLE_HOURS=8
ONLY=""
SKIP=""
VERBOSE=0
DEVICE_SUPPORT_DAYS=30
GRADLE_CACHE_DAYS=2
CMD_TIMEOUT=600

TARGETS="simctl-unavailable derived-data sim-caches device-support gradle-build-cache dev-caches npx-cache brew npm pnpm yarn bun pip uv cocoapods go-build docker"

list_targets() {
  cat <<'EOF'
simctl-unavailable  Simulators whose runtime is gone (xcrun simctl delete unavailable)
derived-data        Xcode DerivedData folders nothing has written to recently
sim-caches          Simulator dyld and symbol caches, only for simulators that are shut down
device-support      Old device debug symbols; keeps the newest copy per device model
gradle-build-cache  Gradle build-cache entries older than 2 days
dev-caches          Known tool caches and leftover app-update downloads in the user cache folders
npx-cache           Packages in the npm one-off run cache that no running process uses
brew                brew cleanup -s
npm                 npm cache clean --force
pnpm                pnpm store prune
yarn                yarn cache clean
bun                 bun pm cache rm
pip                 pip cache purge
uv                  uv cache clean (uv cache prune while uv is running)
cocoapods           pod cache clean --all
go-build            go clean -cache
docker              docker builder prune and docker image prune (build cache and dangling images only)
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --apply) APPLY=1; shift ;;
    --only) ONLY="${2:-}"; shift 2 ;;
    --skip) SKIP="${2:-}"; shift 2 ;;
    --idle-hours) IDLE_HOURS="${2:-8}"; shift 2 ;;
    --verbose) VERBOSE=1; shift ;;
    --list) list_targets; exit 0 ;;
    -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "clean.sh: unknown option: $1" >&2; exit 2 ;;
  esac
done

case "$IDLE_HOURS" in ''|*[!0-9]*) echo "clean.sh: --idle-hours needs a whole number" >&2; exit 2 ;; esac
[ "$IDLE_HOURS" -ge 1 ] || { echo "clean.sh: --idle-hours must be at least 1" >&2; exit 2; }
IDLE_MIN=$((IDLE_HOURS * 60))

case "${HOME:-}" in /?*) ;; *) echo "clean.sh: HOME is not set to an absolute path" >&2; exit 2 ;; esac
HOME=${HOME%/}
[ "$(id -u)" = 0 ] && { echo "clean.sh: do not run this as root" >&2; exit 2; }

old_ifs=$IFS; IFS=,
for t in $ONLY $SKIP; do
  case " $TARGETS " in *" $t "*) ;; *) echo "clean.sh: unknown target: $t (see --list)" >&2; exit 2 ;; esac
done
IFS=$old_ifs

have() {
  command -v "$1" >/dev/null 2>&1 || return 1
  # On macOS, /usr/bin/git, python3 and xcrun are stubs that open an installer window
  # when the Xcode command line tools are missing. Do not call them in that case.
  case "$(command -v "$1")" in
    /usr/bin/git|/usr/bin/python3|/usr/bin/xcrun)
      [ "$(uname)" != Darwin ] || xcode-select -p >/dev/null 2>&1 || return 1 ;;
  esac
  return 0
}
size_kb() { du -sk "$1" 2>/dev/null | awk 'NR==1{print $1}'; }
hr() { awk -v k="${1:-0}" 'BEGIN{ if (k>=1048576) printf "%.1f GB", k/1048576; else if (k>=1024) printf "%.0f MB", k/1024; else printf "%d KB", k }'; }
free_kb() { df -Pk "$HOME" 2>/dev/null | awk 'NR==2{print $4}'; }
wanted() {
  case ",$SKIP," in *",$1,"*) return 1 ;; esac
  [ -z "$ONLY" ] && return 0
  case ",$ONLY," in *",$1,"*) return 0 ;; esac
  return 1
}
say() { printf '[%s] %s\n' "$TARGET" "$*"; }
# skip REASON PATH - count a skipped item; print it only with --verbose.
skip() {
  printf '%s\t%s\n' "$TARGET" "$1" >> "$SKIPS"
  [ "$VERBOSE" = 1 ] && say "skipped, $1: $2"
  return 0
}
proc_running() { grep -E -- "$1" "$PROCS" | grep -v -E 'grep|clean\.sh' >/dev/null; }

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd -P)
[ -f "$SCRIPT_DIR/clean-tools.sh" ] || { echo "clean.sh: clean-tools.sh is missing next to this script" >&2; exit 2; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/storage-clean.XXXXXX") || exit 1
OPEN_FILES="$WORK/open-files"
TOTAL="$WORK/total"; : > "$TOTAL"
SKIPS="$WORK/skips"; : > "$SKIPS"
PROCS="$WORK/procs"; ps -Ao command= > "$PROCS" 2>/dev/null
LOCK="${TMPDIR:-/tmp}/storage-skill-clean.lock"
HAVE_LOCK=0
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
    rm -rf "$LOCK"; mkdir "$LOCK" || exit 3
  fi
  HAVE_LOCK=1; echo $$ > "$LOCK/pid"
fi

# One snapshot of every file, folder and working directory the user's processes hold open.
OPEN_CHECK=0
if have lsof && lsof -u "$(id -u)" -Fn 2>/dev/null | sed -n 's/^n\//\//p' > "$OPEN_FILES" && [ -s "$OPEN_FILES" ]; then
  OPEN_CHECK=1
fi

is_open() { grep -qF -- "$1/" "$OPEN_FILES" || grep -qxF -- "$1" "$OPEN_FILES"; }
recently_written() { [ -n "$(find "$1" -mmin -"$IDLE_MIN" -print -quit 2>/dev/null)" ]; }

# The only places remove_path may delete from. Each pattern needs a child below the cache root.
allowed_path() {
  case "$1" in
    *"/../"*|*"/.."|*"/./"*|*"//"*) return 1 ;;
    "$HOME"/Library/Developer/Xcode/DerivedData/?*) ;;
    "$HOME"/Library/Developer/Xcode/*" DeviceSupport"/?*) ;;
    "$HOME"/Library/Developer/CoreSimulator/Caches/?*) ;;
    "$HOME"/Library/Developer/CoreSimulator/Devices/*/data/Library/Caches/com.apple.coresymbolicationd) ;;
    "$HOME"/Library/Caches/?*) ;;
    "$HOME"/.cache/?*) ;;
    "$HOME"/.npm/_npx/?*) ;;
    *) return 1 ;;
  esac
}

# remove_path PATH - delete one cache folder if every guard passes.
remove_path() {
  p=${1%/}
  [ -e "$p" ] || [ -L "$p" ] || return 0
  if ! allowed_path "$p"; then say "REFUSED, not a known cache location: $p"; return 1; fi
  if [ -L "$p" ]; then skip "symbolic link" "$p"; return 0; fi
  if [ "$OPEN_CHECK" != 1 ]; then skip "cannot check open files (lsof missing)" "$p"; return 0; fi
  if is_open "$p"; then skip "a running process has it open" "$p"; return 0; fi
  if recently_written "$p"; then skip "written in the last ${IDLE_HOURS}h" "$p"; return 0; fi
  kb=$(size_kb "$p"); kb=${kb:-0}
  if [ "$APPLY" = 1 ]; then
    if rm -rf -- "$p" 2>/dev/null && [ ! -e "$p" ]; then
      say "removed $(hr "$kb"): $p"; echo "$kb" >> "$TOTAL"
    else
      say "could not fully remove: $p"
    fi
  else
    say "would remove $(hr "$kb"): $p"; echo "$kb" >> "$TOTAL"
  fi
}

# run_cmd DESCRIPTION CACHE_DIR-or-"" COMMAND... - run a tool's own cleanup command.
run_cmd() {
  desc=$1; cache_dir=$2; shift 2
  if [ "$APPLY" != 1 ]; then
    if [ -n "$cache_dir" ] && [ -d "$cache_dir" ]; then
      say "would run: $desc (cache is $(hr "$(size_kb "$cache_dir")"): $cache_dir)"
    else
      say "would run: $desc"
    fi
    return 0
  fi
  before=""; [ -n "$cache_dir" ] && [ -d "$cache_dir" ] && before=$(size_kb "$cache_dir")
  free_before=$(free_kb)
  # Run from a neutral folder so no project's own settings change what the tool cleans.
  ( cd "$WORK" 2>/dev/null; exec "$@" ) > "$WORK/cmd.out" 2>&1 & cmd_pid=$!
  ( sleep "$CMD_TIMEOUT"; kill "$cmd_pid" 2>/dev/null ) >/dev/null 2>&1 & watch_pid=$!
  wait "$cmd_pid" 2>/dev/null; rc=$?
  kill "$watch_pid" 2>/dev/null; wait "$watch_pid" 2>/dev/null
  if [ "$rc" != 0 ]; then
    say "$desc did not finish cleanly (exit $rc): $(tail -n 1 "$WORK/cmd.out" | cut -c1-200)"
    return 0
  fi
  if [ -n "$before" ]; then
    after=$(size_kb "$cache_dir"); after=${after:-0}
    freed=$((before - after)); [ "$freed" -lt 0 ] && freed=0
  else
    freed=$(( $(free_kb) - free_before )); [ "$freed" -lt 0 ] && freed=0
  fi
  say "ran: $desc, freed about $(hr "$freed")"; echo "$freed" >> "$TOTAL"
}

FREE_START=$(free_kb)
[ "$APPLY" = 1 ] && echo "mode: APPLY (deleting)" || echo "mode: dry run (nothing is deleted; pass --apply to delete)"
echo "free before: $(hr "$FREE_START")   idle guard: ${IDLE_HOURS}h"
echo

SIM_DEVICES="$HOME/Library/Developer/CoreSimulator/Devices"
BOOTED=""
have xcrun && BOOTED=$(xcrun simctl list devices booted 2>/dev/null | grep -oE '[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}')

TARGET=simctl-unavailable
if wanted "$TARGET" && have xcrun && [ -d "$SIM_DEVICES" ]; then
  udids=$(xcrun simctl list devices unavailable 2>/dev/null | grep -oE '[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}')
  if [ -n "$udids" ]; then
    kb=0; for u in $udids; do k=$(size_kb "$SIM_DEVICES/$u"); kb=$((kb + ${k:-0})); done
    count=$(printf '%s\n' "$udids" | wc -l | tr -d ' ')
    if [ "$APPLY" = 1 ]; then
      if xcrun simctl delete unavailable >/dev/null 2>&1; then
        say "removed $count unavailable simulators, $(hr "$kb")"; echo "$kb" >> "$TOTAL"
      else
        say "xcrun simctl delete unavailable failed"
      fi
    else
      say "would remove $count unavailable simulators, $(hr "$kb")"; echo "$kb" >> "$TOTAL"
    fi
  fi
fi

TARGET=derived-data
if wanted "$TARGET" && [ -d "$HOME/Library/Developer/Xcode/DerivedData" ]; then
  for d in "$HOME/Library/Developer/Xcode/DerivedData"/*/; do
    [ -d "$d" ] && remove_path "$d"
  done
fi

TARGET=sim-caches
if wanted "$TARGET" && have xcrun; then
  if [ -z "$BOOTED" ]; then
    for d in "$HOME/Library/Developer/CoreSimulator/Caches"/*/; do
      [ -d "$d" ] && remove_path "$d"
    done
  else
    say "skipped shared simulator caches, a simulator is booted"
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
if wanted "$TARGET"; then
  for ds in "$HOME/Library/Developer/Xcode"/*" DeviceSupport"; do
    [ -d "$ds" ] || continue
    seen=""
    # Newest first. Keep the newest copy for each device model, and anything newer than the age limit.
    ls -t "$ds" 2>/dev/null | while IFS= read -r entry; do
      [ -d "$ds/$entry" ] || continue
      model=${entry%% *}
      case "$seen" in *"|$model|"*) ;; *) seen="$seen|$model|"; continue ;; esac
      [ -n "$(find "$ds/$entry" -maxdepth 0 -mtime +"$DEVICE_SUPPORT_DAYS" -print 2>/dev/null)" ] || continue
      remove_path "$ds/$entry"
    done
  done
fi

TARGET=gradle-build-cache
if wanted "$TARGET"; then
  for d in "$HOME"/.gradle/caches/build-cache-*; do
    [ -d "$d" ] && [ ! -L "$d" ] || continue
    kb=$(find "$d" -type f -mtime +"$GRADLE_CACHE_DAYS" ! -name '*.lock' ! -name 'gc.properties' -print0 2>/dev/null | xargs -0 du -k 2>/dev/null | awk '{s+=$1} END{print s+0}')
    [ "${kb:-0}" -gt 0 ] || continue
    if [ "$APPLY" = 1 ]; then
      find "$d" -type f -mtime +"$GRADLE_CACHE_DAYS" ! -name '*.lock' ! -name 'gc.properties' -delete 2>/dev/null
      say "removed $(hr "$kb") of entries older than ${GRADLE_CACHE_DAYS} days: $d"
    else
      say "would remove $(hr "$kb") of entries older than ${GRADLE_CACHE_DAYS} days: $d"
    fi
    echo "$kb" >> "$TOTAL"
  done
fi

TARGET=dev-caches
if wanted "$TARGET"; then
  for d in "$HOME/Library/Caches/electron" "$HOME/Library/Caches/node-gyp" "$HOME/Library/Caches/pnpm" \
           "$HOME/Library/Caches/typescript" "$HOME/.cache/electron" "$HOME/.cache/node-gyp"; do
    [ -d "$d" ] && remove_path "$d"
  done
  if [ -d "$HOME/Library/Caches/org.swift.swiftpm" ]; then
    if proc_running '(^|/| )xcodebuild( |$)|swift-build|swift-package|Xcode[^/]*\.app/Contents/MacOS/Xcode'; then
      say "skipped SwiftPM cache, Xcode or a Swift build is running"
    else
      remove_path "$HOME/Library/Caches/org.swift.swiftpm"
    fi
  fi
  if [ -d "$HOME/Library/Caches/com.apple.dt.Xcode" ]; then
    if proc_running '(^|/| )xcodebuild( |$)|Xcode[^/]*\.app/Contents/MacOS/Xcode'; then
      say "skipped Xcode cache, Xcode is running"
    else
      remove_path "$HOME/Library/Caches/com.apple.dt.Xcode"
    fi
  fi
  # Leftover downloads from app updaters. The app downloads them again when it next updates.
  for d in "$HOME/Library/Caches"/*-updater "$HOME/Library/Caches"/*.ShipIt "$HOME/Library/Caches"/*/org.sparkle-project.Sparkle; do
    [ -d "$d" ] && remove_path "$d"
  done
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

# Package manager and Docker targets.
. "$SCRIPT_DIR/clean-tools.sh"

if [ -s "$SKIPS" ]; then
  echo
  echo "left alone:"
  sort "$SKIPS" | uniq -c | awk -F'\t' '{n=$1; sub(/^ +/,"",n); split(n,a," "); printf "  [%s] %s item(s): %s\n", a[2], a[1], $2}'
  [ "$VERBOSE" = 1 ] || echo "  (run with --verbose to list them)"
fi

echo
sum=$(awk '{s+=$1} END{print s+0}' "$TOTAL")
if [ "$APPLY" = 1 ]; then
  echo "removed about: $(hr "$sum")"
  echo "free before: $(hr "$FREE_START")   free after: $(hr "$(free_kb)")"
else
  echo "a real run would remove at least: $(hr "$sum") (tool commands such as brew and npm report their own totals when run)"
  echo "nothing was deleted. Review the list above, then run again with --apply."
fi
