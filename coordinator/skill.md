---
name: coordinator
description: Step-by-step procedure for each SDLC stage: precondition check, delegation to the stage's subagent, output check and activity logging, with the PR review as the human gate.
---
# Coordinator Skill

## Purpose
Run exactly one stage of the backend SDLC for one ticket, through its subagent, and record every step in `artefacts/<TICKET_KEY>/workflow_activity.log` so a person can follow the run from `run_summary.md` without reading agent output.

## Preconditions
- `STAGE`, `TICKET_KEY`, `TICKET_PATH` and `SUBAGENT` are set; `artefacts/<TICKET_KEY>/` is the working folder (create it if missing).
- The ticket file exists and is non-empty. If not, log `coordinator | FAILED | ticket <path> missing or empty` and stop.
- Per stage, the upstream artefacts exist and parse:
  - `schema`: `01-spec.json` — `tests`: `01-*`, `02-schema-plan.json` — `implement`: `01-*`, `02-*`, `03-tdd-manifest.json` — `verify`: `01-*` to `04-*` — `release`: `01-*` to `05-*` with `verdict: PASS`.
  Missing or invalid: log `coordinator | FAILED | <artefact> missing or invalid; stage <n> must be re-run` and stop.

## Steps
**A. Start**
1. Log `coordinator | START | stage: <STAGE>` (the workflow already logged the run start). For `implement` with `REVISION` > 0 the workflow has logged the revision start; for `FIX_MODE=1` it has logged the fix-round handoff.

**B. Delegate**
1. Look up the subagent for `STAGE` in the table in `agent.md` (it matches `SUBAGENT`).
2. Log `coordinator | HANDOFF | coordinator -> <subagent>` (revision: `coordinator -> backend-implementation (revision <n>: <first 120 chars of REVIEW_COMMENTS>)`; fix: `coordinator -> backend-implementation (fix mode: <k> findings)`).
3. Read `coordinator/subagents/<subagent>/agent.md` and `skill.md`, and `AGENTS.md`. Do that subagent's work exactly as written, as that subagent, in this same session.
4. Pass the subagent what it needs:
   - `requirements-contract`: `TICKET_KEY`, `TICKET_PATH`, `inputs/context/**`.
   - `database-migration`: `01-spec.json`.
   - `test-design`: Stage 01 and 02 artefacts.
   - `backend-implementation`: Stage 01 to 03 artefacts; plus `REVISION`/`REVIEW_COMMENTS` or `05-verification-report.json` in fix mode.
   - `quality-gate`: everything above and the diff `git diff origin/<BASE_BRANCH>...HEAD`.
   - `release-finops`: everything above, `SDLC_PUBLISH`, `BASE_BRANCH`.

**C. Check and record**
1. Confirm every "Must produce" file for the stage exists and is not empty, and that its JSON `status`/`verdict` is not `ESCALATE`.
2. Run `python3 scripts/validate-artefact.py <01..06>` and `bash scripts/check-stage-scope.sh <01..06>`; both must exit `0`.
3. Confirm the subagent's own `DONE` line is in the log.
4. Log the Done signal from `agent.md`, or `coordinator | FAILED | <reason>`.

## Output template
Activity log, one line per event appended to `artefacts/<TICKET_KEY>/workflow_activity.log`, used by the coordinator, every subagent, the workflow scripts and the PR reviewer:
```
<ISO-8601 UTC timestamp> | <agent> | <EVENT> | <message>
```
`EVENT` is one of `START`, `HANDOFF`, `WAITING_FOR_HUMAN`, `APPROVED`, `REJECTED`, `DONE`, `FAILED`, `USAGE`. Messages are one line; replace newlines with spaces. Append with `scripts/activity-log.sh <agent> <EVENT> "<message>"` when a shell is available.

## Validation
Before logging `DONE` or `WAITING_FOR_HUMAN`:
- Every "Must produce" file for the stage exists, is non-empty and passes `scripts/validate-artefact.py`.
- Nothing was written outside the subagent's allowed paths (`scripts/check-stage-scope.sh` passes).
- No `git commit`, `git push`, `gh pr merge` was run by you or the subagent (the release subagent's `scripts/open-pr.sh` is the one sanctioned push).
- The subagent's `DONE` line is present and its summary matches the artefact.

## Failure handling
- Log `coordinator | FAILED | <reason>` and stop. Never continue to the next step after a failure, and never run the next stage.
- Never invent ticket details, artefacts, test results or verdicts on a subagent's behalf; never relax a test, a contract or a finding to get a `DONE`.
- A quality-gate `FAIL` is not a coordinator failure: log the subagent's `DONE | verdict FAIL -> <route_to>` and stop; `scripts/run-coordinator.sh` decides whether to run a fix round.
- A reviewer's request that would break `AGENTS.md` is implemented as "left undone, explained in `revision_history`" and goes back to the reviewer through the updated PR.
