<!-- PORTFOLIO_STATE:START company=Personal hash=a2bb9474 last_sync=2026-11-28T20:53Z -->
## Portfolio context (auto-generated — do not edit between the markers)

Repo company: **Personal**. Full inventory at `wicked-repo-inventory/PORTFOLIO_STATE.md` (canonical in Notion → Engineering Inventory).

**Secrets:** API credentials live in 1Password (Wicked Sick account), never in committed files. Map env vars to `op://vault/item/field` references in a committed `.env.op` (paths only, no secret values) and run via `op run --env-file=.env.op -- <cmd>` so secrets exist only for that process. Don't hardcode keys or commit real values.

Portfolio lists are omitted because this repo is public. See the inventory for related repos.
<!-- PORTFOLIO_STATE:END -->


# Repository Guidelines

## Project Structure

A launchagent and script to check for disk space running out and take remedial action.

- Key files: `cloudspace_evict.sh`, `cloudspace_report.sh`, `diskspace_guard.sh`.

## Development and Validation

Run commands from the repository root unless the component documentation says otherwise.

- `for f in cloudspace_evict.sh cloudspace_report.sh diskspace_guard.sh; do bash -n "$f"; done` — check shell syntax without running operational actions. `bash -n` reads only its first file.
- `make test` — runs `tests/*.sh` under `/bin/bash` 3.2 against a temporary `$HOME` with stubbed `df`, `du`, `osascript` and eviction helper (`tests/evict_item_helper.sh` compiles the real `evict_item.swift` and runs it only on a local temp file). Safe to run; never run the scripts themselves against your real home.
- Settings are documented in the README settings table and in `config.example`; keep the example in step with the defaults in the scripts.

## Cloud agent environment

Cloud Agent VMs are Linux. `.cursor/install.sh` installs `shellcheck` and `shfmt`.

`make install`, `make install-cloud`, and `make uninstall` are macOS-only. Do not execute `diskspace_guard.sh`, `cloudspace_evict.sh`, or `cloudspace_report.sh` on the VM: they can delete files or evict cloud data. The safe checks are in the README [Cloud agent environment](README.md#cloud-agent-environment) section.

## Coding and Testing

Match the indentation and naming of neighboring files; avoid unrelated reformatting. Use the checks documented in the README and component directories; do not claim an automated suite exists without verifying it. Keep changes focused and follow existing test filenames. Add regression coverage for behavior changes, using isolated fixtures instead of live customer data. For documentation-only edits, verify commands, local links, and `git diff --check`.

## Gotchas

- launchd runs `/bin/bash` without Full Disk Access, so it can't read `~/.Trash`, iCloud Drive, `~/Library/CloudStorage/*` or `~/Library/Caches/CloudKit`. Reproduce with `launchctl submit -l <label> -o out -e err -- /bin/bash -c '…'`, then `launchctl remove <label>`; never leave the probe loaded.
- Bash 3.2 under `set -euo pipefail` has four traps:
  - `set -e` also applies inside `<( )`.
  - `x=$(find … | wc -l)` aborts the script when `find` hits a folder it can't read: add `|| true` where a partial count will do.
  - In `$(( ))`, `010` is octal: write `10#$n`.
  - An empty array under `set -u` needs `${a[@]+"${a[@]}"}`.
- `tests/no_access.sh` stands in for the macOS block with `chmod 000` and is skipped when run as root.
- `tests/cloudspace_report_df_failure.sh` creates a folder under `/Volumes`. A normal macOS user can't do that, so the test falls back to passwordless sudo; without it, it fails under `make test`.
- `evict-item` refuses files that haven't finished uploading.

## Working Agreement

Read `CONTRIBUTING.md` and `SECURITY.md` before contributing. Honor directory-specific agent instructions. Preserve existing local changes and use a separate branch or worktree when other work is in progress. Keep credentials, private datasets, and generated artifacts out of commits. Deployment, publishing, and live service changes require authorization for that environment.

Use concise commit subjects consistent with recent history (for example, `docs: clarify setup`). Pull requests should explain the change, link relevant issues, and record validation results and any skipped checks. Include screenshots when user-visible behavior changes.

## Licensing

MIT licensed; see [LICENCE](LICENCE). Preserve third-party notices.
