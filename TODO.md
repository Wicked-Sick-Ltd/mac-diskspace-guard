# TODO – mac-diskspace-guard

- [x] Add support for multiple cloud cache checks (`Cache` rows in `cloudspace_report.sh`, list in `CLOUD_CACHE_DIRS`)
- [ ] Add AppleScript option for CleanMyMac X Smart Scan — blocked: CleanMyMac publishes no AppleScript dictionary or Smart Scan CLI
- [x] Support for configurable notification text (`NOTIFY_MESSAGE`, `NOTIFY_TITLE`, `NOTIFY`)
- [x] Add unit tests for disk usage checks (`tests/diskspace_guard_thresholds.sh`)
- [x] Homebrew formula for easier install (`Formula/mac-diskspace-guard.rb`, HEAD-only)
- [x] Replace cloud eviction: `fileproviderctl evict` no longer exists on recent macOS (`evict_item.swift`)
- [ ] Tag a release so the Homebrew formula can install a stable version
