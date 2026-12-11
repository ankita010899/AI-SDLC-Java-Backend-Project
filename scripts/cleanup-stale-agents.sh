#!/usr/bin/env bash
# Stop agent processes left behind in this workspace by a cancelled or timed-out job (self-hosted runners).
# Hosted runners are ephemeral, so this is usually a no-op there.
set -uo pipefail
WS="$(cd "${GITHUB_WORKSPACE:-$PWD}" && pwd -P)"
PATTERN='run-coordinator\.sh|(^|/)claude( |$)'
self=() p=$$
while [ -n "$p" ] && [ "$p" != 0 ] && [ "$p" != 1 ]; do self+=("$p"); p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' '); done
is_self() { local x; for x in "${self[@]}"; do [ "$x" = "$1" ] && return 0; done; return 1; }
stale=()
for pid in $(pgrep -f "$PATTERN" 2>/dev/null); do
  is_self "$pid" && continue
  cwd=$(readlink "/proc/$pid/cwd" 2>/dev/null || lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | head -n1)
  [ -n "$cwd" ] && [ "$(cd "$cwd" 2>/dev/null && pwd -P)" = "$WS" ] && stale+=("$pid")
done
[ ${#stale[@]} -eq 0 ] && { echo "No stale agent processes in $WS"; exit 0; }
echo "Stopping ${#stale[@]} stale agent process(es) in $WS"
for pid in "${stale[@]}"; do pkill -TERM -P "$pid" 2>/dev/null; kill -TERM "$pid" 2>/dev/null; done
sleep 5
for pid in "${stale[@]}"; do kill -0 "$pid" 2>/dev/null && { pkill -KILL -P "$pid" 2>/dev/null; kill -KILL "$pid" 2>/dev/null; }; done
exit 0
