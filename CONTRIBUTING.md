# Contributing to mac-diskspace-guard

## Checks

Run these from the repository root before opening a pull request. They match CI.

```bash
for f in cloudspace_evict.sh cloudspace_report.sh diskspace_guard.sh .cursor/install.sh; do
  bash -n "$f"
done
shellcheck -x diskspace_guard.sh cloudspace_*.sh tests/*.sh .cursor/install.sh
shfmt -d -i 2 -ci -sr -bn .
make test
```

`make test` runs every `tests/*.sh` under `/bin/bash` 3.2 (the shell launchd uses). Each test uses a temporary `$HOME` and stubs `df`, `du`, `osascript` and the eviction helper. Never run `diskspace_guard.sh`, `cloudspace_evict.sh`, or `cloudspace_report.sh` against a real home directory: they can delete Trash, caches, and Xcode DerivedData, thin Time Machine local snapshots, or evict cloud files.

Add a `tests/*.sh` case for behaviour changes. Keep the style of the existing scripts, and update the README when behaviour changes.

## Questions

Open an [issue](https://github.com/Wicked-Sick-Ltd/mac-diskspace-guard/issues).
