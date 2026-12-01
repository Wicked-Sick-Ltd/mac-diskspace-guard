#!/usr/bin/env bash
# launchctl bootout can return before the job is unloaded. bootstrap then
# fails (I/O error 5) and the agent is left unloaded. install and
# install-cloud retry bootstrap, and fail the target if it never sticks.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

failures=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
: > "$tmp/Agent.plist"

note() {
  echo "FAIL [$1]"
  failures=$((failures + 1))
}

# Same sequence the install recipes hand to the shell.
reload() {
  local plist="$1"
  local domain ok _
  domain="gui/$(id -u)"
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
}

install_stubs() {
  local fail_until="$1"
  local log="$tmp/log"
  : > "$log"
  cat > "$tmp/bin/launchctl" << EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$log"
if [ "\$1" = bootstrap ]; then
  n=\$(grep -c '^bootstrap ' "$log" || true)
  if [ "\$n" -ge $fail_until ]; then
    exit 0
  fi
  exit 5
fi
exit 0
EOF
  cat > "$tmp/bin/sleep" << 'EOF'
#!/bin/sh
exit 0
EOF
  chmod +x "$tmp/bin/launchctl" "$tmp/bin/sleep"
}

run_case() {
  local name="$1" fail_until="$2" want_status="$3" want_bootstraps="$4"
  local status=0 got
  install_stubs "$fail_until"
  PATH="$tmp/bin:$PATH" reload "$tmp/Agent.plist" || status=$?
  got="$(grep -c '^bootstrap ' "$tmp/log" || true)"
  if [[ "$status" -ne "$want_status" || "$got" -ne "$want_bootstraps" ]]; then
    note "$name (status $status want $want_status, bootstraps $got want $want_bootstraps)"
    return 0
  fi
  echo "ok   [$name]"
}

run_case "bootstrap succeeds first time" 1 0 1
run_case "bootstrap retried after a race" 2 0 2
run_case "bootstrap never sticks fails the reload" 9 1 5

for target in install install-cloud; do
  recipe="$(make -C "$REPO_ROOT" -n "$target")"
  if ! printf '%s\n' "$recipe" | grep -q 'launchctl bootout' \
    || ! printf '%s\n' "$recipe" | grep -q 'for _ in 1 2 3 4 5' \
    || ! printf '%s\n' "$recipe" | grep -q 'launchctl bootstrap' \
    || ! printf '%s\n' "$recipe" | grep -Fq 'ok" -eq 1'; then
    note "$target recipe retries bootstrap"
    printf '%s\n' "$recipe"
  else
    echo "ok   [$target recipe retries bootstrap]"
  fi
done

if [[ "$failures" -ne 0 ]]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all cases passed"
