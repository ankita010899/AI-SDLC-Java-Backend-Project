#!/usr/bin/env bash
# Coordinator write-scope enforcer. Usage: check-stage-scope.sh <stage 01..06>
# Compares the working tree (tracked + untracked) against HEAD for artefacts/<TICKET_KEY>/ and src/ and fails if the stage that just ran
# touched any path outside the write paths its SKILL.md and AGENTS.md allow.
set -uo pipefail
STAGE="${1:-}"
[[ "$STAGE" =~ ^0[1-6]$ ]] || { echo "usage: check-stage-scope.sh <01|02|03|04|05|06>" >&2; exit 2; }
cd "$(git rev-parse --show-toplevel)" || exit 2
: "${TICKET_KEY:?TICKET_KEY must be set}"
A="artefacts/$TICKET_KEY"

allowed() {
  local p="$1"
  # Coordinator-owned bookkeeping is always allowed
  [[ "$p" == "$A/workflow_activity.log" || "$p" == "$A/run_summary.md" || "$p" == "$A"/history/* || "$p" == artefacts/processed_tickets.tsv || "$p" == artefacts/_discovery/* ]] && return 0
  # Fix round inside the verify stage: the quality-gate report is still uncommitted while implement re-runs
  [[ "${FIX_FROM_VERIFY:-0}" = 1 && "$STAGE" == 04 && "$p" == "$A/05-verification-report.json" ]] && return 0
  case "$STAGE" in
    01) [[ "$p" == $A/01-spec.json || "$p" == $A/01-openapi.yaml || "$p" == $A/01-asyncapi.yaml ]] ;;
    02) [[ "$p" == $A/02-schema-plan.json || "$p" == src/main/resources/db/migration/V*.sql ]] ;;
    03) [[ "$p" == $A/03-tdd-manifest.json || "$p" == src/test/* ]] ;;
    04) [[ "$p" == $A/04-implementation-report.json || "$p" == src/main/java/* ]] && return 0
        [[ "$p" == src/main/resources/application*.yml && "$p" != src/main/resources/application-prod.yml ]] ;;
    05) [[ "$p" == $A/05-verification-report.json ]] ;;
    06) [[ "$p" == $A/06-finops-report.json || "$p" == $A/06-release-pr-summary.md ]] ;;
  esac
}

VIOLATIONS=0
while IFS= read -r line; do
  [[ -z "$line" ]] && continue
  code="${line:0:2}"; path="${line:3}"
  [[ "$path" == *" -> "* ]] && path="${path##* -> }"
  if ! allowed "$path"; then
    echo "SCOPE VIOLATION [$code] $path" >&2; VIOLATIONS=$((VIOLATIONS+1)); continue
  fi
  # Stage 02 may ADD migrations but never modify or delete an existing one (Flyway checksums)
  if [[ "$STAGE" == "02" && "$path" == src/main/resources/db/migration/* && "$code" != "??" && "$code" != "A " ]]; then
    echo "SCOPE VIOLATION [$code] $path (existing migration modified; add a new version instead)" >&2; VIOLATIONS=$((VIOLATIONS+1))
  fi
  # Stage 04 may never delete or modify tests; Stage 03 may never delete tests it did not create this run
  if [[ "$STAGE" == "03" && "$path" == src/test/* && "$code" == *D* ]]; then
    echo "SCOPE VIOLATION [$code] $path (test deleted)" >&2; VIOLATIONS=$((VIOLATIONS+1))
  fi
done < <(git status --porcelain --untracked-files=all)

if (( VIOLATIONS > 0 )); then echo "Stage $STAGE touched $VIOLATIONS path(s) outside its write scope." >&2; exit 1; fi
echo "SCOPE OK: Stage $STAGE changed only allowed paths."
