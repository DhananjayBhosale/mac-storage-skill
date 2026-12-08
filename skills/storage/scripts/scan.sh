#!/usr/bin/env bash
# scan.sh - read-only disk usage survey for the storage skill.
# It measures and lists. It never deletes, moves or changes anything.
#
# Usage: scan.sh [--roots DIR:DIR...] [--extra PATH:PATH...] [--top N]
#                [--idle-hours H] [--no-worktrees]
#
#   --roots        Project folders to search for git repositories and worktrees
#                  (colon-separated). Default: $STORAGE_ROOTS, else the common
#                  developer folders that exist in the home directory.
#   --extra        More paths to measure (colon-separated). Default: $STORAGE_EXTRA_PATHS.
#   --top N        Rows per breakdown table (default 12).
#   --idle-hours H A worktree written in the last H hours is "active" (default 8).
#   --no-worktrees Skip the git worktree section (it is the slowest part).

set -u

TOP=12
IDLE_HOURS=8
ROOTS="${STORAGE_ROOTS:-}"
EXTRA="${STORAGE_EXTRA_PATHS:-}"
WORKTREES=1

while [ $# -gt 0 ]; do
  case "$1" in
    --roots) ROOTS="${2:-}"; shift 2 ;;
    --extra) EXTRA="${2:-}"; shift 2 ;;
    --top) TOP="${2:-12}"; shift 2 ;;
    --idle-hours) IDLE_HOURS="${2:-8}"; shift 2 ;;
    --no-worktrees) WORKTREES=0; shift ;;
    -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "scan.sh: unknown option: $1" >&2; exit 2 ;;
  esac
done

case "$TOP$IDLE_HOURS" in *[!0-9]*) echo "scan.sh: --top and --idle-hours need whole numbers" >&2; exit 2 ;; esac
IDLE_MIN=$((IDLE_HOURS * 60))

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
section() { printf '\n== %s\n' "$1"; }
size_kb() { du -sk "$1" 2>/dev/null | awk 'NR==1{print $1}'; }
hr() { awk -v k="${1:-0}" 'BEGIN{ if (k>=1048576) printf "%.1f GB", k/1048576; else if (k>=1024) printf "%.0f MB", k/1024; else printf "%d KB", k }'; }
free_kb() { df -Pk "$HOME" 2>/dev/null | awk 'NR==2{print $4}'; }

# Print "size<TAB>label" rows for a list of "label|path" lines on stdin, largest first.
measure_rows() {
  while IFS='|' read -r label path; do
    [ -n "$path" ] && [ -e "$path" ] || continue
    kb=$(size_kb "$path"); [ -n "$kb" ] || continue
    printf '%s\t%s\t%s\n' "$kb" "$label" "$path"
  done | sort -rn | while IFS="$(printf '\t')" read -r kb label path; do
    printf '%10s  %-34s %s\n' "$(hr "$kb")" "$label" "$path"
  done
}

# Largest children of a folder.
breakdown() {
  dir="$1"; [ -d "$dir" ] || return 0
  section "Largest items in $dir"
  for child in "$dir"/* "$dir"/.[!.]*; do
    [ -e "$child" ] || continue
    kb=$(size_kb "$child"); [ -n "$kb" ] || continue
    printf '%s\t%s\n' "$kb" "$child"
  done | sort -rn | head -n "$TOP" | while IFS="$(printf '\t')" read -r kb child; do
    printf '%10s  %s\n' "$(hr "$kb")" "$child"
  done
}

# ---------------------------------------------------------------- free space
section "Free space"
df -Pk "$HOME" 2>/dev/null | awk 'NR==2{printf "free: %.1f GB of %.1f GB (volume holding the home folder)\n", $4/1048576, $2/1048576}'
echo "free_kb=$(free_kb)"

# ----------------------------------------------------------- known consumers
section "Known space consumers"
BREW_CACHE=""; have brew && BREW_CACHE=$(brew --cache 2>/dev/null)
PNPM_STORE=""; have pnpm && PNPM_STORE=$(pnpm store path 2>/dev/null)
{
cat <<EOF
Xcode DerivedData|$HOME/Library/Developer/Xcode/DerivedData
Xcode Archives|$HOME/Library/Developer/Xcode/Archives
Xcode iOS DeviceSupport|$HOME/Library/Developer/Xcode/iOS DeviceSupport
Xcode watchOS DeviceSupport|$HOME/Library/Developer/Xcode/watchOS DeviceSupport
Xcode tvOS DeviceSupport|$HOME/Library/Developer/Xcode/tvOS DeviceSupport
Xcode visionOS DeviceSupport|$HOME/Library/Developer/Xcode/visionOS DeviceSupport
Xcode Previews|$HOME/Library/Developer/Xcode/UserData/Previews
Simulator devices|$HOME/Library/Developer/CoreSimulator/Devices
Simulator caches|$HOME/Library/Developer/CoreSimulator/Caches
Gradle caches|$HOME/.gradle/caches
Gradle wrapper dists|$HOME/.gradle/wrapper/dists
Android emulators (AVD)|$HOME/.android/avd
Android SDK (macOS)|$HOME/Library/Android/sdk
Android SDK (Linux)|$HOME/Android/Sdk
User caches (macOS)|$HOME/Library/Caches
User caches (~/.cache)|$HOME/.cache
Homebrew cache|$BREW_CACHE
npm cache|$HOME/.npm
pnpm store|$PNPM_STORE
Yarn cache|$HOME/Library/Caches/Yarn
Bun cache|$HOME/.bun/install/cache
pip cache|$HOME/Library/Caches/pip
uv cache|$HOME/.cache/uv
Cargo registry|$HOME/.cargo/registry
Rust toolchains|$HOME/.rustup/toolchains
Go module cache|$HOME/go/pkg/mod
Go build cache|$HOME/Library/Caches/go-build
CocoaPods cache|$HOME/Library/Caches/CocoaPods
CocoaPods spec repos|$HOME/.cocoapods/repos
SwiftPM cache|$HOME/Library/Caches/org.swift.swiftpm
Maven repository|$HOME/.m2/repository
Dart pub cache|$HOME/.pub-cache
Playwright browsers|$HOME/Library/Caches/ms-playwright
Hugging Face cache|$HOME/.cache/huggingface
Colima|$HOME/.colima
OrbStack|$HOME/.orbstack
Trash|$HOME/.Trash
EOF
old_ifs=$IFS; IFS=:
for p in $EXTRA; do [ -n "$p" ] && printf 'extra|%s\n' "$p"; done
IFS=$old_ifs
} | measure_rows

breakdown "$HOME/Library/Caches"
breakdown "$HOME/.cache"
breakdown "$HOME/Library/Developer/Xcode/DerivedData"
breakdown "$HOME/Library/Developer/Xcode/iOS DeviceSupport"
breakdown "$HOME/.gradle/caches"
breakdown "$HOME/.gradle/wrapper/dists"

# ---------------------------------------------------------------- simulators
if have xcrun && [ -d "$HOME/Library/Developer/CoreSimulator/Devices" ]; then
  section "iOS simulators: size | state | name | UDID"
  # Lines look like: "    Device Name (UDID) (Shutdown)".
  xcrun simctl list devices 2>/dev/null |
    sed -n 's/^ *\(.*\) (\([0-9A-F-]\{36\}\)) (\([A-Za-z ]*\)).*$/\2|\3|\1/p' |
    while IFS='|' read -r udid state name; do
      dev="$HOME/Library/Developer/CoreSimulator/Devices/$udid"
      [ -d "$dev" ] || continue
      kb=$(size_kb "$dev")
      echo "${kb:-0}|$state|$name|$udid"
    done | sort -t'|' -k1,1 -rn | head -n "$TOP" | while IFS='|' read -r kb state name udid; do
      echo "$(hr "$kb") | $state | $name | $udid"
    done
  unavailable=$(xcrun simctl list devices unavailable 2>/dev/null | grep -cE '\([0-9A-F-]{36}\)')
  echo "unavailable simulators: $unavailable"
  section "Simulator runtimes"
  xcrun simctl runtime list 2>/dev/null | head -n 30
fi

# ------------------------------------------------------------------- Android
if [ -d "$HOME/.android/avd" ]; then
  section "Android emulators (size, state, name)"
  running=$(ps -Ao command= 2>/dev/null | grep -E 'qemu-system|emulator.* (-avd |@)' | grep -v grep)
  for ini in "$HOME/.android/avd"/*.ini; do
    [ -f "$ini" ] || continue
    name=$(basename "$ini" .ini)
    path=$(sed -n 's/^path=//p' "$ini" | head -1)
    if [ -d "$path" ]; then
      state=stopped; grep -qF -- "$name" <<< "$running" && state=running
      image=$(sed -n 's/^image\.sysdir\.1=//p' "$path/config.ini" 2>/dev/null | head -1)
      kb=$(size_kb "$path"); [ "${kb:-0}" -gt 8 ] || state=empty
      printf '%10s  %-8s %-34s %s\n' "$(hr "$kb")" "$state" "$name" "$image"
    else
      printf '%10s  %-8s %-34s %s\n' "-" "dead" "$name" "(registration without a folder)"
    fi
  done
  for sdk in "$HOME/Library/Android/sdk" "$HOME/Android/Sdk"; do
    [ -d "$sdk/system-images" ] || continue
    section "Android system images (\"unused\" = no emulator config points at it)"
    for img in "$sdk"/system-images/*/*/*/; do
      [ -d "$img" ] || continue
      rel=${img#"$sdk"/}; rel=${rel%/}
      used=unused; grep -qsF "$rel" "$HOME"/.android/avd/*.avd/config.ini 2>/dev/null && used=used
      printf '%10s  %-7s %s\n' "$(hr "$(size_kb "$img")")" "$used" "$rel"
    done
  done
fi

# -------------------------------------------------------------------- Docker
if have docker; then
  section "Docker"
  # The docker CLI can hang when its daemon is not running, so probe it with a time limit first.
  docker info >/dev/null 2>&1 & cmd_pid=$!
  ( sleep 10; kill "$cmd_pid" 2>/dev/null ) >/dev/null 2>&1 & watch_pid=$!
  if wait "$cmd_pid" 2>/dev/null; then
    docker system df 2>&1 | head -n 8
  else
    echo "the Docker daemon is not running"
  fi
  kill "$watch_pid" 2>/dev/null
  wait "$watch_pid" 2>/dev/null
fi

# ------------------------------------------------------ git worktrees/builds
if [ "$WORKTREES" = 1 ] && have git; then
  if [ -z "$ROOTS" ]; then
    for d in Developer Projects Code src dev work repos git workspace AndroidStudioProjects StudioProjects XcodeProjects; do
      [ -d "$HOME/$d" ] && ROOTS="${ROOTS:+$ROOTS:}$HOME/$d"
    done
  fi
  section "Git repositories and worktrees under: ${ROOTS:-(no project roots found; pass --roots)}"
  echo "columns: total size, git-ignored build output, state, path"
  echo "state: dirty=N uncommitted or untracked files | merged/unmerged vs the default branch | locked | active = written in the last ${IDLE_HOURS}h"
  repos=$(
    old_ifs=$IFS; IFS=:
    for r in $ROOTS; do
      [ -d "$r" ] || continue
      find "$r" -maxdepth 4 \( -name node_modules -o -name build -o -name .build -o -name Pods -o -name DerivedData -o -name target \) -prune -o -name .git -print -prune 2>/dev/null
    done | while IFS= read -r g; do
      top=$(dirname "$g")
      ( cd "$top" 2>/dev/null && c=$(git rev-parse --git-common-dir 2>/dev/null) && cd "$c" 2>/dev/null && pwd -P )
    done | sort -u
    IFS=$old_ifs
  )
  printf '%s\n' "$repos" | while IFS= read -r common; do
    [ -n "$common" ] || continue
    def=$(git --git-dir="$common" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')
    if [ -z "$def" ]; then
      for b in main master; do
        git --git-dir="$common" show-ref -q --verify "refs/heads/$b" 2>/dev/null && { def=$b; break; }
      done
    fi
    printf '\nrepository: %s (default branch: %s)\n' "${common%/.git}" "${def:-unknown}"
    wt=""; head_sha=""; locked=""
    flush() {
      [ -n "$wt" ] && [ -d "$wt" ] || return 0
      dirty=$(git -C "$wt" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
      merged=unknown
      if [ -n "$def" ] && [ -n "$head_sha" ]; then
        if git --git-dir="$common" merge-base --is-ancestor "$head_sha" "$def" 2>/dev/null; then merged=merged; else merged=unmerged; fi
      fi
      activity=idle
      [ -n "$(find "$wt" -name .git -prune -o -type f -mmin -"$IDLE_MIN" -print -quit 2>/dev/null)" ] && activity=active
      build_kb=$(
        find "$wt" -maxdepth 3 -type d \( -name build -o -name .build -o -name .gradle -o -name .kotlin -o -name .cxx -o -name DerivedData -o -name node_modules -o -name target -o -name .next -o -name .turbo -o -name Pods -o -name .dart_tool \) -prune -print 2>/dev/null |
        while IFS= read -r b; do
          git -C "$wt" check-ignore -q "$b" 2>/dev/null && size_kb "$b"
        done | awk '{s+=$1} END{print s+0}'
      )
      printf '%10s %10s  dirty=%s %s%s %s  %s\n' "$(hr "$(size_kb "$wt")")" "$(hr "$build_kb")" "$dirty" "$merged" "${locked:+ locked}" "$activity" "$wt"
    }
    git --git-dir="$common" worktree list --porcelain 2>/dev/null | {
      while IFS= read -r line; do
        case "$line" in
          "worktree "*) flush; wt=${line#worktree }; head_sha=""; locked="" ;;
          "HEAD "*) head_sha=${line#HEAD } ;;
          locked*) locked=1 ;;
        esac
      done
      flush
    }
  done
  echo
  echo "note: a main checkout's size includes any worktrees nested inside it."
fi

# ------------------------------------------------------------- in use right now
section "Build, test and device processes running now (leave their data alone)"
ps -Ao pid=,etime=,command= 2>/dev/null |
  grep -E '(^|/| )xcodebuild( |$)|Xcode[^/]*\.app/Contents/MacOS/Xcode|Simulator\.app|GradleDaemon|gradlew|qemu-system|emulator.* -avd|swift-build|swift-frontend|(^|/| )(cargo|uv|uvx|pip|pip3|npm|npx|pnpm|yarn|bun|brew|pod|docker) ' |
  grep -v -E 'grep|scan\.sh' | cut -c1-170 | head -n 40
[ "$(uname)" = Darwin ] && have xcrun && {
  echo "booted simulators: $(xcrun simctl list devices booted 2>/dev/null | grep -c Booted)"
}

# ------------------------------------------------------------------- extras
section "Other things that hold disk space"
if [ "$(uname)" = Darwin ]; then
  have tmutil && echo "Time Machine local snapshots: $(tmutil listlocalsnapshots / 2>/dev/null | grep -c 'com.apple')"
  echo "swap: $(sysctl -n vm.swapusage 2>/dev/null)"
fi
echo
echo "scan finished. Nothing was changed."
