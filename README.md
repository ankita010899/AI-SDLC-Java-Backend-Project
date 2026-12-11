# AI-SDLC-Java-Backend-Project

Proof of concept: an AI-driven backend software development life cycle (SDLC) for a Java 21 / Spring Boot service where **GitHub Actions is the control tower**, **AI agents do the judgment work**, and **a pull request review is the human gate**.

## The workflow at a glance

```mermaid
flowchart LR
    classDef ai fill:#DFF5E1,stroke:#2E7D32,color:#1B5E20
    classDef human fill:#FFF3C4,stroke:#B38600,color:#5C4400
    classDef code fill:#ECEFF1,stroke:#607D8B,color:#263238
    classDef ext fill:#FFFFFF,stroke:#9E9E9E,color:#424242,stroke-dasharray: 4 3

    Q[/inputs/tickets/<br/>ticket queue/]:::ext -.-> D
    F[/fallback ticket<br/>ORD-001/]:::ext -.-> D
    DK[[Docker: PostgreSQL + Kafka<br/>Testcontainers]]:::ext -.-> I
    DK -.-> V

    subgraph GH[GitHub Actions on ubuntu-latest: sequencing, timeouts, validation, commits]
        direction LR
        D[discover<br/>pick the ticket]:::code --> S[spec<br/>contracts + acceptance criteria]:::ai
        S --> M[schema<br/>Flyway migration]:::ai --> T[tests<br/>failing JUnit + Testcontainers]:::ai
        T --> I[implement<br/>green ./gradlew build]:::ai --> V[verify<br/>independent audit]:::ai
        V -- FAIL, bounded --> I
        V -- PASS --> R[release<br/>PR summary + FinOps<br/>opens the PR]:::ai
    end

    R ==> PR{Pull request<br/>human review}:::human
    PR -- request changes + comment --> RV[implement in revision mode<br/>only what the comment asks]:::ai --> V
    PR -- approve + merge --> MAIN[(main)]:::code
    GH ==> A[(artefacts/<TICKET_KEY>/ + src/<br/>one commit per agent<br/>plain-language run summary)]:::code
```

- **Green** is an AI agent making a judgment call from a markdown playbook; **yellow** is a person; **grey** is deterministic code.
- Every stage is run by the **coordinator** agent, which reads the ticket, hands off to the stage's subagent, checks its output and logs the step.
- The **pull request is the gate**: the pipeline opens it, people review it. Approve and merge to accept. Request changes with a comment and the implementation is **revised, not rebuilt**, re-verified and pushed to the same PR, until reviewers approve. Nothing in the pipeline merges.
- Every artefact is **validated by code** (`scripts/validate-artefact.py`) and every stage's writes are **scope-checked by code** (`scripts/check-stage-scope.sh`); an agent cannot talk its way past either.
- Everything an agent produces is **committed** under `artefacts/<TICKET_KEY>/` and `src/` on `feature/<TICKET_KEY>`, authored as that agent, and summarised in plain sentences.
- Each agent is two markdown files: `agent.md` is the **contract** (role, inputs, outputs, tools, rules, done signal), `skill.md` is the **procedure**. Changing engineering policy is editing a file; the global rules are in `AGENTS.md`.
- Agents run as headless **Claude Code** (`claude -p`) on the runner, with Gradle, JDK 21 and Docker for the build, test and verify stages.

## Where the AI is
| Stage | Subagent | Decision the agent makes |
|---|---|---|
| spec | requirements-contract | Reads a raw ticket and writes testable acceptance criteria, an OpenAPI 3.1 contract and, if events are involved, an AsyncAPI contract |
| schema | database-migration | Designs a zero-downtime Flyway migration and its rollback; the lock-risk scanner is code |
| tests | test-design | Encodes every acceptance criterion as failing unit and Testcontainers tests before any code exists |
| implement | backend-implementation | Writes the production code that turns those tests green; in revision mode applies exactly what the reviewer asked |
| verify | quality-gate | Rebuilds from scratch in a fresh session, audits the diff for security, contract and FinOps violations, and routes failures |
| release | release-finops | Writes the decision-ready PR body and rollback runbook; the cost estimate is code |
| all | coordinator | Decides when to stop: "the spec is ambiguous, I will not guess, log FAILED" |

Sequencing, time limits, artefact validation, scope enforcement, the build gate, the commit step and the PR gate are deterministic code. The AI makes the judgment calls; the pipeline makes them safe and repeatable.

## Outputs
Everything is committed to `artefacts/<TICKET_KEY>/` and `src/` on `feature/<TICKET_KEY>` by the stage that produced it, authored as that agent (see `artefacts/README.md`). Start with `run_summary.md`: a plain-language account of the run built from `workflow_activity.log`, with the PR link and a **model usage and cost** table (model, tokens in/out/cached and USD per stage, from Claude Code's own usage report). Each GitHub job's summary shows the same text. The pull request body is `06-release-pr-summary.md`: acceptance-criteria coverage, contract changes, migration and rollback runbook, verification evidence, FinOps, deployment notes and a sign-off checklist.

## Running it
- **Queue a ticket:** add `inputs/tickets/<KEY>.md` (first line `# <KEY>: <summary>`, format in `inputs/tickets/README.md`) and merge it to `main`.
- **Scheduled:** at 06:00 UTC on weekdays `discover` picks the first ticket in `inputs/tickets/` that is not yet in `artefacts/processed_tickets.tsv`, claims it there, and the stages run on `feature/<KEY>`. Scheduled runs never use the fallback ticket.
- **Manual:** Actions → Backend SDLC Pipeline → Run workflow. Give a ticket key, or leave it empty to scan the queue; if nothing is pending the default fallback ticket `ORD-001` (`default-fallback-ticket/ticket.md`) is used.
- **Human gate:** the run ends with an open pull request labelled `sdlc` + `awaiting-human-review`. Review it like any other PR. **Approve and merge** to accept. **Request changes** with a comment (review body or inline comments) to start the `Backend SDLC PR Review Gate` workflow: it revises the implementation to your comment, re-runs the quality gate, and updates the PR. Repeat until satisfied.
- **Failures:** a stage that cannot proceed logs `FAILED`, the job goes red and `run_summary.md` on the feature branch says why. Fix the ticket or the code and start a manual run with the key; it resumes on the same branch.
- **Rerun a ticket:** start a manual run with its key. To let the schedule pick it again, delete its line from `artefacts/processed_tickets.tsv`. After merging, move the ticket file out of `inputs/tickets/`.

## Setup
1. **Secrets:** `ANTHROPIC_API_KEY` (required). `SDLC_GH_TOKEN` (optional PAT or GitHub App token): PRs opened with the default `GITHUB_TOKEN` do not trigger your other CI workflows; use this if you want them to.
2. **Repo setting:** Settings → Actions → General → *Allow GitHub Actions to create and approve pull requests* (needed with the default token).
3. **Variables (optional):** `AGENT_MODEL` (pin one Claude model id for every stage; blank = Opus for spec/schema/verify, Sonnet for tests/implement/release), `AGENT_MAX_BUDGET_USD` (per agent session, default 5), `AGENT_MAX_TURNS` (default 300), `SDLC_MAX_FIX_ROUNDS` (verify → implement fix rounds, default 2).
4. **Branch protection on `main`:** require a pull request review. That is what makes the gate a gate.
5. **First run:** Actions → Backend SDLC Pipeline → Run workflow with `ticket_key` = `ORD-001`. Watch the job summaries; review the PR when it opens.

### Running a stage locally
```bash
export TICKET_KEY=ORD-001 TICKET_PATH=default-fallback-ticket/ticket.md
git checkout -b feature/ORD-001
scripts/run-coordinator.sh spec        # then schema, tests, implement, verify, release
scripts/render-summary.sh              # artefacts/ORD-001/run_summary.md
```
Leave `SDLC_PUBLISH` unset locally: the release stage writes the artefacts and you open the PR yourself. The build gate is `./gradlew clean build` (unit tests, then Testcontainers integration tests; Docker required).

## Layout
```
.github/workflows/sdlc-pipeline.yaml    cron + manual: discover → spec → schema → tests → implement → verify → release (opens PR)
.github/workflows/sdlc-pr-review.yaml   pull_request_review: approve = recorded; request changes = revise → verify → release
.github/actions/sdlc-setup/             composite action: feature branch, JDK 21, Gradle, Python, Docker check, Claude Code
AGENTS.md                               global engineering & orchestration invariants every agent obeys
coordinator/agent.md, skill.md          the only agent the workflow calls
coordinator/subagents/<name>/           agent.md (contract) + skill.md (procedure) per stage, plus their scripts/references
scripts/                                deterministic glue (table below)
inputs/tickets/, inputs/context/        the ticket queue and supporting material (human-written, agent read-only)
default-fallback-ticket/ticket.md       ORD-001, used by manual runs when nothing is queued
artefacts/                              everything the pipeline produces (see artefacts/README.md)
src/main, src/test                      the Spring Boot service the agents build; build.gradle.kts has unit + integrationTest suites
```

## Scripts
| Script | Purpose |
|---|---|
| `scripts/discover-ticket.sh` | Picks the ticket: manual key, queue scan, or fallback; claims it in `processed_tickets.tsv` |
| `scripts/checkout-feature-branch.sh` | Resumes or creates `feature/<KEY>` so every job sees earlier stages' commits |
| `scripts/run-coordinator.sh <stage>` | Runs the coordinator agent for one stage, stops it on its done signal, validates outputs, runs the verify→implement fix loop |
| `scripts/validate-artefact.py <01..06>` | Checks a stage's JSON artefact: stage name, status/verdict, declared files exist, routing |
| `scripts/check-stage-scope.sh <01..06>` | Fails the stage if it wrote outside its allowed paths, edited a migration or deleted a test |
| `scripts/activity-log.sh` | Appends one line to the activity log |
| `scripts/start-run-log.sh` | Moves the previous run's log to `history/`, carrying over a PR rejection |
| `scripts/record-review.sh` | Turns a `pull_request_review` event into an `APPROVED`/`REJECTED` log line with the reviewer's comments |
| `scripts/render-summary.sh` | Turns the log into `run_summary.md` and the job summary, including the per-stage cost table |
| `scripts/record-usage.sh <stage> <json>` | Logs model, tokens and USD from Claude Code's usage report |
| `scripts/commit-artefacts.sh <agent> <msg>` | Commits `artefacts/` and `src/` as that agent and pushes to the stage's branch |
| `scripts/open-pr.sh pr` | Pushes the feature branch and opens or updates the pull request (release stage only) |
| `scripts/cleanup-stale-agents.sh` | Stops agent processes left over from earlier runs (self-hosted runners) |
| `coordinator/subagents/database-migration/scripts/check-lock-risk.sh` | Static PostgreSQL lock-contention and destructive-DDL linter |
| `coordinator/subagents/release-finops/scripts/estimate-infra-delta.py` | Deterministic monthly cloud cost delta from the spec and schema plan |


## Roadmap: Stage 07 — Autonomous Canary & Observability Gate

Next milestone extending the CIV pipeline from PR approval into production operations:

* **Contract-Driven Observability-as-Code:** Auto-generate OpenTelemetry instrumentation checks, Prometheus alerting rules (p99 latency, 5xx burn rate, Kafka consumer lag), and Grafana dashboard JSON from `01-openapi.yaml` and `01-asyncapi.yaml`.
* **Progressive Canary Orchestration:** An SRE subagent shifts production traffic incrementally (`5% → 25% → 50% → 100%`) via Argo Rollouts / Kubernetes ingress weights while polling live SLO health windows.
* **Automated SLO Rollback & Incident Brief:** Automatically halts rollout and reverts traffic on SLO breach, emitting a root-cause diagnostic artifact tied back to the originating commit and PR.
