#!/usr/bin/env bash
# diskspace_guard.sh — auto-clean when disk space is low

set -euo pipefail

# Settings, lowest priority first: the defaults below, the environment, the
# config file, then CLI flags. See config.example for every setting.
CONFIG_FILE="${CONFIG_FILE:-$HOME/.config/mac-diskspace-guard/config}"
if [[ -r "$CONFIG_FILE" ]]; then
  # shellcheck source=/dev/null
  source "$CONFIG_FILE"
fi

THRESHOLD_GB="${THRESHOLD_GB:-60}"             # trigger if free < this many GB
THRESHOLD_FREE_PCT="${THRESHOLD_FREE_PCT:-15}" # or if free% < this

LOGFILE="${LOGFILE:-$HOME/Library/Logs/diskspace-guard.log}"
CLEANMYMAC_APP="${CLEANMYMAC_APP:-CleanMyMac X}"  # change if localized name
RUN_CLEANMYMAC="${RUN_CLEANMYMAC:-1}"             # set 0 to disable
RUN_TM_SNAPSHOT_THIN="${RUN_TM_SNAPSHOT_THIN:-1}" # set 0 to disable
RUN_CLEAR_CACHES="${RUN_CLEAR_CACHES:-1}"         # set 0 to disable
RUN_EMPTY_TRASH="${RUN_EMPTY_TRASH:-1}"           # set 0 to disable
RUN_PRUNE_XCODE="${RUN_PRUNE_XCODE:-1}"           # set 0 to disable
RUN_CLOUD_EVICT="${RUN_CLOUD_EVICT:-1}"           # set 0 to disable

# Minimum minutes between cleanups, so a disk that stays below the threshold
# is not cleaned every run. 0 cleans on every run.
COOLDOWN_MINUTES="${COOLDOWN_MINUTES:-60}"
STAMP_FILE="${STAMP_FILE:-$HOME/Library/Application Support/mac-diskspace-guard/last-cleanup}"
# Seconds to wait for freed space to show up in df.
SETTLE_SECONDS="${SETTLE_SECONDS:-5}"
# Next to this script (Homebrew, ~/bin), else ~/bin as `make install-cloud` puts it.
if [[ -z "${EVICT_SCRIPT:-}" ]]; then
  EVICT_SCRIPT="$(dirname "$0")/cloudspace_evict.sh"
  [[ -x "$EVICT_SCRIPT" ]] || EVICT_SCRIPT="$HOME/bin/cloudspace_evict.sh"
fi

NOTIFY="${NOTIFY:-1}" # set 0 to disable the macOS notification
NOTIFY_TITLE="${NOTIFY_TITLE:-Diskspace Guard}"
# Placeholders: {freed} GB freed, {free} GB free now, {before} GB free before.
[[ -n "${NOTIFY_MESSAGE:-}" ]] || NOTIFY_MESSAGE='Freed ~{freed} GB. Free space: {free} GB'

# --- CLI flags ---
while [[ $# -gt 0 ]]; do
  case "$1" in
    --threshold-gb)
      THRESHOLD_GB="$2"
      shift 2
      ;;
    --percent-free)
      THRESHOLD_FREE_PCT="$2"
      shift 2
      ;;
    --no-cleanmymac)
      RUN_CLEANMYMAC=0
      shift
      ;;
    --no-tm)
      RUN_TM_SNAPSHOT_THIN=0
      shift
      ;;
    --no-caches)
      RUN_CLEAR_CACHES=0
      shift
      ;;
    --no-trash)
      RUN_EMPTY_TRASH=0
      shift
      ;;
    --no-xcode)
      RUN_PRUNE_XCODE=0
      shift
      ;;
    --logfile)
      LOGFILE="$2"
      shift 2
      ;;
    *) shift ;;
  esac
done

log() { printf "%s %s\n" "$(date '+%Y-%m-%d %H:%M:%S')" "$*" | tee -a "$LOGFILE" || true; }

bytes_to_gb() { awk -v b="$1" 'BEGIN { printf("%d", b/1024/1024/1024) }'; }

get_disk_stats() { df -kP / | tail -1; } # Filesystem 1K-blocks Used Available Use% Mounted on

free_bytes() { get_disk_stats | awk '{print $4*1024}'; }

free_pct() {
  local usedpct
  usedpct=$(get_disk_stats | awk '{print $5}' | tr -d '%')
  echo $((100 - usedpct))
}

human_free() {
  local fb
  fb=$(free_bytes)
  bytes_to_gb "$fb"
}

mkdir -p "$(dirname "$LOGFILE")" 2> /dev/null || true

# Numbers from the config file or flags reach [[ -lt ]] and $(( )): reject
# anything that is not a plain whole number before acting on it.
for setting in THRESHOLD_GB THRESHOLD_FREE_PCT COOLDOWN_MINUTES SETTLE_SECONDS; do
  if [[ ! "${!setting}" =~ ^[0-9]+$ ]]; then
    log "ERROR: $setting must be a whole number (got '${!setting}'); no action." >&2
    exit 2
  fi
  printf -v "$setting" '%d' "$((10#${!setting}))" # 010 is ten, not octal eight
done

before_free_gb="$(human_free)"
before_pct="$(free_pct)"

log "Check: free=${before_free_gb}GB, free%=${before_pct}% (thresholds: <${THRESHOLD_GB}GB or <${THRESHOLD_FREE_PCT}%)"

trigger=0
if [[ "$before_free_gb" -lt "$THRESHOLD_GB" ]]; then trigger=1; fi
if [[ "$before_pct" -lt "$THRESHOLD_FREE_PCT" ]]; then trigger=1; fi

if [[ "$trigger" -eq 0 ]]; then
  log "OK: thresholds not crossed; no action."
  exit 0
fi

now=$(date +%s)
if [[ "$COOLDOWN_MINUTES" -gt 0 && -r "$STAMP_FILE" ]]; then
  last=$(cat "$STAMP_FILE" 2> /dev/null || true)
  if [[ "$last" =~ ^[0-9]+$ ]] && ((now - last < COOLDOWN_MINUTES * 60)); then
    log "Cooldown: last cleanup $(((now - last) / 60))m ago (minimum ${COOLDOWN_MINUTES}m); no action."
    exit 0
  fi
fi
# Best-effort: a full volume may refuse the write, which only skips the cooldown.
{ mkdir -p "$(dirname "$STAMP_FILE")" && printf '%s\n' "$now" > "$STAMP_FILE"; } 2> /dev/null || true

log "ALERT: thresholds crossed — starting cleanup."

# --- Step 1: Empty user Trash (safe) ---
if [[ "$RUN_EMPTY_TRASH" -eq 1 ]]; then
  if [[ -d "$HOME/.Trash" ]] && ! ls "$HOME/.Trash" > /dev/null 2>&1; then
    log "No access to Trash; give /bin/bash Full Disk Access (see Permissions in the README)."
  elif [[ -d "$HOME/.Trash" ]]; then
    TRASH_BEFORE=$(du -sk "$HOME/.Trash" 2> /dev/null | awk '{print $1}' || true)
    find "$HOME/.Trash" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2> /dev/null || true
    TRASH_AFTER=$(du -sk "$HOME/.Trash" 2> /dev/null | awk '{print $1}' || true)
    log "Trash emptied (was ${TRASH_BEFORE:-0}K, now ${TRASH_AFTER:-0}K)."
  else
    log "Trash folder not found; skipping."
  fi
fi

# --- Step 2: Clear user caches (apps may rebuild) ---
if [[ "$RUN_CLEAR_CACHES" -eq 1 ]]; then
  if [[ -d "$HOME/Library/Caches" ]]; then
    CACHES_BEFORE=$(du -sk "$HOME/Library/Caches" 2> /dev/null | awk '{print $1}' || true)
    find "$HOME/Library/Caches" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2> /dev/null || true
    CACHES_AFTER=$(du -sk "$HOME/Library/Caches" 2> /dev/null | awk '{print $1}' || true)
    log "User caches cleared (was ${CACHES_BEFORE:-0}K, now ${CACHES_AFTER:-0}K)."
  else
    log "User caches folder not found; skipping."
  fi
fi

# --- Step 3: Prune Xcode DerivedData (if present) ---
if [[ "$RUN_PRUNE_XCODE" -eq 1 ]]; then
  if [[ -d "$HOME/Library/Developer/Xcode/DerivedData" ]]; then
    XCODE_BEFORE=$(du -sk "$HOME/Library/Developer/Xcode/DerivedData" 2> /dev/null | awk '{print $1}' || true)
    rm -rf "$HOME/Library/Developer/Xcode/DerivedData"/* 2> /dev/null || true
    XCODE_AFTER=$(du -sk "$HOME/Library/Developer/Xcode/DerivedData" 2> /dev/null | awk '{print $1}' || true)
    log "Xcode DerivedData cleared (was ${XCODE_BEFORE:-0}K, now ${XCODE_AFTER:-0}K)."
  else
    log "No Xcode DerivedData found; skipping."
  fi
fi

# --- Step 4: Thin Time Machine local snapshots (safe on laptops) ---
if [[ "$RUN_TM_SNAPSHOT_THIN" -eq 1 ]]; then
  if command -v tmutil > /dev/null 2>&1; then
    log "Thinning Time Machine local snapshots (~10GB target, up to 4 passes)."
    tmutil thinlocalsnapshots / 10000000000 4 2>&1 | tee -a "$LOGFILE" || true
  else
    log "tmutil not available; skipping snapshot thinning."
  fi
fi

# --- Step 5: Trigger CleanMyMac X Smart Cleanup (best-effort) ---
if [[ "$RUN_CLEANMYMAC" -eq 1 ]]; then
  if osascript -e 'on run argv' -e 'id of application (item 1 of argv)' -e 'end run' "$CLEANMYMAC_APP" > /dev/null 2>&1; then
    if open -a "$CLEANMYMAC_APP" --args --scan --clean > /dev/null 2>&1; then
      log "CleanMyMac X launched with --scan --clean (if supported)."
    else
      open -a "$CLEANMYMAC_APP" > /dev/null 2>&1 || true
      log "CleanMyMac X launched (no CLI flags supported on this build)."
    fi
  else
    log "CleanMyMac X not found; skipping."
  fi
fi

# --- Report freed space so far ---
sleep "$SETTLE_SECONDS"
after_free_gb="$(human_free)"
after_pct="$(free_pct)"
delta_gb=$((after_free_gb - before_free_gb))
log "Interim: Free before: ${before_free_gb}GB; after: ${after_free_gb}GB; delta: ${delta_gb}GB."

# --- Step 6: File Provider cloud eviction if still low ---
if [[ "$RUN_CLOUD_EVICT" -eq 1 ]] && [[ "$after_free_gb" -lt "$THRESHOLD_GB" || "$after_pct" -lt "$THRESHOLD_FREE_PCT" ]]; then
  if [[ -x "$EVICT_SCRIPT" ]]; then
    log "Space still low; attempting File Provider eviction (largest files)."
    "$EVICT_SCRIPT" --apply | tee -a "$LOGFILE" || true
    sleep "$SETTLE_SECONDS"
    after_free_gb="$(human_free)"
    delta_gb=$((after_free_gb - before_free_gb))
  else
    log "$EVICT_SCRIPT not found or not executable; skipping eviction."
  fi
fi

log "Cleanup finished. Free before: ${before_free_gb}GB; after: ${after_free_gb}GB; delta: ${delta_gb}GB."
if [[ "$NOTIFY" -eq 1 ]]; then
  msg=${NOTIFY_MESSAGE//\{freed\}/$delta_gb}
  msg=${msg//\{free\}/$after_free_gb}
  msg=${msg//\{before\}/$before_free_gb}
  # Text goes in as arguments, never spliced into the AppleScript source.
  osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title (item 2 of argv)' -e 'end run' \
    "$msg" "$NOTIFY_TITLE" > /dev/null 2>&1 || true
fi
exit 0
