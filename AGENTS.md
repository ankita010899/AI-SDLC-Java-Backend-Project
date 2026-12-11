# AGENTS.md — Global Engineering & Orchestration Invariants

This repository is governed by a deterministic **Backend SDLC Multi-Agent Orchestrator**. Every subagent the coordinator invokes (`coordinator/subagents/<name>/`) must obey these global constraints alongside its own `agent.md` and `skill.md`.

---

## 1. Tech Stack & Coding Standards
- **Runtime & Framework:** Java 21 (Virtual Threads enabled), Spring Boot 3.4+, Gradle (`./gradlew`).
- **Architecture:** Clean layered architecture (`controller` -> `service` -> `repository`).
- **Dependency Injection:** Constructor injection only (`@RequiredArgsConstructor` or explicit constructors). Field injection (`@Autowired` on fields) is strictly forbidden.
- **DTOs & Immutability:** Use Java `record` types for all REST payloads, Kafka event schemas, and internal state transfers. Never expose JPA `@Entity` classes directly in controllers.
- **Messaging:** Apache Kafka with idempotent producers, explicit Dead Letter Topics (`*.dlq`), and schema-validated JSON/Avro payloads.
- **Database:** PostgreSQL with Flyway versioned migrations (`V<version>__<description>.sql`). Never use `spring.jpa.hibernate.ddl-auto=update` or `create`.

---

## 2. Testing & Verification Rules
- **Unit Tests:** JUnit 5 + AssertJ + Mockito (`*Test.java`).
- **Integration Tests:** Testcontainers (`*IT.java`) with real PostgreSQL and Kafka containers. In-memory databases (H2) are banned.
- **Build Gate:** Code is never considered complete unless `./gradlew clean build` exits with code `0`.

---

## 3. File System & Sandbox Boundaries
- **Working Directory:** All paths and commands in every `agent.md`/`skill.md` are relative to the repository root (the directory containing `AGENTS.md`, `build.gradle.kts`, and `coordinator/`).
- **Pipeline Input (`inputs/`, `default-fallback-ticket/`):** Human-authored only. The requirements-contract subagent reads the ticket named by `TICKET_PATH` and `inputs/context/**`; no agent may write there.
- **Pipeline Output (`artefacts/<TICKET_KEY>/`):** Every stage writes its handoff artefacts here and reads only prior stages' artefacts from here. The activity log `workflow_activity.log` in that folder is the single record of what every agent did.
- **Branch Isolation:** Every ticket runs on `feature/<TICKET_KEY>`. Agents never run `git commit` or `git push`; the workflow commits each stage's output, authored as that agent. Never push to `main`, `master`, or `release/*`.
- **Publishing & Human Gate:** Only the release-finops subagent, via `scripts/open-pr.sh`, pushes the feature branch and opens the pull request, and only when `SDLC_PUBLISH=true`. The pull request review is the human gate: nothing in the pipeline ever merges, approves, or dismisses a review.
- **Stage Scope Enforcement:**
    - requirements-contract and database-migration may only emit specification and migration artefacts (plus one new Flyway file).
    - test-design may only create/edit files under `src/test/**`.
    - backend-implementation may only create/edit files under `src/main/**` (never migrations, never `application-prod.yml`).
    - quality-gate and release-finops write only their own artefacts. `scripts/check-stage-scope.sh` enforces all of this after every stage.
- **Forbidden Paths:** Never read, modify, or log `.env`, `secrets/**`, `application-prod.yml`, or `.github/workflows/**`.

---

## 4. Security & Resilience Guardrails
- **Zero Hardcoded Secrets:** Credentials, API keys, and tokens must resolve via environment variables or Vault placeholders.
- **Input Validation:** Validate all external REST inputs with Jakarta Bean Validation (`@Valid`, `@NotNull`, `@Size`).
- **Fault Tolerance:** External HTTP/broker calls must define explicit timeouts and Resilience4j circuit breakers/retries.
- **SQL Safety:** Parameterized queries only; string concatenation in JPQL or native SQL is prohibited.

---

## 5. FinOps & Execution Protocol
- **Artefact-First Handoffs:** Do not pass conversational summaries between stages. Emit only the strict JSON/YAML/SQL/Code artefacts defined in your `skill.md`, and one `DONE`/`FAILED` line in the activity log.
- **Token & Retry Discipline:**
    - Maximum build/repair iterations inside one stage: **3 attempts**; quality-gate fix rounds are bounded by the workflow (`SDLC_MAX_FIX_ROUNDS`).
    - If blocked by an ambiguous requirement, missing schema, or budget threshold, **halt immediately**: emit the artefact with `"status": "ESCALATE"` and log `FAILED` with the reason rather than guessing. The failed run and its `run_summary.md` are how a human finds out.
- **Cloud Cost Awareness:** Flag any design choice that introduces high-cardinality indexes, unbounded Kafka retention, or cross-AZ chatty RPC loops.
