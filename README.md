# Backend SDLC Multi-Agent Orchestrator

An **AI-Native Backend SDLC Pipeline** built with **Java 21, Spring Boot 3.4, Gradle, and Testcontainers**. 

Instead of letting a single LLM generate unverified code, this orchestrator enforces a deterministic **Coordinator–Implementor–Verifier (CIV)** workflow across 6 specialized stages—gating every AI-generated change behind OpenAPI contracts, zero-downtime database checks, TDD Testcontainers suites, and real-time FinOps budget caps.

---

## Architecture & Pipeline Flow
[Feature Ticket]
│
▼
┌─────────────────┐
│   COORDINATOR   │ ◄── Enforces AGENTS.md invariants, Git worktree isolation & USD token caps
└────────┬────────┘
│
├──► 01. Requirements & Contract  ──► OpenAPI 3.1 + AsyncAPI specs
├──► 02. Database & Migration     ──► Zero-downtime Flyway SQL + DDL lock linter
├──► 03. TDD Verification (STLC)  ──► Failing JUnit 5 + Testcontainers (*IT.java)
├──► 04. Backend Implementation   ──► Spring Boot code in isolated worktree (src/main)
├──► 05. Security & Quality Gate  ──► Blind adversarial audit + ./gradlew clean check
└──► 06. Release & FinOps         ──► PR summary, rollback plan & monthly AWS/GCP cost delta


### Why This Architecture?
* **Eval-Driven Development (TDD First):** Stage `03` writes failing unit and Testcontainers (PostgreSQL + Kafka) tests *before* Stage `04` writes application code. Stage `04` is strictly blocked from editing `src/test/**`.
* **Blind Adversarial Verification:** Stage `05` runs in a fresh context without seeing Stage `04`'s reasoning, auditing `git diff` against specs, security rules, and `./gradlew clean check`.
* **FinOps & Cost Guardrails:** Tracks live token spend per stage against a hard USD budget cap (`max_retries = 3`) and calculates projected monthly cloud infrastructure deltas (RDS storage/IOPS, Kafka partitions) before human merge approval.

---

## Repository Structure

backend-sdlc-orchestrator/
├── AGENTS.md                                  # Global Java 21 / Spring Boot & security invariants
├── build.gradle.kts                           # Java 21 + Spring Boot 3.4 + Testcontainers suites
├── sdlc-stages/                               # Progressive-disclosure subagent skills
│   ├── 01-requirements-and-contract/          # SKILL.md + OpenAPI 3.1 reference template
│   ├── 02-database-and-migration/             # SKILL.md + PostgreSQL lock-risk bash linter
│   ├── 03-test-driven-verification/           # SKILL.md (JUnit 5 & Testcontainers rules)
│   ├── 04-backend-implementation/             # SKILL.md (Scoped src/main implementation)
│   ├── 05-security-and-quality-gate/          # SKILL.md (SAST, CVE & spec compliance critic)
│   └── 06-release-and-finops/                 # SKILL.md + deterministic cloud cost estimator
└── orchestrator-core/                         # Java 21 state machine, Git worktree & budget engine
Tech Stack
Core Runtime: Java 21 (Virtual Threads), Spring Boot 3.4, Gradle (Kotlin DSL)

Verification & Testing: JUnit 5, AssertJ, Mockito, Testcontainers (PostgreSQL & Apache Kafka)

Resilience & Migrations: Resilience4j, Flyway, OpenAPI 3.1 / RFC 7807 ProblemDetail

Agent Standards: AGENTS.md + stage-scoped SKILL.md contracts with deterministic Python/Bash validators

Quick Start
Prerequisites
Java 21+

Docker (required for Testcontainers PostgreSQL & Kafka suites)

Python 3.10+ (for Stage 06 FinOps estimator)

Run Verification Suite
Bash
# Run fast unit tests (*Test.java)
./gradlew test

# Run full build + Testcontainers integration tests (*IT.java)
./gradlew clean check
