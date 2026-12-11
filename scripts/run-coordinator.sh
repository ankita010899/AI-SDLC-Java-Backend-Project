#!/usr/bin/env bash
# Run the coordinator agent for one stage. The coordinator delegates to the stage's subagent.
# Usage: scripts/run-coordinator.sh <spec|schema|tests|implement|verify|release>
# Env:   TICKET_KEY, TICKET_PATH (required); AGENT_MODEL (optional, pins one model for every stage);
#        AGENT_MAX_BUDGET_USD (default 5 per agent session); AGENT_MAX_TURNS (default 300); SDLC_PUBLISH; GH_TOKEN
set -euo pipefail
STAGE="${1:?stage required}"
: "${TICKET_KEY:?TICKET_KEY must be set}"; : "${TICKET_PATH:?TICKET_PATH must be set}"
DIR="artefacts/${TICKET_KEY:?}"; LOG="$DIR/workflow_activity.log"; mkdir -p "$DIR"
export TICKET_KEY TICKET_PATH

# Stage table: subagent, artefact number, files it must produce (relative to artefacts/<TICKET_KEY>/), default model
case "$STAGE" in
  spec)      sub=requirements-contract;  num=01; must=(01-spec.json 01-openapi.yaml);                 model=claude-opus-5-5 ;;
  schema)    sub=database-migration;     num=02; must=(02-schema-plan.json);                          model=claude-opus-5-5 ;;
  tests)     sub=test-design;            num=03; must=(03-tdd-manifest.json);                         model=claude-sonnet-5-5 ;;
  implement) sub=backend-implementation; num=04; must=(04-implementation-report.json);                model=claude-sonnet-5-5 ;;
  verify)    sub=quality-gate;           num=05; must=(05-verification-report.json);                  model=claude-opus-5-5 ;;
  release)   sub=release-finops;         num=06; must=(06-release-pr-summary.md 06-finops-report.json); model=claude-sonnet-5-5 ;;
  *) echo "Unknown stage: $STAGE" >&2; exit 2 ;;
esac
export AGENT_MODEL="${AGENT_MODEL:-$model}"
MAX_FIX_ROUNDS="${MAX_FIX_ROUNDS:-2}"   # verify FAIL -> implement (fix) -> verify, at most this many times

kill_tree() { local c; for c in $(pgrep -P "$1" 2>/dev/null); do kill_tree "$c"; done; kill -TERM "$1" 2>/dev/null || true; }

# Start the agent and stop it once the stage's done signal appears (after a grace period so it can print its
# usage JSON). Only log lines written during this call count.
# Usage: run_agent_until "<grep -E pattern>" "<prompt>" "<usage stage label>"
run_agent_until() {
  local pattern="$1" prompt="$2" label="$3" grace="${AGENT_GRACE_SECONDS:-90}"
  local skip=0; [ -f "$LOG" ] && skip=$(wc -l < "$LOG" | tr -d ' ')
  local out="${RUNNER_TEMP:-/tmp}/claude_${STAGE}_$(date +%s).json"; : > "$out"
  claude -p "$prompt" \
    --permission-mode dontAsk \
    --allowedTools "Bash,Read,Write,Edit,Glob,Grep" \
    --model "$AGENT_MODEL" \
    --max-turns "${AGENT_MAX_TURNS:-300}" \
    --max-budget-usd "${AGENT_MAX_BUDGET_USD:-5}" \
    --output-format json > "$out" 2> "${out%.json}.err" &
  local pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ -f "$LOG" ] && tail -n +"$((skip + 1))" "$LOG" | grep -Eq "$pattern"; then
      echo "Stage work is done (found /$pattern/). Giving the agent ${grace}s to finish, then stopping it."
      local waited=0
      while kill -0 "$pid" 2>/dev/null && [ "$waited" -lt "$grace" ]; do sleep 2; waited=$((waited + 2)); done
      kill_tree "$pid"; wait "$pid" 2>/dev/null || true
      agent_epilogue "$out" "$label"; return 0
    fi
    sleep 10
  done
  wait "$pid" || true
  agent_epilogue "$out" "$label"
  if [ -f "$LOG" ] && tail -n +"$((skip + 1))" "$LOG" | grep -Eq "$pattern"; then return 0; fi
  echo "::error::The agent stopped without writing its done signal (/$pattern/ in $LOG)"
  [ -s "${out%.json}.err" ] && { echo "--- agent stderr (tail) ---"; tail -n 20 "${out%.json}.err"; }
  return 1
}
agent_epilogue() {
  local out="$1" label="$2"
  if [ -s "$out" ]; then
    echo "--- agent's closing message ---"
    python3 - "$out" <<'PY'
import json, sys
raw = open(sys.argv[1], encoding="utf-8", errors="replace").read().strip()
try:
    o = json.loads(raw); print((o.get("result") or "")[:4000]); o.get("is_error") and print("(the agent reported an error)")
except ValueError:
    print(raw[-4000:])
PY
    echo "--- end of agent message ---"
  fi
  scripts/record-usage.sh "$label" "$out" || true
}

# ---- implement: revision mode (PR review asked for changes) or fix mode (quality gate FAIL) ----
REVISION=0 REVIEW_COMMENTS="" FIX_MODE=0
if [ "$STAGE" = implement ]; then
  last_review=$(grep -E '\| pr-reviewer \| (APPROVED|REJECTED) \|' "$LOG" 2>/dev/null | tail -n1 || true)
  if echo "$last_review" | grep -q '| REJECTED |'; then
    REVISION=$(cat "$LOG" "$DIR"/history/*_activity.log 2>/dev/null | grep '| pr-reviewer | REJECTED |' | sort -u | wc -l | tr -d ' ')
    REVIEW_COMMENTS=$(echo "$last_review" | sed -E 's/.*\| REJECTED \| //')
    scripts/activity-log.sh coordinator START "implementation revision $REVISION after PR review: $REVIEW_COMMENTS"
  fi
  [ "${FIX_FROM_VERIFY:-0}" = 1 ] && FIX_MODE=1
fi
export REVISION REVIEW_COMMENTS FIX_MODE

# A rerun must not pass on last run's files: remove this stage's own artefacts before the agent starts.
for f in "${must[@]}"; do rm -f "${DIR:?}/${f:?}"; done
[ "$STAGE" = spec ] && rm -f "${DIR:?}/01-asyncapi.yaml"

done_pattern='\| coordinator \| DONE \|'
[ "$STAGE" = release ] && done_pattern='\| coordinator \| (WAITING_FOR_HUMAN|DONE) \|'
BASE_BRANCH="${SDLC_BASE_BRANCH:-main}"

run_stage_agent() {
  run_agent_until "$done_pattern" "You are the coordinator agent. Read coordinator/agent.md and coordinator/skill.md and follow them.
TICKET_KEY=$TICKET_KEY
TICKET_PATH=$TICKET_PATH
STAGE=$STAGE
SUBAGENT=$sub
BASE_BRANCH=$BASE_BRANCH
REVISION=$REVISION
REVIEW_COMMENTS=$REVIEW_COMMENTS
FIX_MODE=$FIX_MODE
SDLC_PUBLISH=${SDLC_PUBLISH:-}
GH_TOKEN is in the environment if configured; never print it.
Delegate this stage to its subagent under coordinator/subagents/$sub/, check its outputs, and log to $LOG. Run only this stage. Do not run git commit or git push; the workflow does that." "$sub"
}

check_outputs() {
  local f rc
  for f in "${must[@]}"; do
    [ -s "$DIR/$f" ] || { echo "::error::Stage '$STAGE' did not produce $DIR/$f"; return 1; }
  done
  python3 scripts/validate-artefact.py "$num" && rc=0 || rc=$?
  [ "$rc" = 3 ] && { echo "::error::Stage '$STAGE' escalated; read $DIR/${must[0]}"; return 1; }
  [ "$rc" = 0 ] || { echo "::error::$DIR/${must[0]} failed validation"; return 1; }
  bash scripts/check-stage-scope.sh "$num" || { echo "::error::Stage '$STAGE' wrote outside its allowed paths"; return 1; }
}

run_stage_agent
check_outputs

# ---- verify: internal fix loop. A FAIL routed to the implementation stage re-runs implement in fix mode, then verify. ----
if [ "$STAGE" = verify ]; then
  round=0
  while :; do
    verdict=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("verdict"))' "$DIR/05-verification-report.json")
    route=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("route_to") or "")' "$DIR/05-verification-report.json")
    [ "$verdict" = PASS ] && { echo "Quality gate PASS"; break; }
    if [ "$verdict" = FAIL ] && [ "$route" = 04-backend-implementation ] && [ "$round" -lt "$MAX_FIX_ROUNDS" ]; then
      round=$((round + 1))
      scripts/activity-log.sh coordinator HANDOFF "coordinator -> backend-implementation (fix round $round from quality-gate findings)"
      FIX_FROM_VERIFY=1 AGENT_MODEL="${AGENT_MODEL_IMPLEMENT:-claude-sonnet-5-5}" "$0" implement
      scripts/activity-log.sh coordinator HANDOFF "coordinator -> quality-gate (re-verify after fix round $round)"
      rm -f "${DIR:?}/05-verification-report.json"
      run_stage_agent; check_outputs
      continue
    fi
    scripts/activity-log.sh coordinator FAILED "quality gate verdict $verdict (route_to=${route:-none}) after $round fix round(s); human attention needed"
    echo "::error::Quality gate did not pass (verdict $verdict, route_to=${route:-none})"; exit 1
  done
fi
echo "Stage '$STAGE' complete."
