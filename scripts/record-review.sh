#!/usr/bin/env bash
# Turn a pull_request_review event into the human-gate decision for the ticket's activity log.
# Reads $GITHUB_EVENT_PATH; writes ticket_key, ticket_path, decision, pr_number, pr_url to $GITHUB_OUTPUT.
#   approved          -> pr-reviewer | APPROVED | approved by <user>: <body>
#   changes_requested -> pr-reviewer | REJECTED | changes requested by <user>: <body> // <file:line> <comment> ...
#   commented         -> nothing (decision=none)
set -euo pipefail
ev="${GITHUB_EVENT_PATH:?GITHUB_EVENT_PATH must be set}"
read -r state user pr_number pr_url head_ref labels < <(python3 - "$ev" <<'PY'
import json, sys
e = json.load(open(sys.argv[1]))
r, pr = e["review"], e["pull_request"]
print(r.get("state",""), r["user"]["login"], pr["number"], pr["html_url"], pr["head"]["ref"],
      ",".join(l["name"] for l in pr.get("labels", [])) or "-")
PY
)
body="$(python3 -c 'import json,sys;print((json.load(open(sys.argv[1]))["review"].get("body") or "").strip())' "$ev")"
out() { echo "$1=$2" >> "${GITHUB_OUTPUT:-/dev/stdout}"; }
case "$head_ref" in feature/*) key="${head_ref#feature/}" ;; *) echo "Not an SDLC branch ($head_ref); ignoring."; out decision none; out ticket_key ""; exit 0 ;; esac
case ",$labels," in *,sdlc,*) ;; *) echo "PR #$pr_number has no 'sdlc' label; ignoring."; out decision none; out ticket_key ""; exit 0 ;; esac
export TICKET_KEY="$key"
path="inputs/tickets/$key.md"; [ -s "$path" ] || path="default-fallback-ticket/ticket.md"
out ticket_key "$key"; out ticket_path "$path"; out pr_number "$pr_number"; out pr_url "$pr_url"
case "$state" in
  approved)
    scripts/activity-log.sh pr-reviewer APPROVED "approved by $user${body:+: $body} ($pr_url)"
    out decision approved ;;
  changes_requested)
    review_id="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["review"]["id"])' "$ev")"
    inline=""
    if raw="$(gh api "repos/${GITHUB_REPOSITORY}/pulls/${pr_number}/reviews/${review_id}/comments" \
         --jq '.[] | "\(.path):\(.line // .original_line // "?") \(.body | gsub("\n"; " "))"' 2>/dev/null)"; then
      inline="$(printf '%s\n' "$raw" | sed '/^$/d' | paste -sd '~' - | sed 's/~/ \/\/ /g')"
    fi
    msg="changes requested by $user${body:+: $body}${inline:+ // $inline} ($pr_url)"
    scripts/activity-log.sh pr-reviewer REJECTED "$msg"
    out decision changes_requested ;;
  *) echo "Review state '$state' needs no action."; out decision none ;;
esac
echo "decision recorded: $state by $user on $head_ref"
