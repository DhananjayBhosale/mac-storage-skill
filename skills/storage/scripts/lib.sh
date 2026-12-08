# shellcheck shell=bash disable=SC2034 # the variables set here are used by the scripts that source this file
# lib.sh - helpers shared by scan.sh and clean.sh. Source it; do not run it.
# It defines functions and path variables only. It changes nothing on disk.

STORAGE_SKILL_VERSION=0.2.0

# The operating system decides which cache folders exist. STORAGE_SKILL_OS lets
# the tests run the macOS or the Linux rules on any machine.
STORAGE_OS=${STORAGE_SKILL_OS:-$(uname -s)}
case "$STORAGE_OS" in Darwin) IS_MAC=1 ;; *) IS_MAC=0 ;; esac

have() {
  command -v "$1" >/dev/null 2>&1 || return 1
  # On macOS, /usr/bin/git, python3 and xcrun are stubs that open an installer
  # window when the Xcode command line tools are missing. Do not call them then.
  case "$(command -v "$1")" in
    /usr/bin/git|/usr/bin/python3|/usr/bin/xcrun)
      [ "$(uname -s)" != Darwin ] || xcode-select -p >/dev/null 2>&1 || return 1 ;;
  esac
  return 0
}

size_kb() { du -sk "$1" 2>/dev/null | awk 'NR==1{print $1}'; }
free_kb() { df -Pk "$HOME" 2>/dev/null | awk 'NR==2{print $4}'; }
disk_kb() { df -Pk "$HOME" 2>/dev/null | awk 'NR==2{print $2}'; }
hr() { awk -v k="${1:-0}" 'BEGIN{ if (k>=1048576) printf "%.1f GB", k/1048576; else if (k>=1024) printf "%.0f MB", k/1024; else printf "%d KB", k }'; }
# Modification time in seconds. GNU stat first, then BSD stat.
mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null; }
is_uint() { case "$1" in ''|*[!0-9]*) return 1 ;; esac; }

# with_timeout SECONDS COMMAND... - run a command, stop it after SECONDS.
# Returns the command's exit status (143 when it was stopped). stdin is /dev/null.
with_timeout() {
  _t=$1; shift
  "$@" </dev/null & _cmd=$!
  (
    # Setting a trap in a subshell can bring back the parent's EXIT trap
    # (bash 5 on Linux), which would run the caller's cleanup here. Clear it.
    trap - EXIT
    trap 'kill "$_sleep" 2>/dev/null; exit 0' TERM
    sleep "$_t" & _sleep=$!
    wait "$_sleep"
    # Stop the command's own child processes too (one level), then the command.
    pkill -TERM -P "$_cmd" 2>/dev/null
    kill "$_cmd" 2>/dev/null
  ) >/dev/null 2>&1 &
  _watch=$!
  wait "$_cmd" 2>/dev/null; _rc=$?
  kill "$_watch" 2>/dev/null; wait "$_watch" 2>/dev/null
  return "$_rc"
}

# ------------------------------------------------------------------ locations
# Only absolute settings are used; anything else falls back to the default.
abs_or() { case "${1:-}" in /?*) printf '%s' "${1%/}" ;; *) printf '%s' "$2" ;; esac; }

set_paths() {
  # The XDG cache folder is only trusted inside the home folder, because the
  # cleaner may delete inside it.
  XDG_CACHE="$HOME/.cache"
  case "${XDG_CACHE_HOME:-}" in "$HOME"/?*) XDG_CACHE=${XDG_CACHE_HOME%/} ;; esac
  if [ "$IS_MAC" = 1 ]; then
    USER_CACHE="$HOME/Library/Caches"
    TRASH="$HOME/.Trash"
    ANDROID_SDK=$(abs_or "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}" "$HOME/Library/Android/sdk")
  else
    USER_CACHE="$XDG_CACHE"
    TRASH="$(abs_or "${XDG_DATA_HOME:-}" "$HOME/.local/share")/Trash"
    ANDROID_SDK=$(abs_or "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}" "$HOME/Android/Sdk")
  fi
  GRADLE_HOME=$(abs_or "${GRADLE_USER_HOME:-}" "$HOME/.gradle")
  AVD_HOME=$(abs_or "${ANDROID_AVD_HOME:-}" "$(abs_or "${ANDROID_USER_HOME:-}" "$HOME/.android")/avd")
  XCODE="$HOME/Library/Developer/Xcode"
  SIM_DEVICES="$HOME/Library/Developer/CoreSimulator/Devices"
  SIM_CACHES="$HOME/Library/Developer/CoreSimulator/Caches"
}

# Tool caches that rebuild or download again on their own, by folder name. They
# are looked for in both the macOS and the XDG cache folders.
DEV_CACHE_NAMES="electron electron-builder node-gyp pnpm typescript"

# phys PATH - print PATH with every symbolic link resolved (the folder itself for a
# folder, its parent folder for anything else). Fails when it cannot be resolved.
phys() {
  if [ -d "$1" ]; then (cd "$1" 2>/dev/null && pwd -P)
  else _pd=$(cd "$(dirname "$1")" 2>/dev/null && pwd -P) || return 1; printf '%s/%s\n' "$_pd" "$(basename "$1")"
  fi
}

# child_or_below DIR PATH - true when PATH is inside DIR, at any depth.
child_or_below() { case "$2" in "$1"/?*) return 0 ;; esac; return 1; }

# child_of DIR PATH - true when PATH is exactly DIR/<one name>.
child_of() {
  case "$2" in "$1"/?*) ;; *) return 1 ;; esac
  case "${2#"$1"/}" in */*) return 1 ;; esac
  return 0
}

# allowed_path PATH - the only places the cleaner may delete from.
# Each rule names one level below a known cache folder, never the folder itself.
allowed_path() {
  _p=$1
  case "$_p" in
    /*) ;; *) return 1 ;;
  esac
  case "$_p" in
    *"/../"*|*"/.."|*"/./"*|*"/."|*"//"*) return 1 ;;
  esac
  child_of "$HOME/.npm/_npx" "$_p" && return 0
  for _root in "$USER_CACHE" "$XDG_CACHE"; do
    for _name in $DEV_CACHE_NAMES; do
      [ "$_p" = "$_root/$_name" ] && return 0
    done
  done
  [ "$IS_MAC" = 1 ] || return 1
  child_of "$XCODE/DerivedData" "$_p" && return 0
  case "$_p" in
    "$XCODE"/*" DeviceSupport"/?*)
      _ds=${_p%/*}
      child_of "$XCODE" "$_ds" && child_of "$_ds" "$_p" && return 0 ;;
  esac
  child_of "$SIM_CACHES" "$_p" && return 0
  case "$_p" in
    "$SIM_DEVICES"/*/data/Library/Caches/com.apple.coresymbolicationd)
      _dev=${_p%/data/Library/Caches/com.apple.coresymbolicationd}
      child_of "$SIM_DEVICES" "$_dev" && return 0 ;;
  esac
  case "$_p" in
    "$USER_CACHE/org.swift.swiftpm"|"$USER_CACHE/com.apple.dt.Xcode") return 0 ;;
  esac
  # Leftover downloads of app updaters.
  if child_of "$USER_CACHE" "$_p"; then
    case "${_p##*/}" in ?*-updater|?*.ShipIt) return 0 ;; esac
  fi
  case "$_p" in
    "$USER_CACHE"/*/org.sparkle-project.Sparkle)
      child_of "$USER_CACHE" "${_p%/org.sparkle-project.Sparkle}" && return 0 ;;
  esac
  return 1
}

# ----------------------------------------------------------------------- JSON
# Records are kept as tab-separated lines. clean_field makes a value safe for that.
clean_field() {
  _v=${1//$'\t'/ }
  _v=${_v//$'\n'/ }
  printf '%s' "${_v//$'\r'/ }"
}

# json_str VALUE - print VALUE as a JSON string (tabs and line breaks become spaces).
json_str() { printf '%s\n' "$(clean_field "$1")" | json_awk_str | tr -d '\n'; }
json_awk_str() {
  awk 'BEGIN{ for (i = 1; i < 32; i++) ctl[sprintf("%c", i)] = sprintf("\\u%04x", i) }
  { s = $0; out = ""
    for (i = 1; i <= length(s); i++) { c = substr(s, i, 1)
      if (c == "\\") out = out "\\\\"; else if (c == "\"") out = out "\\\""; else if (c in ctl) out = out ctl[c]; else out = out c }
    printf "\"%s\"\n", out }'
}

# json_array FILE "name:type ..." - print the tab-separated rows of FILE as a JSON
# array of objects. Types: s string, n number (empty = null), b boolean (1 = true).
json_array() {
  if [ ! -s "$1" ]; then printf '[]'; return 0; fi
  awk -F'\t' -v spec="$2" '
  BEGIN { n = split(spec, f, " ")
          for (i = 1; i <= n; i++) { split(f[i], p, ":"); name[i] = p[1]; typ[i] = p[2] }
          for (i = 1; i < 32; i++) ctl[sprintf("%c", i)] = sprintf("\\u%04x", i)
          printf "[" }
  function esc(s,   i, c, out) { out = ""
    for (i = 1; i <= length(s); i++) { c = substr(s, i, 1)
      if (c == "\\") out = out "\\\\"; else if (c == "\"") out = out "\\\""; else if (c in ctl) out = out ctl[c]; else out = out c }
    return "\"" out "\"" }
  { printf "%s{", (NR > 1 ? "," : "")
    for (i = 1; i <= n; i++) {
      v = $i
      if (typ[i] == "n") v = (v ~ /^-?[0-9]+$/) ? v + 0 : "null"
      else if (typ[i] == "b") v = (v == "1") ? "true" : "false"
      else v = esc(v)
      printf "%s\"%s\":%s", (i > 1 ? "," : ""), name[i], v }
    printf "}" }
  END { printf "]" }' "$1"
}

# json_lines FILE - print each line of FILE as a JSON array of strings.
json_lines() {
  if [ ! -s "$1" ]; then printf '[]'; return 0; fi
  printf '['
  json_awk_str < "$1" | awk 'NR>1{printf ","} {printf "%s", $0}'
  printf ']'
}

json_num() { if is_uint "${1:-}"; then printf '%s' "$1"; else printf 'null'; fi; }
