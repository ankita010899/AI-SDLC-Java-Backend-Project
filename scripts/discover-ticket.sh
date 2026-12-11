#!/usr/bin/env bash
# Pick the ticket for this run (stand-in for a Jira search; swap the scan for an MCP search when ready).
#   - Manual run with a ticket key: use that key (file inputs/tickets/<KEY>.md, or the fallback key).
#   - Otherwise scan inputs/tickets/*.md and pick the first ticket not yet in artefacts/processed_tickets.tsv.
#   - Manual run where nothing is pending: use the default fallback ticket. Scheduled runs never fall back.
# Writes ticket_key, ticket_path and source to $GITHUB_OUTPUT (ticket_key is empty if nothing to do).
set -euo pipefail
PROCESSED="${PROCESSED_TICKETS_FILE:-artefacts/processed_tickets.tsv}"
TICKETS_DIR="${TICKETS_DIR:-inputs/tickets}"
KEY_RE='^[A-Z][A-Z0-9]+-[0-9]+$'
FALLBACK_FILE="default-fallback-ticket/ticket.md"
FALLBACK_KEY="$(head -n1 "$FALLBACK_FILE" | sed -E 's/^# ([A-Z][A-Z0-9]+-[0-9]+):.*/\1/')"
[[ "$FALLBACK_KEY" =~ $KEY_RE ]] || { echo "::error::$FALLBACK_FILE must start with '# <KEY>: <summary>'"; exit 1; }
mkdir -p "$(dirname "$PROCESSED")" artefacts/_discovery
[ -s "$PROCESSED" ] || printf '# ticket_key\tprocessed_at_utc\tworkflow_run_id\n' > "$PROCESSED"
out() { echo "$1=$2" >> "${GITHUB_OUTPUT:-/dev/stdout}"; }
summary() { echo "$1" >> "${GITHUB_STEP_SUMMARY:-/dev/stdout}"; }
key_of() { head -n1 "$1" | sed -nE 's/^# ([A-Z][A-Z0-9]+-[0-9]+):.*/\1/p'; }

picked="" path="" source="" why=""
if [ -n "${MANUAL_TICKET_KEY:-}" ]; then
  [[ "$MANUAL_TICKET_KEY" =~ $KEY_RE ]] || { echo "::error::Invalid ticket key: $MANUAL_TICKET_KEY"; exit 1; }
  if [ "$MANUAL_TICKET_KEY" = "$FALLBACK_KEY" ]; then
    picked="$FALLBACK_KEY" path="$FALLBACK_FILE" source="fallback" why="requested by key"
  elif [ -s "$TICKETS_DIR/$MANUAL_TICKET_KEY.md" ]; then
    picked="$MANUAL_TICKET_KEY" path="$TICKETS_DIR/$MANUAL_TICKET_KEY.md" source="manual"
  else
    echo "::error::No ticket file $TICKETS_DIR/$MANUAL_TICKET_KEY.md"; exit 1
  fi
else
  # Scan the queue and record what was found, newest-first by name is not meaningful, so sort by key.
  n=0; : > artefacts/_discovery/candidates.tmp
  for f in $(ls "$TICKETS_DIR"/*.md 2>/dev/null | sort); do
    k="$(key_of "$f")"; [[ "$k" =~ $KEY_RE ]] || { echo "::warning::$f does not start with '# <KEY>: <summary>'; skipped"; continue; }
    echo "$k	$f" >> artefacts/_discovery/candidates.tmp; n=$((n+1))
  done
  { echo "# ticket_scan ok: $n results"; cut -f1 artefacts/_discovery/candidates.tmp; } > artefacts/_discovery/candidates.txt
  while IFS=$'\t' read -r k f; do
    [ -n "$k" ] || continue
    if ! cut -f1 "$PROCESSED" | grep -qx "$k"; then picked="$k" path="$f" source="queue"; break; fi
  done < artefacts/_discovery/candidates.tmp
  rm -f artefacts/_discovery/candidates.tmp
  [ -n "$picked" ] || why="no ticket in $TICKETS_DIR/ that is not already in $PROCESSED"
  if [ -z "$picked" ] && [ "${GITHUB_EVENT_NAME:-workflow_dispatch}" != "schedule" ]; then
    picked="$FALLBACK_KEY" path="$FALLBACK_FILE" source="fallback"
  fi
fi

if [ -z "$picked" ]; then
  summary "## No new tickets"; summary "$why. Nothing to do."
  out ticket_key ""; out ticket_path ""; out source ""; exit 0
fi
if [ "$source" = "fallback" ]; then
  summary "## Using the default fallback ticket \`$picked\`"
  summary "Reason: ${why:-nothing pending}. The coordinator reads \`$FALLBACK_FILE\`. The fallback ticket is reusable and is not recorded in \`$PROCESSED\`."
else
  if ! cut -f1 "$PROCESSED" | grep -qx "$picked"; then
    printf '%s\t%s\t%s\n' "$picked" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${GITHUB_RUN_ID:-local}" >> "$PROCESSED"
  fi
  summary "## Ticket picked: \`$picked\` (source: $source)"
  summary "Recorded in \`$PROCESSED\` so scheduled runs will not pick it again. To rerun it, start the workflow manually with this key."
fi
out ticket_key "$picked"; out ticket_path "$path"; out source "$source"
