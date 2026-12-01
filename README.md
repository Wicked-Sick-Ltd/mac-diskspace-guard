# mac-diskspace-guard

Early warning + auto-cleanup for macOS so you **don’t** hit zero free disk space.

- Warn with iStat Menus (recommended) or just use this agent’s thresholds
- Auto-tidy **Trash, caches, Xcode DerivedData**
- Thin **Time Machine local snapshots**
- Optionally open **CleanMyMac X** (the guard can only open the app)
- (When still tight) **Evict** largest *materialized* cloud files (iCloud, Dropbox, Google Drive, OneDrive) with a small Swift helper, `evict-item` (built from `evict_item.swift` on install). Files stay in the cloud and download again when opened
- Optional hourly **cloud footprint report** (iCloud/Dropbox/GDrive/OneDrive, their local cache folders, and `/Volumes` mounts like Mountain Duck)
- Every threshold and cleanup step is set in one [config file](#configuration)

---

## Quick Start

**Requirements**
- macOS 12+ (eviction confirmed on macOS 27.2)
- Xcode Command Line Tools (`xcode-select --install`) for `make install-cloud`, which compiles the eviction helper with `swiftc`
- Optional: iStat Menus for nice UI alerts
- Optional: CleanMyMac X (the guard can only open the app)

**Permissions**
- No `sudo` required. The scripts run as your user.
- **Full Disk Access is needed for the Trash and cloud folders.** The LaunchAgents run `/bin/bash`, and macOS blocks it from `~/.Trash`, iCloud Drive and every `~/Library/CloudStorage` provider unless it has Full Disk Access. Without it the guard logs "No access to Trash", eviction logs "No access to N cloud folder(s)", and report rows say `no access`; caches, Xcode DerivedData and snapshots still work. To grant it: System Settings → Privacy & Security → Full Disk Access → **+**, press ⌘⇧G, enter `/bin/bash`. This applies to every script `/bin/bash` runs, not just these.

**PATH**
- The LaunchAgents use `/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin`. The scripts only need tools that ship with macOS.

---

## Install

```bash
make install
# Optional: install cloud eviction & hourly cloud footprint report
make install-cloud
```

Both targets copy `config.example` to `~/.config/mac-diskspace-guard/config` if that file does not exist yet.

### Homebrew

The repository is also a Homebrew tap (HEAD-only until there are tagged releases):

```bash
brew tap wicked-sick-ltd/diskspace-guard https://github.com/Wicked-Sick-Ltd/mac-diskspace-guard
brew install --HEAD mac-diskspace-guard
brew services start mac-diskspace-guard   # runs the guard every 15 minutes
```

The formula installs all three scripts. The hourly cloud report is not a Homebrew service; use `make install-cloud` for it.

Or manually:

```bash
mkdir -p ~/bin ~/Library/LaunchAgents ~/Library/Logs
cp diskspace_guard.sh ~/bin/
chmod +x ~/bin/diskspace_guard.sh
sed "s|\${HOME}|$HOME|g" com.craig.diskspace-guard.plist > ~/Library/LaunchAgents/com.craig.diskspace-guard.plist

# reload. bootout can return before the job is gone; bootstrap then
# fails and the agent stays unloaded, so retry.
domain="gui/$(id -u)"
plist=~/Library/LaunchAgents/com.craig.diskspace-guard.plist
launchctl bootout "$domain" "$plist" || true
ok=0
for _ in 1 2 3 4 5; do
  if launchctl bootstrap "$domain" "$plist"; then
    ok=1
    break
  fi
  sleep 1
done
[ "$ok" -eq 1 ]

# (optional) check it runs; thresholds of 0 never trigger a cleanup
bash -lc '~/bin/diskspace_guard.sh --threshold-gb 0 --percent-free 0'
# A threshold above your free space runs the real cleanup (empties Trash, caches).
```

---

## Cloud agent environment

Cursor Cloud Agent VMs are Linux. They can edit this repo and run lint and syntax checks. They cannot load LaunchAgents.

`.cursor/install.sh` (run from `.cursor/environment.json`) installs `shellcheck` and `shfmt`. It does not copy scripts into `~/bin` or `~/Library/LaunchAgents`.

`make install`, `make install-cloud`, and `make uninstall` call `launchctl` and write under the home directory. Those targets are macOS-only and cannot run on the Linux VM. Do not execute `diskspace_guard.sh`, `cloudspace_evict.sh`, or `cloudspace_report.sh` on the VM either: they can delete Trash, caches, Xcode DerivedData, Time Machine local snapshots, or evict cloud files.

Safe checks on Linux:

```bash
for f in diskspace_guard.sh cloudspace_evict.sh cloudspace_report.sh .cursor/install.sh; do
  bash -n "$f"
done
shellcheck -x diskspace_guard.sh cloudspace_*.sh tests/*.sh .cursor/install.sh
shfmt -d -i 2 -ci -sr -bn .
make test
```

No secret environment variables are required.

---

## Tests

```bash
make test
```

Runs every `tests/*.sh` under `/bin/bash` 3.2 (the shell launchd uses). Each test builds a temporary `$HOME` and stubs `df`, `du`, `osascript` and the eviction helper, so nothing real is deleted or evicted. `tests/evict_item_helper.sh` compiles the real helper and only points it at a local temp file. CI runs the same target on macOS. `tests/cloudspace_report_df_failure.sh` needs passwordless `sudo` to create a folder in `/Volumes`; it fails locally without it.

---

## Configuration

All settings live in `~/.config/mac-diskspace-guard/config`, a bash file read by all three scripts. [`config.example`](config.example) is the commented starting point. It does not include `SETTLE_SECONDS` or `STAMP_FILE`; those two are in the table below. No reload is needed: each run reads the file.

Priority, lowest first: built-in defaults, environment variables, the config file, CLI flags (`--threshold-gb`, `--percent-free`, `--no-trash`, `--no-caches`, `--no-xcode`, `--no-tm`, `--no-cleanmymac`, `--logfile`). Set `CONFIG_FILE` to use another file.

| Setting | Default | What it does |
|---|---|---|
| `THRESHOLD_GB` / `THRESHOLD_FREE_PCT` | `60` / `15` | Clean up when free space is below either |
| `COOLDOWN_MINUTES` | `60` | Minimum gap between cleanups while the disk stays low; `0` cleans every run |
| `SETTLE_SECONDS` | `5` | Seconds to wait after a cleanup before reading free space again |
| `STAMP_FILE` | `~/Library/Application Support/mac-diskspace-guard/last-cleanup` | Timestamp of the last cleanup; the cooldown reads it |
| `RUN_EMPTY_TRASH` | `1` | Empty `~/.Trash` (cannot be undone) |
| `RUN_CLEAR_CACHES` | `1` | Delete everything under `~/Library/Caches` |
| `RUN_PRUNE_XCODE` | `1` | Clear Xcode DerivedData |
| `RUN_TM_SNAPSHOT_THIN` | `1` | Thin Time Machine local snapshots |
| `RUN_CLEANMYMAC` / `CLEANMYMAC_APP` | `1` / `CleanMyMac X` | Open CleanMyMac to scan and clean |
| `RUN_CLOUD_EVICT` | `1` | Run `cloudspace_evict.sh --apply` if space is still low |
| `NOTIFY` / `NOTIFY_TITLE` / `NOTIFY_MESSAGE` | `1` / `Diskspace Guard` / `Freed ~{freed} GB. Free space: {free} GB` | macOS notification; `{freed}`, `{free}`, `{before}` are replaced with GB values |
| `MIN_SIZE_MB` / `MAX_EVICT` | `200` / `50` | Eviction size floor and per-run limit |
| `SCAN_DIRS` / `SKIP_PATTERNS` | iCloud Drive + `~/Library/CloudStorage` | Where eviction looks, and what it never touches |
| `CLOUD_CACHE_DIRS` | CloudKit, CloudDocs, DriveFS, Dropbox, OneDrive caches | Extra `Cache` rows in the cloud report |

Non-numeric thresholds or limits stop the script before it changes anything.

* **No sudo prompts**
  LaunchAgents can’t use `sudo`. Everything runs safely as your user.

* **Time Machine thinning**
  Only happens if `tmutil` is available.
  It won’t touch your external backup drive — only trims local snapshots.

* **CleanMyMac X run**
  The `--scan --clean` args are best-effort.
  If unsupported, the app is still opened to let its background agent do its job.

---

## Known issues

* **Eviction only works on files that have finished uploading.** The helper uses Apple's `FileManager.evictUbiquitousItem(at:)`, confirmed on iCloud Drive and Google Drive (macOS 27.2). A file still uploading, or in a provider that does not support eviction, is logged as "Evict failed: <reason>" and skipped. (`fileproviderctl evict`, which earlier versions used, no longer exists.)
* **CleanMyMac has no documented AppleScript or CLI for Smart Scan**, so the guard can only open the app.

---

<!-- repository-guidance:begin -->
## Contributing and agent guidance

- [Contributor guide](CONTRIBUTING.md): development workflow and validation.
- [Agent instructions](AGENTS.md): shared guidance for Codex and other coding agents.
- [Security policy](SECURITY.md): private vulnerability reporting.

## Repository license

MIT licensed; see [LICENCE](LICENCE). Preserve third-party notices.
<!-- repository-guidance:end -->
