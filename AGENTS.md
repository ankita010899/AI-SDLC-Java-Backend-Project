# AGENTS.md — Global Engineering & Orchestration Invariants

This repository is governed by a deterministic **Backend SDLC Multi-Agent Orchestrator**. Every subagent invoked across stages `01` through `06` must obey these global constraints alongside its stage-specific `SKILL.md`.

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
- **Working Directory:** All paths and commands in every `SKILL.md` are relative to the repository root (the directory containing `AGENTS.md`, `build.gradle.kts`, and `sdlc-stages/`).
- **Worktree Isolation:** Subagents operate exclusively inside an assigned temporary Git worktree. Never push directly to `main`, `master`, or `release/*`.
- **Stage Scope Enforcement:**
    - Stages `01` and `02` may only emit specification and migration artifacts.
    - Stage `03` (TDD) may only create/edit files under `src/test/**`.
    - Stage `04` (Implementation) may only create/edit files under `src/main/**`.
- **Forbidden Paths:** Never read, modify, or log `.env`, `secrets/**`, `application-prod.yml`, or `.github/workflows/**`.

---

## 4. Security & Resilience Guardrails
- **Zero Hardcoded Secrets:** Credentials, API keys, and tokens must resolve via environment variables or Vault placeholders.
- **Input Validation:** Validate all external REST inputs with Jakarta Bean Validation (`@Valid`, `@NotNull`, `@Size`).
- **Fault Tolerance:** External HTTP/broker calls must define explicit timeouts and Resilience4j circuit breakers/retries.
- **SQL Safety:** Parameterized queries only; string concatenation in JPQL or native SQL is prohibited.

---

## 5. FinOps & Execution Protocol
- **Artifact-First Handoffs:** Do not pass conversational summaries between stages. Emit only the strict JSON/YAML/SQL/Code artifacts defined in your stage `SKILL.md`.
- **Token & Retry Discipline:**
    - Maximum repair iterations per stage: **3 attempts**.
    - If blocked by an ambiguous requirement, missing schema, or hard budget threshold, **halt immediately** and emit a structured `ESCALATE` status payload rather than guessing.
- **Cloud Cost Awareness:** Flag any design choice that introduces high-cardinality indexes, unbounded Kafka retention, or cross-AZ chatty RPC loops.
