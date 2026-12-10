# AI-SDLC-Java-Backend-Project

Java 21 / Spring Boot 3.4 backend built and verified by a six-stage, multi-agent SDLC pipeline.
Global rules for every stage live in [`AGENTS.md`](AGENTS.md). Each stage has its own `SKILL.md`
under `sdlc-stages/`.

## Layout

```
AI-SDLC-Java-Backend-Project/
├── AGENTS.md               # Global engineering & orchestration invariants (all stages)
├── README.md
├── build.gradle.kts        # Gradle build: unit (test) and integration (integrationTest) suites
├── settings.gradle.kts
├── gradlew / gradlew.bat   # Gradle wrapper (always use ./gradlew)
├── gradle/wrapper/
├── sdlc-stages/            # One directory per pipeline stage
│   ├── 01-requirements-and-contract/   # Ticket -> 01-spec.json, OpenAPI, AsyncAPI
│   ├── 02-database-and-migration/      # Spec -> Flyway migration + lock-risk check
│   ├── 03-test-driven-verification/    # Failing JUnit 5 / Testcontainers tests
│   ├── 04-backend-implementation/      # Production code to pass Stage 03 tests
│   ├── 05-security-and-quality-gate/   # Independent build, SAST and spec audit
│   └── 06-release-and-finops/          # PR summary, rollback runbook, FinOps report
└── src/
    ├── main/               # Application code and Flyway migrations
    └── test/               # *Test.java (unit) and *IT.java (integration)
```

## Pipeline

| Stage | Reads | Writes |
|---|---|---|
| 01 | ticket, existing code | `artifacts/01-spec.json`, `artifacts/01-openapi.yaml`, `artifacts/01-asyncapi.yaml` |
| 02 | `01-spec.json` | `artifacts/02-schema-plan.json`, `src/main/resources/db/migration/V*.sql` |
| 03 | Stage 01 and 02 artifacts | `artifacts/03-tdd-manifest.json`, `src/test/java/**` |
| 04 | Stage 01 to 03 artifacts, failing tests | `artifacts/04-implementation-report.json`, `src/main/java/**` |
| 05 | everything above, `git diff` | `artifacts/05-verification-report.json` |
| 06 | all artifacts, `artifacts/pipeline-telemetry.json` | `artifacts/06-release-pr-summary.md`, `artifacts/06-finops-report.json` |

All commands and paths in the stage skills are relative to this directory (the project root).

## Build

```bash
./gradlew clean build        # Build gate used by Stage 04 and Stage 05 (unit + integration tests)
./gradlew test               # Unit tests only (*Test.java)
./gradlew integrationTest    # Testcontainers integration tests only (*IT.java); requires Docker
```

## Stage helper scripts

```bash
bash sdlc-stages/02-database-and-migration/scripts/check-lock-risk.sh src/main/resources/db/migration/V<version>__<description>.sql

python3 sdlc-stages/06-release-and-finops/scripts/estimate-infra-delta.py \
  --spec artifacts/01-spec.json \
  --schema artifacts/02-schema-plan.json \
  --telemetry artifacts/pipeline-telemetry.json \
  --out artifacts/06-finops-report.json
```
