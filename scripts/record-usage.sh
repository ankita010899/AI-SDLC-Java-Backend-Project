#!/usr/bin/env bash
# Record which model a stage used, the tokens it burnt and the cost Claude Code reported.
# Usage: scripts/record-usage.sh <stage> <claude-json-output>
#   <claude-json-output> is the stdout of `claude -p --output-format json`: one JSON object with
#   total_cost_usd, usage{input_tokens,output_tokens,cache_read_input_tokens,cache_creation_input_tokens}
#   and modelUsage{<model>: {...}}. Logs
#   <ts> | coordinator | USAGE | stage=<stage> model=<model> in=<n> out=<n> cache_read=<n> cache_write=<n> usd=<x.xxxx>
set -euo pipefail
stage="${1:?stage required}"; json="${2:?claude json output file required}"
line="stage=$stage model=${AGENT_MODEL:-unknown} tokens not reported (the agent was stopped before it printed its usage)"
if [ -s "$json" ] && grep -q '"total_cost_usd"\|"usage"' "$json"; then
  line=$(python3 - "$json" "$stage" "${AGENT_MODEL:-}" <<'PY'
import json, sys
raw = open(sys.argv[1], encoding="utf-8", errors="replace").read().strip()
obj = None
try:
    obj = json.loads(raw)
except ValueError:  # stream-json fallback: take the last result object
    for l in raw.splitlines():
        try:
            o = json.loads(l)
            if o.get("type") == "result": obj = o
        except ValueError: pass
if not isinstance(obj, dict): sys.exit(1)
u = obj.get("usage") or {}
models = list((obj.get("modelUsage") or {}).keys())
model = sys.argv[3] or (models[0] if models else "unknown")
usd = obj.get("total_cost_usd")
print(f"stage={sys.argv[2]} model={model} in={u.get('input_tokens',0)} out={u.get('output_tokens',0)} "
      f"cache_read={u.get('cache_read_input_tokens',0)} cache_write={u.get('cache_creation_input_tokens',0)} "
      f"usd={usd:.4f}" if isinstance(usd,(int,float)) else
      f"stage={sys.argv[2]} model={model} in={u.get('input_tokens',0)} out={u.get('output_tokens',0)} "
      f"cache_read={u.get('cache_read_input_tokens',0)} cache_write={u.get('cache_creation_input_tokens',0)} usd=n/a")
PY
) || line="stage=$stage model=${AGENT_MODEL:-unknown} tokens not reported (usage JSON unreadable)"
fi
if [ -n "${TICKET_KEY:-}" ]; then scripts/activity-log.sh coordinator USAGE "$line"; else mkdir -p artefacts/_discovery; echo "$line" > artefacts/_discovery/last_usage.txt; fi
echo "Usage: $line"
