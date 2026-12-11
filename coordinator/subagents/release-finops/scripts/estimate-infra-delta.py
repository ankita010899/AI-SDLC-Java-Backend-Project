#!/usr/bin/env python3
"""
Deterministic Cloud Infrastructure & LLM Pipeline FinOps Estimator.
Reads Stage 01 spec, Stage 02 schema plan, and Coordinator token telemetry
to produce an auditable FinOps JSON report for Stage 06.
"""

import argparse
import json
import sys
from pathlib import Path

# Baseline unit pricing assumptions (AWS us-east-1 / eu-central-1 equivalents)
COST_PER_NEW_TABLE_MONTHLY_USD = 4.50       # Baseline RDS storage + automated backup overhead
COST_PER_NEW_INDEX_MONTHLY_USD = 6.00       # Additional B-tree IOPS + WAL/storage footprint
COST_PER_KAFKA_PRODUCER_MONTHLY_USD = 6.50  # Managed Kafka (MSK) partition + retention overhead


def load_json(path: str, required: bool, label: str) -> dict:
    """Load a pipeline artifact. Required artifacts abort the run when missing so Stage 06
    can never emit a clean report for a pipeline whose upstream stages never ran."""
    file_path = Path(path)
    if not file_path.exists():
        if required:
            print(f"ERROR: required {label} artifact not found at {file_path}", file=sys.stderr)
            sys.exit(2)
        print(f"WARNING: optional {label} artifact not found at {file_path}; using empty values", file=sys.stderr)
        return {}
    with file_path.open("r", encoding="utf-8") as f:
        return json.load(f)


def main() -> None:
    parser = argparse.ArgumentParser(description="Estimate SDLC LLM & Cloud Infra FinOps Delta")
    parser.add_argument("--spec", required=True, help="Path to artefacts/<TICKET_KEY>/01-spec.json")
    parser.add_argument("--schema", required=True, help="Path to artefacts/<TICKET_KEY>/02-schema-plan.json")
    parser.add_argument("--telemetry", required=False, default=None, help="Optional JSON telemetry ledger; omit when spend is tracked in the activity log")
    parser.add_argument("--out", required=True, help="Output path for artefacts/<TICKET_KEY>/06-finops-report.json")
    args = parser.parse_args()

    spec = load_json(args.spec, required=True, label="Stage 01 spec")
    schema = load_json(args.schema, required=True, label="Stage 02 schema plan")
    telemetry = load_json(args.telemetry, required=False, label="Coordinator telemetry") if args.telemetry else {}

    if spec.get("status") != "COMPLETED":
        print(f"ERROR: Stage 01 spec status is {spec.get('status')!r}, expected 'COMPLETED'", file=sys.stderr)
        sys.exit(2)
    if schema.get("status") not in ("COMPLETED", "SKIPPED"):
        print(f"ERROR: Stage 02 schema plan status is {schema.get('status')!r}, expected 'COMPLETED' or 'SKIPPED'", file=sys.stderr)
        sys.exit(2)

    drivers = []
    monthly_delta = 0.0

    # 1. Estimate RDS storage & index impact from Stage 02
    for table in schema.get("tables_affected", []):
        table_name = table.get("table_name", "unknown")
        if table.get("operation") == "CREATE_TABLE":
            monthly_delta += COST_PER_NEW_TABLE_MONTHLY_USD
            drivers.append(
                f"New PostgreSQL table '{table_name}': +${COST_PER_NEW_TABLE_MONTHLY_USD:.2f}/mo baseline storage & backups"
            )
        for idx in table.get("indexes", []):
            monthly_delta += COST_PER_NEW_INDEX_MONTHLY_USD
            drivers.append(
                f"New B-tree index '{idx}' on '{table_name}': +${COST_PER_NEW_INDEX_MONTHLY_USD:.2f}/mo IOPS & WAL overhead"
            )

    # 2. Estimate Kafka topic/throughput impact from Stage 01
    producers = spec.get("affected_components", {}).get("kafka_producers", [])
    for producer in producers:
        monthly_delta += COST_PER_KAFKA_PRODUCER_MONTHLY_USD
        drivers.append(
            f"Kafka event stream for '{producer}': +${COST_PER_KAFKA_PRODUCER_MONTHLY_USD:.2f}/mo partition & retention estimate"
        )

    # 3. Aggregate LLM Pipeline Spend from Coordinator telemetry
    stage_metrics = telemetry.get("stage_metrics", [])
    total_llm_spend = round(sum(item.get("cost_usd", 0.0) for item in stage_metrics), 4)
    total_tokens = sum(item.get("tokens_in", 0) + item.get("tokens_out", 0) for item in stage_metrics)
    budget_cap = telemetry.get("budget_cap_usd", 1.50)

    report = {
        "stage": "06-release-and-finops",
        "status": "AWAITING_HUMAN_APPROVAL",
        "llm_pipeline_finops_note": "Per-stage model usage and cost are the USAGE lines of workflow_activity.log, rendered in run_summary.md.",
        "llm_pipeline_finops": {
            "budget_cap_usd": budget_cap,
            "total_llm_spend_usd": total_llm_spend,
            "budget_utilization_pct": round((total_llm_spend / budget_cap) * 100, 1) if budget_cap > 0 else 0.0,
            "total_tokens": total_tokens,
            "stage_breakdown": stage_metrics,
        },
        "cloud_runtime_finops": {
            "estimated_monthly_delta_usd": round(monthly_delta, 2),
            "cost_drivers": drivers,
            "spec_finops_flags": spec.get("finops_flags", []),
        },
    }

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with out_path.open("w", encoding="utf-8") as f:
        json.dump(report, f, indent=2)

    print(
        f"FinOps report generated at {out_path} | "
        f"LLM Spend: ${total_llm_spend:.4f} | Est. Monthly Infra Delta: +${monthly_delta:.2f}/mo"
    )


if __name__ == "__main__":
    main()