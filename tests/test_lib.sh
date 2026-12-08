#!/usr/bin/env bash
# Unit tests for skills/storage/scripts/lib.sh: the delete allow-list, JSON output and timeouts.

# shellcheck source=helpers.sh
. "$(dirname "$0")/helpers.sh"

load_lib() { # OS
  # shellcheck source=../skills/storage/scripts/lib.sh
  STORAGE_SKILL_OS=$1 . "$SCRIPTS/lib.sh"
  set_paths
}
allowed() { if allowed_path "$1"; then ok "allowed ($STORAGE_OS): ${1#"$HOME"/}"; else bad "should be allowed ($STORAGE_OS): $1"; fi; }
refused() { if allowed_path "$1"; then bad "should be refused ($STORAGE_OS): $1"; else ok "refused ($STORAGE_OS): ${1#"$HOME"/}"; fi; }

echo "-- allow-list on macOS"
HOME=/Users/tester
unset XDG_CACHE_HOME GRADLE_USER_HOME ANDROID_HOME ANDROID_SDK_ROOT ANDROID_AVD_HOME ANDROID_USER_HOME
load_lib Darwin
X="$HOME/Library/Developer/Xcode"
allowed "$X/DerivedData/App-abc"
allowed "$X/iOS DeviceSupport/iPhone18,2 27.0 (A)"
allowed "$X/watchOS DeviceSupport/Watch7,1 11.0 (B)"
allowed "$HOME/Library/Developer/CoreSimulator/Caches/dyld"
allowed "$HOME/Library/Developer/CoreSimulator/Devices/AAAA-1111/data/Library/Caches/com.apple.coresymbolicationd"
allowed "$HOME/Library/Caches/electron"
allowed "$HOME/Library/Caches/org.swift.swiftpm"
allowed "$HOME/Library/Caches/com.apple.dt.Xcode"
allowed "$HOME/Library/Caches/some-app-updater"
allowed "$HOME/Library/Caches/com.example.App.ShipIt"
allowed "$HOME/Library/Caches/com.example.App/org.sparkle-project.Sparkle"
allowed "$HOME/.cache/node-gyp"
allowed "$HOME/.npm/_npx/0123abcd"
refused "$X/DerivedData"
refused "$X/DerivedData/App-abc/Build"
refused "$X/Archives/2026-01-01"
refused "$X/iOS DeviceSupport"
refused "$X/nested/iOS DeviceSupport/iPhone 1"
refused "$HOME/Library/Caches"
refused "$HOME/Library/Caches/SomeApp"
refused "$HOME/Library/Caches/-updater"
refused "$HOME/Library/Caches/a/b-updater"
refused "$HOME/Library/Caches/a/b/org.sparkle-project.Sparkle"
refused "$HOME/Library/Caches/electron/../../../Documents"
refused "$HOME/Library/Caches/../Documents"
refused "$HOME/Library/Caches//electron"
refused "$HOME/Library/Caches/./electron"
refused "$HOME/Library/Developer/CoreSimulator/Devices/AAAA-1111"
refused "$HOME/Library/Developer/CoreSimulator/Devices/A/B/data/Library/Caches/com.apple.coresymbolicationd"
refused "$HOME/.npm/_npx"
refused "$HOME/.npm/_cacache/x"
refused "$HOME/Documents/electron"
refused "$HOME"
refused "/"
refused "/etc/electron"
refused "Library/Caches/electron"
refused "/Users/other/Library/Caches/electron"

echo "-- allow-list on Linux"
load_lib Linux
allowed "$HOME/.cache/electron"
allowed "$HOME/.cache/pnpm"
allowed "$HOME/.npm/_npx/abc"
refused "$HOME/Library/Caches/electron"
refused "$HOME/Library/Developer/Xcode/DerivedData/App"
refused "$HOME/.cache/some-app-updater"
refused "$HOME/.cache/uv"
XDG_CACHE_HOME=/var/tmp/cache load_lib Linux
check "an XDG cache folder outside the home folder is ignored" [ "$XDG_CACHE" = "$HOME/.cache" ]
refused "/var/tmp/cache/electron"
XDG_CACHE_HOME="$HOME/xdg" load_lib Linux
allowed "$HOME/xdg/electron"
check "Android SDK default on Linux" [ "$ANDROID_SDK" = "$HOME/Android/Sdk" ]
ANDROID_HOME=relative/sdk load_lib Linux
check "a relative ANDROID_HOME is ignored" [ "$ANDROID_SDK" = "$HOME/Android/Sdk" ]
GRADLE_USER_HOME=/opt/gradle/ load_lib Linux
check "GRADLE_USER_HOME is used" [ "$GRADLE_HOME" = /opt/gradle ]
unset XDG_CACHE_HOME GRADLE_USER_HOME ANDROID_HOME

echo "-- helpers"
check "child_of accepts one level" child_of /a/b /a/b/c
check "child_of rejects two levels" not child_of /a/b /a/b/c/d
check "child_of rejects the folder itself" not child_of /a/b /a/b
check "hr formats GB" [ "$(hr 1572864)" = "1.5 GB" ]
check "hr formats MB" [ "$(hr 2048)" = "2 MB" ]
check "is_uint rejects text" not is_uint 1a
start=$(date +%s)
with_timeout 1 sleep 20; rc=$?; took=$(( $(date +%s) - start ))
check "with_timeout stops a slow command" [ "$rc" != 0 ]
check "with_timeout stops it on time" [ "$took" -lt 10 ]
with_timeout 5 true; rc=$?
check "with_timeout passes a fast command's status" [ "$rc" = 0 ]
with_timeout 5 sh -c 'exit 7'; rc=$?
check "with_timeout passes a failing status" [ "$rc" = 7 ]
( trap 'touch "$OUT/exit-trap-ran"' EXIT; with_timeout 5 true; with_timeout 1 sleep 5; trap - EXIT )
check "with_timeout never runs the caller's EXIT trap" [ ! -e "$OUT/exit-trap-ran" ]

if [ "$HAVE_JQ" = 1 ]; then
  echo "-- JSON"
  weird=$(printf 'a "quoted" \\ back\\slash \001 ctl')
  check "json_str escapes quotes, backslashes and control characters" \
    [ "$(json_str "$weird" | jq -r .)" = "$(printf 'a "quoted" \\ back\\slash \001 ctl')" ]
  printf 'x\t12\t1\n"y\\"\t\t0\n' > "$OUT/rows"
  json_array "$OUT/rows" "name:s kb:n used:b" > "$OUT/last"
  check "json_array is valid JSON" json_ok "$OUT/last"
  check "json_array types numbers, nulls and booleans" jqt '.[0].kb == 12 and .[1].kb == null and .[0].used == true and .[1].used == false'
  check "json_array escapes strings" [ "$(jq -r '.[1].name' "$OUT/last")" = '"y\"' ]
  : > "$OUT/empty"
  check "json_array of nothing is []" [ "$(json_array "$OUT/empty" "a:s")" = "[]" ]
  printf 'one\ntwo "2"\n' > "$OUT/lines"
  json_lines "$OUT/lines" > "$OUT/last"
  check "json_lines makes a string array" jqt '. == ["one", "two \"2\""]'
else
  echo "-- JSON tests skipped: jq is not installed"
fi

finish
