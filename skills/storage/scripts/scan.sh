#!/usr/bin/env bash
# scan.sh - read-only disk usage survey for the storage skill.
# It measures and lists. It never deletes, moves or changes anything.
#
# Usage: scan.sh [--roots DIR:DIR] [--extra PATH:PATH] [--top N]
#                [--idle-hours H] [--no-worktrees] [--json] [--version]
#
#   --roots        Project folders to search for git repositories and worktrees
#                  (colon-separated). Default: $STORAGE_ROOTS, else the common
#                  developer folders that exist in the home folder.
#   --extra        More paths to measure (colon-separated). Default: $STORAGE_EXTRA_PATHS.
#   --top N        Rows per breakdown table (default 12).
#   --idle-hours H A worktree written in the last H hours is "active" (default 8).
#   --no-worktrees Skip the git worktree section (it is the slowest part).
#   --json         Print one JSON object instead of text.

set -u
# git status may rewrite the index to refresh it; this keeps the scan read-only.
export GIT_OPTIONAL_LOCKS=0

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd -P)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

TOP=12
IDLE_HOURS=8
ROOTS="${STORAGE_ROOTS:-}"
EXTRA="${STORAGE_EXTRA_PATHS:-}"
WORKTREES=1
JSON=0

need_arg() { [ $# -ge 2 ] && [ -n "$2" ] || { echo "scan.sh: $1 needs a value" >&2; exit 2; }; }
while [ $# -gt 0 ]; do
  case "$1" in
    --roots) need_arg "$@"; ROOTS=$2; shift 2 ;;
    --extra) need_arg "$@"; EXTRA=$2; shift 2 ;;
    --top) need_arg "$@"; TOP=$2; shift 2 ;;
    --idle-hours) need_arg "$@"; IDLE_HOURS=$2; shift 2 ;;
    --no-worktrees) WORKTREES=0; shift ;;
    --json) JSON=1; shift ;;
    --version) echo "storage-skill scan.sh $STORAGE_SKILL_VERSION"; exit 0 ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "scan.sh: unknown option: $1" >&2; exit 2 ;;
  esac
done
is_uint "$TOP" && [ "$TOP" -ge 1 ] || { echo "scan.sh: --top needs a whole number above 0" >&2; exit 2; }
is_uint "$IDLE_HOURS" || { echo "scan.sh: --idle-hours needs a whole number" >&2; exit 2; }
IDLE_MIN=$((IDLE_HOURS * 60))
case "${HOME:-}" in /?*) ;; *) echo "scan.sh: HOME is not set to an absolute path" >&2; exit 2 ;; esac
HOME=${HOME%/}
set_paths

WORK=$(mktemp -d "${TMPDIR:-/tmp}/storage-scan.XXXXXX") || exit 1
trap 'rm -rf "$WORK"' EXIT
trap 'exit 130' INT TERM
TAB=$(printf '\t')

out() { [ "$JSON" = 1 ] || printf '%s\n' "$*"; }
section() { out ""; out "== $1"; }
# row FILE FIELD... - append one tab-separated record.
row() {
  _f=$1; shift
  _line=""
  for _v in "$@"; do _line="$_line${_line:+$TAB}$(clean_field "$_v")"; done
  # A record with a single empty field still needs its line.
  printf '%s\n' "$_line" >> "$WORK/$_f"
}

# ---------------------------------------------------------------- free space
FREE=$(free_kb); DISK=$(disk_kb)
section "Free space"
out "free: $(hr "$FREE") of $(hr "$DISK") (volume holding the home folder)"
out "free_kb=$FREE"

# ----------------------------------------------------------- known consumers
section "Known space consumers"
BREW_CACHE=""; have brew && BREW_CACHE=$(brew --cache 2>/dev/null)
PNPM_STORE=""; have pnpm && PNPM_STORE=$(pnpm store path 2>/dev/null)
{
  if [ "$IS_MAC" = 1 ]; then
    cat <<EOF
Xcode DerivedData|$XCODE/DerivedData
Xcode Archives|$XCODE/Archives
Xcode iOS DeviceSupport|$XCODE/iOS DeviceSupport
Xcode watchOS DeviceSupport|$XCODE/watchOS DeviceSupport
Xcode tvOS DeviceSupport|$XCODE/tvOS DeviceSupport
Xcode visionOS DeviceSupport|$XCODE/visionOS DeviceSupport
Xcode Previews|$XCODE/UserData/Previews
Simulator devices|$SIM_DEVICES
Simulator caches|$SIM_CACHES
User caches (macOS)|$USER_CACHE
Yarn cache|$USER_CACHE/Yarn
pip cache|$USER_CACHE/pip
Go build cache|$USER_CACHE/go-build
CocoaPods cache|$USER_CACHE/CocoaPods
CocoaPods spec repos|$HOME/.cocoapods/repos
SwiftPM cache|$USER_CACHE/org.swift.swiftpm
Playwright browsers|$USER_CACHE/ms-playwright
OrbStack|$HOME/.orbstack
EOF
  else
    cat <<EOF
Yarn cache|$XDG_CACHE/yarn
pip cache|$XDG_CACHE/pip
Go build cache|$XDG_CACHE/go-build
Playwright browsers|$XDG_CACHE/ms-playwright
JetBrains caches|$XDG_CACHE/JetBrains
EOF
  fi
  cat <<EOF
User caches (XDG)|$XDG_CACHE
Gradle caches|$GRADLE_HOME/caches
Gradle wrapper dists|$GRADLE_HOME/wrapper/dists
Android emulators (AVD)|$AVD_HOME
Android SDK|$ANDROID_SDK
Homebrew cache|$BREW_CACHE
npm cache|$HOME/.npm
pnpm store|$PNPM_STORE
Bun cache|$HOME/.bun/install/cache
uv cache|$XDG_CACHE/uv
Cargo registry|$HOME/.cargo/registry
Rust toolchains|$HOME/.rustup/toolchains
Go module cache|$HOME/go/pkg/mod
Maven repository|$HOME/.m2/repository
Dart pub cache|$HOME/.pub-cache
Conda packages|$HOME/.conda/pkgs
Hugging Face cache|$XDG_CACHE/huggingface
Ollama models|$HOME/.ollama/models
Colima|$HOME/.colima
Trash|$TRASH
EOF
  old_ifs=$IFS; IFS=:
  for p in $EXTRA; do [ -n "$p" ] && printf 'extra|%s\n' "$p"; done
  IFS=$old_ifs
} | while IFS='|' read -r label path; do
  [ -n "$path" ] && [ -e "$path" ] || continue
  kb=$(size_kb "$path"); [ -n "$kb" ] || continue
  row consumers.tsv "$label" "$path" "$kb"
done
if [ -s "$WORK/consumers.tsv" ]; then
  sort -t "$TAB" -k3,3 -rn "$WORK/consumers.tsv" -o "$WORK/consumers.tsv"
  while IFS="$TAB" read -r label path kb; do
    out "$(printf '%10s  %-30s %s' "$(hr "$kb")" "$label" "$path")"
  done < "$WORK/consumers.tsv"
fi

# Largest children of a folder.
breakdown() {
  dir=$1; [ -d "$dir" ] || return 0
  section "Largest items in $dir"
  for child in "$dir"/* "$dir"/.[!.]*; do
    [ -e "$child" ] || continue
    kb=$(size_kb "$child"); [ -n "$kb" ] || continue
    printf '%s\t%s\n' "$kb" "$(clean_field "$child")"
  done | sort -rn | head -n "$TOP" | while IFS="$TAB" read -r kb child; do
    row breakdowns.tsv "$dir" "$child" "$kb"
    out "$(printf '%10s  %s' "$(hr "$kb")" "$child")"
  done
}
[ "$USER_CACHE" != "$XDG_CACHE" ] && breakdown "$USER_CACHE"
breakdown "$XDG_CACHE"
if [ "$IS_MAC" = 1 ]; then
  breakdown "$XCODE/DerivedData"
  breakdown "$XCODE/iOS DeviceSupport"
fi
breakdown "$GRADLE_HOME/caches"
breakdown "$GRADLE_HOME/wrapper/dists"

# ---------------------------------------------------------------- simulators
UNAVAILABLE=""
BOOTED=""
if [ "$IS_MAC" = 1 ] && have xcrun && [ -d "$SIM_DEVICES" ]; then
  section "iOS simulators: size | state | name | UDID"
  # Lines look like: "    Device Name (UDID) (Shutdown)".
  xcrun simctl list devices 2>/dev/null |
    sed -n 's/^ *\(.*\) (\([0-9A-F-]\{36\}\)) (\([A-Za-z ]*\)).*$/\2|\3|\1/p' |
    while IFS='|' read -r udid state name; do
      dev="$SIM_DEVICES/$udid"
      [ -d "$dev" ] || continue
      printf '%s\t%s\t%s\t%s\n' "$(size_kb "$dev")" "$udid" "$state" "$(clean_field "$name")"
    done | sort -rn | while IFS="$TAB" read -r kb udid state name; do
      row simulators.tsv "$udid" "$name" "$state" "$kb"
      out "$(hr "$kb") | $state | $name | $udid"
    done
  UNAVAILABLE=$(xcrun simctl list devices unavailable 2>/dev/null | grep -cE '\([0-9A-F-]{36}\)')
  BOOTED=$(xcrun simctl list devices booted 2>/dev/null | grep -c '(Booted)')
  out "unavailable simulators: $UNAVAILABLE"
  section "Simulator runtimes"
  xcrun simctl runtime list 2>/dev/null | head -n 30 > "$WORK/runtimes.txt"
  [ "$JSON" = 1 ] || cat "$WORK/runtimes.txt"
fi

# ------------------------------------------------------------------- Android
if [ -d "$AVD_HOME" ]; then
  section "Android emulators: size, state, name, system image"
  running=$(ps -Ao command= 2>/dev/null | grep -E 'qemu-system|emulator' | grep -v grep)
  for ini in "$AVD_HOME"/*.ini; do
    [ -f "$ini" ] || continue
    name=$(basename "$ini" .ini)
    path=$(sed -n 's/^path=//p' "$ini" | head -1)
    [ -n "$path" ] || path="$AVD_HOME/$name.avd"
    if [ -d "$path" ]; then
      state=stopped
      printf '%s\n' "$running" | sed 's/$/ /' | grep -qF -e "-avd $name " -e "@$name " && state=running
      image=$(sed -n 's/^image\.sysdir\.1=//p' "$path/config.ini" 2>/dev/null | head -1)
      kb=$(size_kb "$path"); kb=${kb:-0}
      [ "$kb" -gt 8 ] || state=empty
      row emulators.tsv "$name" "$state" "$kb" "$image"
      out "$(printf '%10s  %-8s %-34s %s' "$(hr "$kb")" "$state" "$name" "$image")"
    else
      row emulators.tsv "$name" "dead" "" ""
      out "$(printf '%10s  %-8s %-34s %s' "-" "dead" "$name" "(registration without a folder)")"
    fi
  done
fi
if [ -d "$ANDROID_SDK/system-images" ]; then
  section "Android system images (\"unused\" = no emulator config points at it)"
  for img in "$ANDROID_SDK"/system-images/*/*/*/; do
    [ -d "$img" ] || continue
    rel=${img#"$ANDROID_SDK"/}; rel=${rel%/}
    used=0; grep -qsF "$rel" "$AVD_HOME"/*.avd/config.ini 2>/dev/null && used=1
    kb=$(size_kb "$img")
    row system_images.tsv "$rel" "$kb" "$used"
    out "$(printf '%10s  %-7s %s' "$(hr "$kb")" "$([ "$used" = 1 ] && echo used || echo unused)" "$rel")"
  done
fi

# -------------------------------------------------------------------- Docker
DOCKER=absent
if have docker; then
  section "Docker"
  # The docker CLI can hang when its daemon is not running, so probe it with a time limit.
  if with_timeout 10 docker info >/dev/null 2>&1; then
    DOCKER=running
    with_timeout 30 docker system df 2>&1 | head -n 8 > "$WORK/docker.txt"
    [ "$JSON" = 1 ] || cat "$WORK/docker.txt"
  else
    DOCKER=stopped
    out "the Docker daemon is not running"
  fi
fi

# ------------------------------------------------------ git worktrees/builds
# worktree_row COMMON DEFAULT PATH HEAD LOCKED
worktree_row() {
  wt=$3; head_sha=$4
  [ -n "$wt" ] && [ -d "$wt" ] || return 0
  dirty=$(git -C "$wt" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
  merged=unknown
  if [ -n "$2" ] && [ -n "$head_sha" ]; then
    if git --git-dir="$1" merge-base --is-ancestor "$head_sha" "$2" 2>/dev/null; then merged=merged; else merged=unmerged; fi
  fi
  active=0
  [ -n "$(find "$wt" -name .git -prune -o -type f -mmin -"$IDLE_MIN" -print -quit 2>/dev/null)" ] && active=1
  build_kb=$(
    find "$wt" -maxdepth 3 -type d \( -name build -o -name .build -o -name .gradle -o -name .kotlin -o -name .cxx -o -name DerivedData -o -name node_modules -o -name target -o -name .next -o -name .turbo -o -name Pods -o -name .dart_tool \) -prune -print 2>/dev/null |
    while IFS= read -r b; do
      git -C "$wt" check-ignore -q "$b" 2>/dev/null && size_kb "$b"
    done | awk '{s+=$1} END{print s+0}'
  )
  kb=$(size_kb "$wt")
  row worktrees.tsv "${1%/.git}" "$2" "$wt" "$kb" "$build_kb" "$dirty" "$merged" "$5" "$active"
  out "$(printf '%10s %10s  dirty=%s %s%s %s  %s' "$(hr "$kb")" "$(hr "$build_kb")" "$dirty" "$merged" \
    "$([ "$5" = 1 ] && echo ' locked')" "$([ "$active" = 1 ] && echo active || echo idle)" "$wt")"
}

if [ "$WORKTREES" = 1 ] && have git; then
  if [ -z "$ROOTS" ]; then
    for d in Developer Projects Code src dev work repos git workspace AndroidStudioProjects StudioProjects XcodeProjects; do
      [ -d "$HOME/$d" ] && ROOTS="${ROOTS:+$ROOTS:}$HOME/$d"
    done
  fi
  section "Git repositories and worktrees under: ${ROOTS:-(no project folders found; pass --roots)}"
  out "columns: total size, git-ignored build output, state, path"
  out "state: dirty=N uncommitted or untracked files | merged/unmerged vs the default branch | locked | active = written in the last ${IDLE_HOURS}h"
  old_ifs=$IFS; IFS=:
  for r in $ROOTS; do
    [ -d "$r" ] || continue
    find "$r" -maxdepth 4 \( -name node_modules -o -name build -o -name .build -o -name Pods -o -name DerivedData -o -name target \) -prune -o -name .git -print -prune 2>/dev/null
  done > "$WORK/gitdirs"
  IFS=$old_ifs
  while IFS= read -r g; do
    ( cd "$(dirname "$g")" 2>/dev/null && c=$(git rev-parse --git-common-dir 2>/dev/null) && cd "$c" 2>/dev/null && pwd -P )
  done < "$WORK/gitdirs" | sort -u > "$WORK/repos"
  while IFS= read -r common; do
    [ -n "$common" ] || continue
    def=$(git --git-dir="$common" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')
    if [ -z "$def" ]; then
      for b in main master; do
        git --git-dir="$common" show-ref -q --verify "refs/heads/$b" 2>/dev/null && { def=$b; break; }
      done
    fi
    out ""
    out "repository: ${common%/.git} (default branch: ${def:-unknown})"
    wt=""; head_sha=""; locked=0
    while IFS= read -r line; do
      case "$line" in
        "worktree "*) worktree_row "$common" "$def" "$wt" "$head_sha" "$locked"; wt=${line#worktree }; head_sha=""; locked=0 ;;
        "HEAD "*) head_sha=${line#HEAD } ;;
        locked*) locked=1 ;;
      esac
    done < <(git --git-dir="$common" worktree list --porcelain 2>/dev/null)
    worktree_row "$common" "$def" "$wt" "$head_sha" "$locked"
  done < "$WORK/repos"
  out ""
  out "note: a main checkout's size includes any worktrees nested inside it."
fi

# ------------------------------------------------------------- in use right now
section "Build, test and device processes running now (leave their data alone)"
ps -Ao pid=,etime=,command= 2>/dev/null |
  grep -E '(^|/| )xcodebuild( |$)|Xcode[^/]*\.app/Contents/MacOS/Xcode|Simulator\.app|GradleDaemon|gradlew|qemu-system|emulator.* -avd|swift-build|swift-frontend|(^|/| )(cargo|uv|uvx|pip|pip3|npm|npx|pnpm|yarn|bun|brew|pod|docker) ' |
  grep -v -E 'grep|scan\.sh' | head -n 40 |
  while read -r pid etime cmd; do
    row processes.tsv "$pid" "$etime" "$(printf '%s' "$cmd" | cut -c1-300)"
    out "$(printf '%7s %11s %s' "$pid" "$etime" "$cmd" | cut -c1-170)"
  done
[ -n "$BOOTED" ] && out "booted simulators: $BOOTED"

# ------------------------------------------------------------------- extras
section "Other things that hold disk space"
TM=""; SWAP=""
if [ "$IS_MAC" = 1 ]; then
  have tmutil && TM=$(tmutil listlocalsnapshots / 2>/dev/null | grep -c 'com.apple')
  SWAP=$(sysctl -n vm.swapusage 2>/dev/null)
  [ -n "$TM" ] && out "Time Machine local snapshots: $TM"
elif [ -r /proc/swaps ]; then
  SWAP=$(awk 'NR>1{t+=$3; u+=$4} END{printf "total = %.0fM  used = %.0fM", t/1024, u/1024}' /proc/swaps)
fi
[ -n "$SWAP" ] && out "swap: $SWAP"

if [ "$JSON" = 1 ]; then
  printf '{"tool":"scan","version":%s,"schema":1,"os":%s,"home":%s,' \
    "$(json_str "$STORAGE_SKILL_VERSION")" "$(json_str "$STORAGE_OS")" "$(json_str "$HOME")"
  printf '"free_kb":%s,"disk_kb":%s,' "$(json_num "$FREE")" "$(json_num "$DISK")"
  printf '"consumers":%s,' "$(json_array "$WORK/consumers.tsv" "label:s path:s kb:n")"
  printf '"breakdowns":%s,' "$(json_array "$WORK/breakdowns.tsv" "dir:s path:s kb:n")"
  printf '"simulators":%s,' "$(json_array "$WORK/simulators.tsv" "udid:s name:s state:s kb:n")"
  printf '"unavailable_simulators":%s,"booted_simulators":%s,' "$(json_num "$UNAVAILABLE")" "$(json_num "$BOOTED")"
  printf '"simulator_runtimes":%s,' "$(json_lines "$WORK/runtimes.txt")"
  printf '"emulators":%s,' "$(json_array "$WORK/emulators.tsv" "name:s state:s kb:n image:s")"
  printf '"system_images":%s,' "$(json_array "$WORK/system_images.tsv" "path:s kb:n used:b")"
  printf '"docker":{"state":%s,"df":%s},' "$(json_str "$DOCKER")" "$(json_lines "$WORK/docker.txt")"
  printf '"worktrees":%s,' "$(json_array "$WORK/worktrees.tsv" "repository:s default_branch:s path:s kb:n build_kb:n dirty:n merged:s locked:b active:b")"
  printf '"processes":%s,' "$(json_array "$WORK/processes.tsv" "pid:n elapsed:s command:s")"
  printf '"time_machine_snapshots":%s,"swap":%s}\n' "$(json_num "$TM")" "$(json_str "$SWAP")"
else
  echo
  echo "scan finished. Nothing was changed."
fi
