#!/usr/bin/env bash
# Default SKIP_PATTERNS must keep files inside a skipped folder and still
# select a sibling outside it. find -path matches the whole path, so a
# pattern that names only the directory matches no -type f entry.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO_ROOT/cloudspace_evict.sh"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

home="$tmp/home"
cloud="$home/Library/CloudStorage/GoogleDrive-a"
icloud="$home/Library/Mobile Documents/com~apple~CloudDocs"
mkdir -p "$tmp/bin" "$cloud/.Caches" "$icloud/Important"

cat > "$tmp/bin/evict-item" << EOF
#!/usr/bin/env bash
printf '%s\n' "\$1" >> "$tmp/evicted"
EOF
chmod +x "$tmp/bin/evict-item"

# 2 MiB, above the 1 MiB floor passed in the environment. No config file:
# SKIP_PATTERNS stay at the script defaults.
for f in \
  "$cloud/keep.bin" \
  "$cloud/.Caches/cached.bin" \
  "$icloud/sibling.bin" \
  "$icloud/Important/secret.bin"; do
  dd if=/dev/zero of="$f" bs=1 count=0 seek=$((2 * 1024 * 1024)) 2> /dev/null
done

: > "$tmp/evicted"
status=0
HOME="$home" LOGFILE="$tmp/evict.log" EVICT_HELPER="$tmp/bin/evict-item" \
  MIN_SIZE_MB=1 bash "$SCRIPT" --apply > /dev/null 2> "$tmp/stderr" || status=$?

failures=0
want=$(printf '%s\n' "$cloud/keep.bin" "$icloud/sibling.bin" | sort)
got=$(sort "$tmp/evicted")
if [[ "$status" -ne 0 || "$got" != "$want" ]]; then
  echo "FAIL: exit $status, evicted:"
  cat "$tmp/evicted"
  echo "---- log ----"
  cat "$tmp/evict.log"
  failures=$((failures + 1))
fi

if [[ "$failures" -ne 0 ]]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all checks passed"
