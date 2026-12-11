#!/usr/bin/env python3
"""
Coordinator artefact validator. Usage: validate-artefact.py <stage 01..06>  (needs TICKET_KEY in env)
Checks the stage's primary JSON artifact exists, parses, names the right stage, carries an allowed
status/verdict, and that files it claims to have written exist. Prints STATUS=... (and ROUTE_TO=... for
Stage 05) on stdout for the Coordinator to read.
Exit codes: 0 = valid, 3 = stage reported ESCALATE (valid but terminal), 1 = malformed, 2 = usage error.
"""
import json
import os
import sys
from pathlib import Path

BASE = f"artefacts/{os.environ.get('TICKET_KEY', '')}"

RULES = {
    "01": {"file": f"{BASE}/01-spec.json", "stage": "01-requirements-and-contract",
           "field": "status", "allowed": {"COMPLETED", "ESCALATE"}},
    "02": {"file": f"{BASE}/02-schema-plan.json", "stage": "02-database-and-migration",
           "field": "status", "allowed": {"COMPLETED", "SKIPPED", "ESCALATE"}},
    "03": {"file": f"{BASE}/03-tdd-manifest.json", "stage": "03-test-driven-verification",
           "field": "status", "allowed": {"COMPLETED", "ESCALATE"}},
    "04": {"file": f"{BASE}/04-implementation-report.json", "stage": "04-backend-implementation",
           "field": "status", "allowed": {"COMPLETED", "ESCALATE"}},
    "05": {"file": f"{BASE}/05-verification-report.json", "stage": "05-security-and-quality-gate",
           "field": "verdict", "allowed": {"PASS", "FAIL", "ESCALATE"}},
    "06": {"file": f"{BASE}/06-finops-report.json", "stage": "06-release-and-finops",
           "field": "status", "allowed": {"AWAITING_HUMAN_APPROVAL", "ESCALATE"}},
}
ROUTABLE = {"01-requirements-and-contract", "02-database-and-migration",
            "03-test-driven-verification", "04-backend-implementation"}


def main() -> int:
    if not os.environ.get("TICKET_KEY"):
        print("TICKET_KEY must be set", file=sys.stderr)
        return 2
    if len(sys.argv) != 2 or sys.argv[1] not in RULES:
        print("usage: validate-artefact.py <01|02|03|04|05|06>", file=sys.stderr)
        return 2
    stage = sys.argv[1]
    rule = RULES[stage]
    errors: list[str] = []

    path = Path(rule["file"])
    if not path.is_file():
        print(f"INVALID: {path} not found", file=sys.stderr)
        return 1
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"INVALID: {path} is not valid JSON: {exc}", file=sys.stderr)
        return 1
    if not isinstance(data, dict):
        print(f"INVALID: {path} must be a JSON object", file=sys.stderr)
        return 1

    if data.get("stage") != rule["stage"]:
        errors.append(f"'stage' is {data.get('stage')!r}, expected {rule['stage']!r}")
    value = data.get(rule["field"])
    if value not in rule["allowed"]:
        errors.append(f"'{rule['field']}' is {value!r}, expected one of {sorted(rule['allowed'])}")

    def require_files(key: str, extract=lambda x: x) -> None:
        for item in data.get(key, []) or []:
            p = extract(item)
            if not isinstance(p, str) or not Path(p).is_file():
                errors.append(f"{key}: declared file {p!r} does not exist on disk")

    # Stage-specific structural checks (only when the stage claims success)
    if value in {"COMPLETED", "PASS", "AWAITING_HUMAN_APPROVAL"} or value == "SKIPPED":
        if stage == "01" and value == "COMPLETED":
            if not Path(f"{BASE}/01-openapi.yaml").is_file():
                errors.append(f"{BASE}/01-openapi.yaml missing")
            acs = data.get("acceptance_criteria") or []
            if not acs:
                errors.append("acceptance_criteria is empty")
            ids = [ac.get("id") for ac in acs if isinstance(ac, dict)]
            if len(ids) != len(set(ids)):
                errors.append("acceptance_criteria ids are not unique")
        if stage == "02":
            if value == "COMPLETED" and not data.get("migration_files"):
                errors.append("COMPLETED schema plan lists no migration_files")
            require_files("migration_files")
            if "tables_affected" not in data:
                errors.append("tables_affected missing (required by Stage 06 estimator)")
        if stage == "03" and value == "COMPLETED":
            if not data.get("test_files"):
                errors.append("test_files is empty")
            require_files("test_files", lambda t: t.get("path") if isinstance(t, dict) else t)
            if not data.get("acceptance_criteria_coverage"):
                errors.append("acceptance_criteria_coverage is empty")
        if stage == "04" and value == "COMPLETED":
            build = data.get("build") or {}
            if build.get("exit_code") != 0:
                errors.append(f"build.exit_code is {build.get('exit_code')!r}, expected 0")
            require_files("files_created")
        if stage == "05" and value == "PASS":
            build = data.get("build") or {}
            if build.get("exit_code") != 0:
                errors.append(f"PASS verdict but build.exit_code is {build.get('exit_code')!r}")
        if stage == "06" and value == "AWAITING_HUMAN_APPROVAL":
            if not Path(f"{BASE}/06-release-pr-summary.md").is_file():
                errors.append(f"{BASE}/06-release-pr-summary.md missing")

    route_to = None
    if stage == "05" and value == "FAIL":
        route_to = data.get("route_to")
        if route_to not in ROUTABLE:
            errors.append(f"FAIL verdict needs route_to in {sorted(ROUTABLE)}, got {route_to!r}")

    if errors:
        for e in errors:
            print(f"INVALID: {e}", file=sys.stderr)
        return 1

    print(f"STATUS={value}")
    if route_to:
        print(f"ROUTE_TO={route_to[:2]}")
    return 3 if value == "ESCALATE" else 0


if __name__ == "__main__":
    sys.exit(main())
