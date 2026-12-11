#!/usr/bin/env bash
# Start a fresh activity log for this workflow run. The previous run's log and summary move to
# artefacts/<TICKET_KEY>/history/ so run_summary.md covers this run only. If the previous run ended
# with the PR reviewer requesting changes, that line is carried over: it is why this run exists and
# the implement stage uses it to revise the code instead of starting over.
set -euo pipefail
: "${TICKET_KEY:?TICKET_KEY must be set}"
dir="artefacts/$TICKET_KEY"; log="$dir/workflow_activity.log"; summary="$dir/run_summary.md"
[ -s "$log" ] || { echo "No previous log for $TICKET_KEY; starting fresh."; exit 0; }
prev_run=$(grep -oE '\| START \| run [0-9]+' "$log" | head -n1 | grep -oE '[0-9]+$' || true)
prev_run="${prev_run:-earlier}"
hist="$dir/history"; mkdir -p "$hist"
dest="$hist/run_${prev_run}"
[ -e "${dest}_activity.log" ] && dest="${dest}_$(date -u +%Y%m%dT%H%M%SZ)"
mv "$log" "${dest}_activity.log"
[ -f "$summary" ] && mv "$summary" "${dest}_summary.md"
echo "Previous run's log and summary moved to $hist/ (run $prev_run)."
last_review=$(grep -E '\| pr-reviewer \| (APPROVED|REJECTED) \|' "${dest}_activity.log" | tail -n1 || true)
if echo "$last_review" | grep -q '| REJECTED |'; then
  echo "$last_review" > "$log"
  echo "Carried over the PR review rejection so this run revises the implementation."
fi
