#!/usr/bin/env bash
# Linux Cloud Agent bootstrap for mac-diskspace-guard.
# Installs lint and syntax tools only. Does not copy scripts into $HOME,
# call launchctl, or run diskspace_guard.sh, cloudspace_evict.sh, or
# cloudspace_report.sh (those can delete files or evict cloud data).
set -euo pipefail

warn() {
  printf 'WARNING: %s\n' "$*" >&2
}

if ! command -v apt-get > /dev/null 2>&1; then
  warn "apt-get is not available; shellcheck and shfmt were not installed"
  exit 1
fi

if ! command -v sudo > /dev/null 2>&1 || ! sudo -n true > /dev/null 2>&1; then
  warn "passwordless sudo is not available; cannot install packages"
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive

sudo apt-get update -qq
sudo apt-get install -y --no-install-recommends shellcheck shfmt

shellcheck_version="$(shellcheck --version | awk '/^version:/ { print $2; exit }')"
shfmt_version="$(shfmt --version)"
printf 'install ok: shellcheck %s; shfmt %s\n' "$shellcheck_version" "$shfmt_version"
