#!/usr/bin/env bash
# Under launchd without Full Disk Access, macOS blocks the Trash and cloud
# folders. Each script must say so and carry on, not stop or claim success.
# chmod 000 stands in for the block; root ignores it, so root skips.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ "$(id -u)" -eq 0 ]]; then
  echo "skipped: root can read chmod 000 folders"
  exit 0
fi

tmp="$(mktemp -d)"
home="$tmp/home"
icloud="$home/Library/Mobile Documents/com~apple~CloudDocs"
gdrive="$home/Library/CloudStorage/GoogleDrive-a"
open="$home/Library/CloudStorage/OneDrive-b"
cache="$home/Library/Caches/CloudKit"
mkdir -p "$tmp/bin" "$icloud" "$gdrive" "$open" "$cache" "$home/.Trash"
: > "$home/.Trash/old-file"
dd if=/dev/zero of="$open/big.bin" bs=1 count=0 seek=$((3 * 1024 * 1024)) 2> /dev/null
: > "$cache/a"
blocked=("$icloud" "$gdrive" "$home/.Trash")
chmod 000 "${blocked[@]}"
trap 'chmod 755 "${blocked[@]}"; rm -rf "$tmp"' EXIT

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

# Report
HOME="$home" LOGFILE="$tmp/report.log" bash "$REPO_ROOT/cloudspace_report.sh" > /dev/null 2>&1 \
  || fail "report exited non-zero"
grep -qxF "iCloud,$icloud,no access," "$tmp/report.log" || fail "no iCloud 'no access' row"
grep -qxF "GoogleDrive,$gdrive,no access," "$tmp/report.log" || fail "no GoogleDrive 'no access' row"
grep -qxF "Cache,$cache,0,1" "$tmp/report.log" || fail "report stopped before the Cache rows"
HOME="$home" LOGFILE=/dev/null bash "$REPO_ROOT/cloudspace_report.sh" 2> /dev/null > "$tmp/report.out" || true
grep -qxF "FileProvider,$gdrive,no access," "$tmp/report.out" || fail "stdout row lacks the blocked provider's name"

# Evict
printf '%s\n' '#!/usr/bin/env bash' "printf '%s\n' \"\$1\" >> \"$tmp/evicted\"" > "$tmp/bin/evict-item"
chmod +x "$tmp/bin/evict-item"
printf '%s\n' 'MIN_SIZE_MB=1' > "$tmp/evict.conf"
CONFIG_FILE="$tmp/evict.conf" HOME="$home" LOGFILE="$tmp/evict.log" EVICT_HELPER="$tmp/bin/evict-item" \
  bash "$REPO_ROOT/cloudspace_evict.sh" --apply > /dev/null 2>&1 || fail "evict exited non-zero"
grep -qF "No access to 2 cloud folder(s)" "$tmp/evict.log" || fail "evict did not report 2 blocked folders"
grep -qxF "$open/big.bin" "$tmp/evicted" 2> /dev/null || fail "readable folder not evicted"

# Guard: Trash step reports the block instead of "Trash emptied".
printf '%s\n' '#!/usr/bin/env bash' "printf '%s\n' 'Filesystem 1024-blocks Used Available Capacity Mounted on' '/dev/disk3s1 999999999 1 1024 50% /'" > "$tmp/bin/df"
chmod +x "$tmp/bin/df"
HOME="$home" PATH="$tmp/bin:$PATH" LOGFILE="$tmp/guard.log" CONFIG_FILE=/dev/null \
  SETTLE_SECONDS=0 COOLDOWN_MINUTES=0 NOTIFY=0 RUN_CLEANMYMAC=0 RUN_TM_SNAPSHOT_THIN=0 \
  RUN_CLEAR_CACHES=0 RUN_PRUNE_XCODE=0 RUN_CLOUD_EVICT=0 RUN_EMPTY_TRASH=1 \
  bash "$REPO_ROOT/diskspace_guard.sh" > /dev/null 2>&1 || fail "guard exited non-zero"
grep -qF "No access to Trash" "$tmp/guard.log" || fail "guard did not report the Trash block"
if grep -qF "Trash emptied" "$tmp/guard.log"; then fail "guard claimed the Trash was emptied"; fi

if [[ "$failures" -ne 0 ]]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all checks passed"
