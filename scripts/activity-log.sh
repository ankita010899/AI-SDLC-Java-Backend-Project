#!/usr/bin/env bash
# Append one line to the ticket's activity log.
# Usage: scripts/activity-log.sh <agent> <EVENT> <message>
#   EVENT: START, HANDOFF, WAITING_FOR_HUMAN, APPROVED, REJECTED, DONE, FAILED, USAGE
set -euo pipefail
: "${TICKET_KEY:?TICKET_KEY must be set}"
dir="artefacts/${TICKET_KEY}"
log="$dir/workflow_activity.log"
mkdir -p "$dir"
# An agent may have written its last line without a newline; don't glue our line onto it.
if [ -s "$log" ] && [ -n "$(tail -c1 "$log")" ]; then echo >> "$log"; fi
printf '%s | %s | %s | %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$(printf '%s' "$3" | tr '\n' ' ' | sed -E 's/[[:space:]]+$//')" >> "$log"
