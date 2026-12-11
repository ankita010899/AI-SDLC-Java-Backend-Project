#!/usr/bin/env bash
# Turn the activity log into plain-language sentences.
# Writes artefacts/<TICKET_KEY>/run_summary.md and appends it, plus any files given as arguments
# (when they exist), to the GitHub job summary.
# Usage: scripts/render-summary.sh [file-to-include ...]
set -euo pipefail
: "${TICKET_KEY:?TICKET_KEY must be set}"
dir="artefacts/$TICKET_KEY"; log="$dir/workflow_activity.log"; out="$dir/run_summary.md"
branch="${ARTEFACTS_BRANCH:-feature/$TICKET_KEY}"
mkdir -p "$dir"

who() {
  case "$1" in
    coordinator)            echo "The coordinator" ;;
    requirements-contract)  echo "The requirements-contract agent" ;;
    database-migration)     echo "The database-migration agent" ;;
    test-design)            echo "The test-design agent" ;;
    backend-implementation) echo "The backend-implementation agent" ;;
    quality-gate)           echo "The quality-gate agent" ;;
    release-finops)         echo "The release-finops agent" ;;
    pr-reviewer)            echo "The PR reviewer" ;;
    *)                      echo "The $1 agent" ;;
  esac
}
sentence() {
  local a="$1" e="$2" m="$3" w; w="$(who "$a")"; m="${m%.}"
  case "$e" in
    START)             echo "$w started: $m." ;;
    HANDOFF)           if [[ "$m" == *"->"* ]]; then
                         local rest="${m##*-> }" target note
                         target="${rest%% *}"; note="${rest#"$target"}"; note="${note# }"
                         echo "$w handed the work to $(who "$target" | sed 's/^The /the /')${note:+ $note}."
                       else echo "$w handed the work over: $m."; fi ;;
    WAITING_FOR_HUMAN) echo "⏸️ Waiting for a human to review the pull request: $m." ;;
    APPROVED)          echo "✅ $w approved it: $m." ;;
    REJECTED)          echo "⛔ $w requested changes: $m." ;;
    DONE)              echo "✅ $w finished: $m." ;;
    FAILED)            echo "❌ $w failed: $m." ;;
    USAGE)             echo "💲 $(usage_sentence "$m")" ;;
    *)                 echo "$w: $e $m." ;;
  esac
}
usage_field() { echo "$2" | tr ' ' '\n' | sed -n "s/^$1=//p" | head -n1; }
fmt_n() { python3 -c "import sys; print(f'{int(sys.argv[1] or 0):,}')" "$1" 2>/dev/null || echo "$1"; }
usage_sentence() {
  local m="$1" st model in out cr cw usd
  st="$(usage_field stage "$m")"; model="$(usage_field model "$m")"
  in="$(usage_field in "$m")"; out="$(usage_field out "$m")"; cr="$(usage_field cache_read "$m")"; cw="$(usage_field cache_write "$m")"; usd="$(usage_field usd "$m")"
  if [ -z "$in" ]; then echo "The $st stage used model $model; tokens were not reported."; return; fi
  local total=$(( in + out + cr + cw ))
  echo "The $st stage used model $model: $(fmt_n "$total") tokens ($(fmt_n "$in") in, $(fmt_n "$out") out, $(fmt_n "$cr") cache read, $(fmt_n "$cw") cache write), \$$usd."
}
usage_table() {
  [ -s "$log" ] || return 0
  python3 - "$log" <<'PY'
import re, sys
rows, t, priced = [], [0, 0, 0, 0, 0.0], True
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    if "| coordinator | USAGE |" not in line: continue
    kv = dict(re.findall(r"(\w+)=(\S+)", line.split("| USAGE |", 1)[1]))
    stage, model = kv.get("stage", "?"), kv.get("model", "?")
    if "in" not in kv:
        rows.append(f"| {stage} | {model} | not reported | | | | | |"); continue
    n = [int(kv[k]) for k in ("in", "out", "cache_read", "cache_write")]
    usd = kv.get("usd", "n/a")
    for i in range(4): t[i] += n[i]
    if usd == "n/a": priced = False
    else: t[4] += float(usd)
    cost = "n/a" if usd == "n/a" else "$" + usd
    rows.append(f"| {stage} | {model} | {n[0]:,} | {n[1]:,} | {n[2]:,} | {n[3]:,} | {sum(n):,} | {cost} |")
if not rows: sys.exit(0)
print("| Stage | Model | Input | Output | Cache read | Cache write | Total tokens | Cost (USD) |")
print("|---|---|---:|---:|---:|---:|---:|---:|")
print("\n".join(rows))
total_cost = f"${t[4]:.4f}" if priced else "n/a"
print(f"| **Total** | | {t[0]:,} | {t[1]:,} | {t[2]:,} | {t[3]:,} | {sum(t[:4]):,} | {total_cost} |")
PY
}
describe() {
  case "$1" in
    01-spec.json)                  echo "acceptance criteria, affected components and data requirements, written from the ticket" ;;
    01-openapi.yaml)               echo "the REST contract (OpenAPI 3.1)" ;;
    01-asyncapi.yaml)              echo "the Kafka event contract (AsyncAPI)" ;;
    02-schema-plan.json)           echo "the migration plan, lock-risk result and rollback steps" ;;
    03-tdd-manifest.json)          echo "which tests were written and which acceptance criteria they cover" ;;
    04-implementation-report.json) echo "what was implemented and the build result" ;;
    05-verification-report.json)   echo "the independent quality gate: verdict, findings, routing" ;;
    06-release-pr-summary.md)      echo "the pull request description and rollback runbook" ;;
    06-finops-report.json)         echo "estimated monthly cloud cost delta" ;;
    workflow_activity.log)         echo "the raw agent-to-agent log this summary is made from" ;;
    run_summary.md)                echo "this file" ;;
    history)                       echo "logs and summaries of earlier runs of this ticket" ;;
    *)                             echo "" ;;
  esac
}
{
  echo "# SDLC run: $TICKET_KEY"; echo
  echo "_Last updated $(date -u '+%Y-%m-%d %H:%M UTC')_"; echo
  echo "## What happened in this run"; echo
  if [ -s "$log" ]; then
    echo "| Time (UTC) | What happened |"; echo "|---|---|"
    while IFS='|' read -r ts agent event msg || [ -n "$ts" ]; do
      ts="$(echo "$ts" | tr -d ' ')"; agent="$(echo "$agent" | tr -d ' ')"; event="$(echo "$event" | tr -d ' ')"
      msg="$(echo "$msg" | sed 's/^ *//; s/ *$//; s/|/\//g')"
      [ -n "$ts" ] && [ -n "$event" ] || continue
      ts="${ts/T/ }"; ts="${ts%Z}"
      echo "| $ts | $(sentence "$agent" "$event" "$msg") |"
    done < "$log"
  else
    echo "Nothing has been logged for this ticket yet."
  fi
  echo
  pr=$(grep -oE 'https://github.com/[^ )]+/pull/[0-9]+' "$log" 2>/dev/null | tail -n1 || true)
  [ -n "$pr" ] && { echo "**Human gate:** review the pull request $pr. Approve and merge to accept; request changes with a comment to have the implementation revised."; echo; }
  if grep -qx "$TICKET_KEY" <(cut -f1 artefacts/processed_tickets.tsv 2>/dev/null); then
    echo "This ticket is recorded in [processed_tickets.tsv](${GITHUB_REPOSITORY:+${GITHUB_SERVER_URL:-https://github.com}/$GITHUB_REPOSITORY/blob/${SDLC_BASE_BRANCH:-main}/}artefacts/processed_tickets.tsv), so scheduled runs will not pick it up again."
  else
    echo "This ticket is not in [processed_tickets.tsv](${GITHUB_REPOSITORY:+${GITHUB_SERVER_URL:-https://github.com}/$GITHUB_REPOSITORY/blob/${SDLC_BASE_BRANCH:-main}/}artefacts/processed_tickets.tsv): it is the reusable fallback ticket or was started manually."
  fi
  echo
  table="$(usage_table)"
  if [ -n "$table" ]; then
    echo "## Model usage and cost"; echo; echo "$table"; echo
    echo "Token counts and USD come from Claude Code's own usage report (\`total_cost_usd\`) for each stage's agent session; a stage stopped before it printed its report shows as not reported."; echo
  fi
  echo "## Files"; echo
  for f in "$dir"/*; do
    name="$(basename "$f")"
    if [ -n "${GITHUB_REPOSITORY:-}" ]; then link="${GITHUB_SERVER_URL:-https://github.com}/$GITHUB_REPOSITORY/blob/$branch/$dir/$name"; else link="$name"; fi
    d="$(describe "$name")"; echo "- [$name]($link)${d:+ — $d}"
  done
} > "$out"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  cat "$out" >> "$GITHUB_STEP_SUMMARY"
  for f in "$@"; do [ -s "$f" ] || continue; { echo; echo "---"; echo; echo "## $(basename "$f")"; echo; cat "$f"; echo; } >> "$GITHUB_STEP_SUMMARY"; done
fi
echo "Summary written to $out"
