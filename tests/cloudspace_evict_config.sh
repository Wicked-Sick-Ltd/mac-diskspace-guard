#!/usr/bin/env bash
# cloudspace_evict.sh takes its size floor, per-run limit and scan list from
# the config file, and refuses non-numeric limits. The eviction helper is a stub.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO_ROOT/cloudspace_evict.sh"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

home="$tmp/home"
cloud="$home/Library/CloudStorage/Dropbox"
other="$home/Elsewhere"
conf="$home/.config/mac-diskspace-guard/config"
mkdir -p "$tmp/bin" "$cloud" "$other" "$(dirname "$conf")"
cat > "$tmp/bin/evict-item" << EOF
#!/usr/bin/env bash
printf '%s\n' "\$1" >> "$tmp/evicted"
EOF
chmod +x "$tmp/bin/evict-item"
# Sparse files: 5 MiB, 3 MiB and 1 MiB. dd works on macOS and Linux.
for spec in big:5 mid:3 small:1; do
  dd if=/dev/zero of="$cloud/${spec%%:*}.bin" bs=1 count=0 seek=$((${spec#*:} * 1024 * 1024)) 2> /dev/null
done
dd if=/dev/zero of="$other/far.bin" bs=1 count=0 seek=$((9 * 1024 * 1024)) 2> /dev/null

failures=0
status=0
run_evict() {
  : > "$tmp/evicted"
  status=0
  HOME="$home" LOGFILE="$tmp/evict.log" EVICT_HELPER="${helper:-$tmp/bin/evict-item}" \
    bash "$SCRIPT" "${mode:---apply}" > /dev/null 2> "$tmp/stderr" || status=$?
}
expect_evicted() {
  local name="$1"
  shift
  local want got
  want=$(printf '%s\n' "$@" | sort)
  got=$(sort "$tmp/evicted")
  if [[ "$status" -ne 0 || "$got" != "$want" ]]; then
    echo "FAIL [$name]: exit $status, evicted:"
    cat "$tmp/evicted"
    failures=$((failures + 1))
  else
    echo "ok   [$name]"
  fi
}

# Defaults: 200 MB floor, so none of these small files qualify.
run_evict
expect_evicted "default floor skips small files"

printf '%s\n' 'MIN_SIZE_MB=2' > "$conf"
run_evict
expect_evicted "config floor" "$cloud/big.bin" "$cloud/mid.bin"

printf '%s\n' 'MIN_SIZE_MB=0' 'MAX_EVICT=1' > "$conf"
run_evict
expect_evicted "config limit keeps the largest" "$cloud/big.bin"

# shellcheck disable=SC2016
printf '%s\n' 'MIN_SIZE_MB=0' 'SCAN_DIRS=("$HOME/Elsewhere")' > "$conf"
run_evict
expect_evicted "config scan dirs" "$other/far.bin"

# shellcheck disable=SC2016
printf '%s\n' 'MIN_SIZE_MB=010' 'SCAN_DIRS=("$HOME/Elsewhere")' > "$conf"
run_evict
expect_evicted "zero-padded floor is decimal (9 MiB file is under 10)"

printf '%s\n' 'MIN_SIZE_MB=0' 'MAX_EVICT=0' > "$conf"
run_evict
expect_evicted "MAX_EVICT=0 evicts nothing"

printf '%s\n' 'MIN_SIZE_MB=0' 'SCAN_DIRS=()' > "$conf"
run_evict
expect_evicted "empty SCAN_DIRS scans nothing"

printf '%s\n' 'MIN_SIZE_MB=0' 'SKIP_PATTERNS=()' > "$conf"
run_evict
expect_evicted "empty SKIP_PATTERNS skips nothing" "$cloud/big.bin" "$cloud/mid.bin" "$cloud/small.bin"

printf '%s\n' 'MAX_EVICT=lots' > "$conf"
run_evict
if [[ "$status" -ne 2 ]] || ! grep -qF "MAX_EVICT must be a whole number" "$tmp/stderr"; then
  echo "FAIL [non-numeric limit]: exit $status"
  failures=$((failures + 1))
else
  echo "ok   [non-numeric limit]"
fi

# The helper is only needed to apply; a dry run lists candidates without it.
printf '%s\n' 'MIN_SIZE_MB=0' > "$conf"
helper="$tmp/no-such-helper"
run_evict
if [[ "$status" -ne 1 ]] || ! grep -qF "Missing eviction helper" "$tmp/evict.log"; then
  echo "FAIL [missing helper stops --apply]: exit $status"
  failures=$((failures + 1))
else
  echo "ok   [missing helper stops --apply]"
fi
mode=--dry-run
run_evict
expect_evicted "dry run needs no helper"
mode=
printf '%s\n' 'MAX_EVICT=0' > "$conf"
run_evict
expect_evicted "MAX_EVICT=0 needs no helper"

# A helper failure is logged with its reason and does not stop the run.
cat > "$tmp/bin/refuse" << 'EOF'
#!/usr/bin/env bash
echo "$1: not uploaded yet" >&2
exit 1
EOF
chmod +x "$tmp/bin/refuse"
printf '%s\n' 'MIN_SIZE_MB=0' > "$conf"
helper="$tmp/bin/refuse"
run_evict
if [[ "$status" -ne 0 ]] || ! grep -qF "Evict failed: $cloud/big.bin: not uploaded yet" "$tmp/evict.log"; then
  echo "FAIL [helper failure logged]: exit $status"
  failures=$((failures + 1))
else
  echo "ok   [helper failure logged]"
fi

if [[ "$failures" -ne 0 ]]; then
  echo "$failures case(s) failed"
  exit 1
fi
echo "all cases passed"
