#!/usr/bin/env bash
# evict_item.swift compiles, needs at least one path, and refuses a file that
# is not in a cloud folder, naming it on stderr. Nothing is evicted: the only
# file it is pointed at is a local temp file. Skipped off macOS or without swiftc.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ "$(uname -s)" != Darwin ]] || ! command -v swiftc > /dev/null 2>&1; then
  echo "skipped: needs macOS and swiftc"
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc -O -o "$tmp/evict-item" "$REPO_ROOT/evict_item.swift"

failures=0
status=0
"$tmp/evict-item" 2> "$tmp/err" || status=$?
if [[ "$status" -ne 64 ]] || ! grep -qF "usage: evict-item" "$tmp/err"; then
  echo "FAIL [no arguments]: exit $status"
  failures=$((failures + 1))
fi

: > "$tmp/local file"
status=0
"$tmp/evict-item" "$tmp/local file" 2> "$tmp/err" || status=$?
if [[ "$status" -ne 1 ]] || ! grep -qF "$tmp/local file: " "$tmp/err"; then
  echo "FAIL [local file refused]: exit $status"
  cat "$tmp/err"
  failures=$((failures + 1))
fi
[[ -e "$tmp/local file" ]] || {
  echo "FAIL [local file kept]"
  failures=$((failures + 1))
}

if [[ "$failures" -ne 0 ]]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all checks passed"
