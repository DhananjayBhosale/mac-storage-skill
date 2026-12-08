#!/usr/bin/env bash
# clean-tools.sh - the package manager and Docker targets of clean.sh.
# clean.sh loads this file. Do not run it on its own: it relies on the guards,
# the dry-run switch and the helper functions that clean.sh sets up.

if [ -z "${TARGETS:-}" ] || [ -z "${WORK:-}" ]; then
  echo "clean-tools.sh: run clean.sh instead" >&2
  exit 2
fi

TARGET=brew
if wanted "$TARGET" && have brew; then
  if proc_running '(^|/| )brew(\.rb)? (install|upgrade|reinstall|update|fetch|bundle|cleanup)'; then
    say "skipped, Homebrew is working right now"
  else
    run_cmd "brew cleanup -s" "$(brew --cache 2>/dev/null)" brew cleanup -s
  fi
fi

TARGET=npm
if wanted "$TARGET" && have npm && [ -d "$HOME/.npm/_cacache" ]; then
  if proc_running '(^|/| )npm(-cli\.js)? (install|ci|i|update|cache)( |$)'; then
    say "skipped, npm is installing right now"
  else
    run_cmd "npm cache clean --force" "$HOME/.npm/_cacache" npm cache clean --force
  fi
fi

TARGET=pnpm
if wanted "$TARGET" && have pnpm; then
  if proc_running '(^|/| )pnpm(\.c?js)? (install|i|add|update|up|store)( |$)'; then
    say "skipped, pnpm is installing right now"
  else
    run_cmd "pnpm store prune (removes only packages no project links to)" "$(pnpm store path 2>/dev/null)" pnpm store prune
  fi
fi

TARGET=yarn
if wanted "$TARGET" && have yarn && [ -d "$HOME/Library/Caches/Yarn" ]; then
  if proc_running '(^|/| )yarn( |$)|yarn\.js'; then
    say "skipped, yarn is running"
  else
    run_cmd "yarn cache clean" "$HOME/Library/Caches/Yarn" yarn cache clean
  fi
fi

TARGET=bun
if wanted "$TARGET" && have bun && [ -d "$HOME/.bun/install/cache" ]; then
  if proc_running '(^|/| )bun (install|i|add|update|pm)( |$)'; then
    say "skipped, bun is installing right now"
  else
    run_cmd "bun pm cache rm" "$HOME/.bun/install/cache" bun pm cache rm
  fi
fi

TARGET=pip
if wanted "$TARGET" && have python3 && python3 -m pip --version >/dev/null 2>&1; then
  pip_dir=$(python3 -m pip cache dir 2>/dev/null)
  if proc_running '(^|/| )pip3? (install|cache)|-m pip (install|cache)'; then
    say "skipped, pip is installing right now"
  elif [ -n "$pip_dir" ] && [ -d "$pip_dir" ]; then
    run_cmd "pip cache purge" "$pip_dir" python3 -m pip cache purge
  fi
fi

TARGET=uv
if wanted "$TARGET" && have uv; then
  uv_dir=$(uv cache dir 2>/dev/null)
  if [ -n "$uv_dir" ] && [ -d "$uv_dir" ]; then
    # uv tools read their files from this cache. If uv is busy, remove unused entries only.
    if proc_running '(^|/| )uvx? ' || { [ "$OPEN_CHECK" = 1 ] && is_open "$uv_dir"; }; then
      CMD_TIMEOUT=120 run_cmd "uv cache prune (uv is in use, so only unused entries)" "$uv_dir" uv cache prune
    else
      run_cmd "uv cache clean" "$uv_dir" uv cache clean
    fi
  fi
fi

TARGET=cocoapods
if wanted "$TARGET" && have pod && [ -d "$HOME/Library/Caches/CocoaPods" ]; then
  if proc_running '(^|/| )pod (install|update|cache)( |$)'; then
    say "skipped, CocoaPods is installing right now"
  else
    run_cmd "pod cache clean --all" "$HOME/Library/Caches/CocoaPods" pod cache clean --all
  fi
fi

TARGET=go-build
if wanted "$TARGET" && have go; then
  go_dir=$(go env GOCACHE 2>/dev/null)
  if proc_running '(^|/| )go (build|test|run|install|vet|clean)( |$)'; then
    say "skipped, a Go build is running"
  elif [ -n "$go_dir" ] && [ -d "$go_dir" ]; then
    run_cmd "go clean -cache" "$go_dir" go clean -cache
  fi
fi

TARGET=docker
if wanted "$TARGET" && have docker; then
  docker info >/dev/null 2>&1 & cmd_pid=$!
  ( sleep 10; kill "$cmd_pid" 2>/dev/null ) >/dev/null 2>&1 & watch_pid=$!
  if wait "$cmd_pid" 2>/dev/null; then
    kill "$watch_pid" 2>/dev/null; wait "$watch_pid" 2>/dev/null
    run_cmd "docker builder prune -f (build cache)" "" docker builder prune -f
    run_cmd "docker image prune -f (dangling images only)" "" docker image prune -f
  else
    kill "$watch_pid" 2>/dev/null; wait "$watch_pid" 2>/dev/null
    say "skipped, the Docker daemon is not running"
  fi
fi
