#!/usr/bin/env bash
# diskspace_guard.sh decides from df whether to clean up, and reads its
# settings from defaults, environment, config file and CLI flags. Each case
# runs the guard against a fake df and a fake $HOME; nothing outside the temp
# directory is touched. osascript and the eviction script are stubs.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO_ROOT/diskspace_guard.sh"

failures=0

setup() {
  tmp="$(mktemp -d)"
  home="$tmp/home"
  mkdir -p "$tmp/bin" "$home/.Trash" "$home/.config/mac-diskspace-guard"
  : > "$home/.Trash/old-file"
  : > "$tmp/evict-calls"
  : > "$tmp/osascript-calls"
  # df -kP /: FAKE_FREE_GB free, FAKE_USED_PCT used.
  cat > "$tmp/bin/df" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' 'Filesystem 1024-blocks Used Available Capacity Mounted on'
printf '/dev/disk3s1 999999999 1 %s %s%% /\n' "$((FAKE_FREE_GB * 1024 * 1024))" "$FAKE_USED_PCT"
EOF
  cat > "$tmp/bin/osascript" << EOF
#!/usr/bin/env bash
printf '%s\0' "\$@" >> "$tmp/osascript-calls"
exit 0
EOF
  cat > "$tmp/bin/evict" << EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$tmp/evict-calls"
EOF
  chmod +x "$tmp/bin/df" "$tmp/bin/osascript" "$tmp/bin/evict"
}

# run_guard FREE_GB USED_PCT [VAR=value ...] -- [guard args ...]
run_guard() {
  local free="$1" used="$2"
  shift 2
  local -a envs=()
  while [[ $# -gt 0 && "$1" != "--" ]]; do
    envs+=("$1")
    shift
  done
  [[ $# -gt 0 ]] && shift
  status=0
  env HOME="$home" PATH="$tmp/bin:$PATH" LOGFILE="$tmp/guard.log" \
    FAKE_FREE_GB="$free" FAKE_USED_PCT="$used" EVICT_SCRIPT="$tmp/bin/evict" \
    SETTLE_SECONDS=0 COOLDOWN_MINUTES=0 NOTIFY=0 RUN_CLEANMYMAC=0 \
    RUN_TM_SNAPSHOT_THIN=0 RUN_CLEAR_CACHES=0 RUN_PRUNE_XCODE=0 RUN_EMPTY_TRASH=0 \
    ${envs[@]+"${envs[@]}"} \
    bash "$SCRIPT" "$@" > "$tmp/stdout" 2> "$tmp/stderr" || status=$?
}

check() {
  local what="$1"
  shift
  if ! "$@"; then
    echo "FAIL [$case_name]: $what"
    case_failed=1
  fi
}
logged() { grep -qF -- "$1" "$tmp/guard.log"; }
not_logged() { ! grep -qF -- "$1" "$tmp/guard.log"; }
evictions() { [[ "$(wc -l < "$tmp/evict-calls" | tr -d ' ')" -eq "$1" ]]; }
exited() { [[ "$status" -eq "$1" ]]; }

start() {
  case_name="$1"
  case_failed=0
  setup
}
finish() {
  if [[ "$case_failed" -eq 0 ]]; then
    echo "ok   [$case_name]"
  else
    failures=$((failures + 1))
    echo "---- log ----"
    cat "$tmp/guard.log" "$tmp/stderr" 2> /dev/null || true
  fi
  rm -rf "$tmp"
}

start "above both thresholds does nothing"
run_guard 100 50
check "exit 0" exited 0
check "OK logged" logged "OK: thresholds not crossed"
check "no cleanup" not_logged "ALERT"
check "no eviction" evictions 0
finish

start "free GB below threshold cleans and evicts"
run_guard 10 50
check "exit 0" exited 0
check "ALERT logged" logged "ALERT: thresholds crossed"
check "evicted with --apply" evictions 1
check "--apply passed" grep -qx -- "--apply" "$tmp/evict-calls"
finish

start "free percent below threshold cleans and evicts"
run_guard 100 90
check "ALERT logged" logged "ALERT: thresholds crossed"
check "percent alone triggers eviction" evictions 1
finish

start "config file thresholds are used"
printf '%s\n' 'THRESHOLD_GB=5' 'THRESHOLD_FREE_PCT=5' > "$home/.config/mac-diskspace-guard/config"
run_guard 10 50
check "OK logged" logged "OK: thresholds not crossed"
finish

start "config file beats environment"
printf '%s\n' 'THRESHOLD_GB=5' > "$home/.config/mac-diskspace-guard/config"
run_guard 10 50 THRESHOLD_GB=99
check "OK logged" logged "OK: thresholds not crossed"
finish

start "CLI flag beats config file"
printf '%s\n' 'THRESHOLD_GB=5' > "$home/.config/mac-diskspace-guard/config"
run_guard 10 50 -- --threshold-gb 20
check "ALERT logged" logged "ALERT: thresholds crossed"
finish

start "CONFIG_FILE selects another file"
printf '%s\n' 'THRESHOLD_GB=5' > "$tmp/other.conf"
run_guard 10 50 CONFIG_FILE="$tmp/other.conf"
check "OK logged" logged "OK: thresholds not crossed"
finish

start "cooldown skips a second cleanup"
run_guard 10 50 COOLDOWN_MINUTES=60
run_guard 10 50 COOLDOWN_MINUTES=60
check "second run exits 0" exited 0
check "cooldown logged" logged "Cooldown: last cleanup 0m ago"
check "evicted once" evictions 1
finish

start "cooldown 0 cleans every run"
run_guard 10 50
run_guard 10 50
check "evicted twice" evictions 2
check "no cooldown" not_logged "Cooldown"
finish

start "trash emptied when enabled"
: > "$home/.Trash/.hidden"
run_guard 10 50 RUN_EMPTY_TRASH=1
check "trash file removed" test ! -e "$home/.Trash/old-file"
check "hidden trash file removed" test ! -e "$home/.Trash/.hidden"
check "trash directory kept" test -d "$home/.Trash"
finish

start "trash kept when config disables it"
printf '%s\n' 'RUN_EMPTY_TRASH=0' > "$home/.config/mac-diskspace-guard/config"
run_guard 10 50 RUN_EMPTY_TRASH=1
check "trash file kept" test -e "$home/.Trash/old-file"
finish

start "eviction can be switched off"
run_guard 10 50 RUN_CLOUD_EVICT=0
check "no eviction" evictions 0
finish

start "eviction script found next to the guard, else in ~/bin"
mkdir -p "$tmp/alone" "$tmp/paired" "$home/bin"
cp "$SCRIPT" "$tmp/alone/diskspace_guard.sh"
cp "$SCRIPT" "$tmp/paired/diskspace_guard.sh"
printf '%s\n' '#!/usr/bin/env bash' "echo home >> \"$tmp/evict-calls\"" > "$home/bin/cloudspace_evict.sh"
printf '%s\n' '#!/usr/bin/env bash' "echo sibling >> \"$tmp/evict-calls\"" > "$tmp/paired/cloudspace_evict.sh"
chmod +x "$home/bin/cloudspace_evict.sh" "$tmp/paired/cloudspace_evict.sh"
for dir in alone paired; do
  env -u EVICT_SCRIPT HOME="$home" PATH="$tmp/bin:$PATH" LOGFILE="$tmp/guard.log" \
    FAKE_FREE_GB=10 FAKE_USED_PCT=50 SETTLE_SECONDS=0 COOLDOWN_MINUTES=0 NOTIFY=0 \
    RUN_CLEANMYMAC=0 RUN_TM_SNAPSHOT_THIN=0 RUN_CLEAR_CACHES=0 RUN_PRUNE_XCODE=0 \
    RUN_EMPTY_TRASH=0 bash "$tmp/$dir/diskspace_guard.sh" > /dev/null 2>&1
done
check "home bin used when no sibling, sibling preferred" \
  test "$(tr '\n' ' ' < "$tmp/evict-calls")" = "home sibling "
finish

start "notification text is configurable"
# shellcheck disable=SC2016
run_guard 10 50 NOTIFY=1 NOTIFY_TITLE='Disk "x"' \
  NOTIFY_MESSAGE='Got {freed}, now {free} (was {before}) $(touch PWNED)'
# shellcheck disable=SC2016
check "message substituted" grep -qF 'Got 0, now 10 (was 10) $(touch PWNED)' "$tmp/osascript-calls"
check "title passed" grep -qF 'Disk "x"' "$tmp/osascript-calls"
check "text not executed" test ! -e "$home/PWNED"
finish

start "notification can be switched off"
run_guard 10 50 NOTIFY=0
check "no osascript call" test ! -s "$tmp/osascript-calls"
finish

start "non-numeric threshold stops before cleanup"
printf '%s\n' 'THRESHOLD_GB=60GB' > "$home/.config/mac-diskspace-guard/config"
run_guard 10 50 RUN_EMPTY_TRASH=1
check "exit 2" exited 2
check "error logged" logged "THRESHOLD_GB must be a whole number"
check "trash file kept" test -e "$home/.Trash/old-file"
check "no eviction" evictions 0
finish

start "zero-padded numbers are decimal, not octal"
# As octal, 010 would be 8 (no alert at 9 GB) and 08 would abort the cooldown.
printf '%s\n' 'THRESHOLD_GB=010' 'COOLDOWN_MINUTES=08' > "$home/.config/mac-diskspace-guard/config"
run_guard 9 50 -- --percent-free 0
run_guard 9 50 -- --percent-free 0
check "ALERT logged" logged "ALERT: thresholds crossed"
check "threshold shown as 10" logged "<10GB"
check "cooldown held" logged "Cooldown: last cleanup 0m ago (minimum 8m)"
check "evicted once" evictions 1
finish

if [[ "$failures" -ne 0 ]]; then
  echo "$failures case(s) failed"
  exit 1
fi
echo "all cases passed"
