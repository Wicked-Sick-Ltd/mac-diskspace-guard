#!/usr/bin/env bash
# cloudspace_report.sh sizes cloud clients' local cache folders as "Cache"
# rows, skips ones that do not exist, and takes the list from the config file.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO_ROOT/cloudspace_report.sh"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

home="$tmp/home"
cloudkit="$home/Library/Caches/CloudKit"
drivefs="$home/Library/Application Support/Google/DriveFS"
custom="$home/My Cache"
mkdir -p "$cloudkit" "$drivefs" "$custom" "$home/.config/mac-diskspace-guard"
: > "$cloudkit/a"
: > "$drivefs/a"
: > "$drivefs/b"
: > "$custom/a"

failures=0
run_report() {
  : > "$tmp/report.log"
  HOME="$home" LOGFILE="$tmp/report.log" bash "$SCRIPT" > /dev/null 2>&1 || {
    echo "FAIL [$1]: cloudspace_report.sh exited non-zero"
    failures=$((failures + 1))
  }
}
expect_row() {
  if ! grep -qxF "$2" "$tmp/report.log"; then
    echo "FAIL [$1]: missing row: $2"
    failures=$((failures + 1))
  fi
}
expect_no() {
  if grep -qF "$2" "$tmp/report.log"; then
    echo "FAIL [$1]: unexpected row for: $2"
    failures=$((failures + 1))
  fi
}

run_report defaults
expect_row defaults "Cache,$cloudkit,0,1"
expect_row defaults "Cache,$drivefs,0,2"
expect_no defaults "Library/Application Support/Dropbox"
expect_no defaults "$custom"

# shellcheck disable=SC2016
printf '%s\n' 'CLOUD_CACHE_DIRS=("$HOME/My Cache")' > "$home/.config/mac-diskspace-guard/config"
run_report config
expect_row config "Cache,$custom,0,1"
expect_no config "$cloudkit"

printf '%s\n' 'CLOUD_CACHE_DIRS=()' > "$home/.config/mac-diskspace-guard/config"
run_report empty
expect_no empty "Cache,"

if [[ "$failures" -ne 0 ]]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all checks passed"
