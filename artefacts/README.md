# SDLC artefacts

Everything the workflow produces is committed here by the workflow itself. Discovery files live on the default
branch; everything for a ticket lives on its branch `feature/<TICKET_KEY>` and reaches the default branch when the
pull request is merged.

```
artefacts/
  processed_tickets.tsv            tickets already claimed; discover skips these so no ticket is run twice
  _discovery/candidates.txt        tickets the last queue scan found
  <TICKET_KEY>/
    run_summary.md                 plain-language account of the latest run, with model/tokens/USD per stage (start here)
    history/                       log and summary of each earlier run of this ticket (incl. revision rounds)
    01-spec.json                   acceptance criteria, affected components, data requirements (from the ticket)
    01-openapi.yaml                REST contract (OpenAPI 3.1); 01-asyncapi.yaml when Kafka events are involved
    02-schema-plan.json            migration plan, lock-risk check result, rollback steps (SQL itself is in src/)
    03-tdd-manifest.json           tests written and the acceptance criteria they cover (tests are in src/test/)
    04-implementation-report.json  what was implemented, build result, revision history
    05-verification-report.json    independent quality gate: verdict, findings, routing
    06-release-pr-summary.md       the pull request body and rollback runbook
    06-finops-report.json          estimated monthly cloud cost delta, PR URL
    workflow_activity.log          raw agent-to-agent log of the latest run
```

Each workflow stage commits its files when it finishes, so this folder is always the current state of every run.
The code the agents write is not here: migrations go to `src/main/resources/db/migration/`, tests to `src/test/java/`,
production code to `src/main/java/`, all on the same feature branch and all reviewed in the same pull request.
