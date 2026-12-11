#!/usr/bin/env bash
# Commit and push the stage's outputs so the run's state lives in the repo and the next job can see it.
# Usage: scripts/commit-artefacts.sh <agent> "<commit message>"
#   <agent>: coordinator, requirements-contract, database-migration, test-design, backend-implementation,
#            quality-gate, release-finops or pr-reviewer. The commit is authored as that agent; the push
#            uses the job's token. Branch comes from ARTEFACTS_BRANCH (default: current branch).
set -euo pipefail
agent="${1:?agent name required}"; msg="${2:?commit message required}"
branch="${ARTEFACTS_BRANCH:-$(git rev-parse --abbrev-ref HEAD)}"
case "$agent" in pr-reviewer) name="PR reviewer" ;; *) name="$agent agent" ;; esac
git config user.name "$name"
git config user.email "sdlc-${agent}@users.noreply.github.com"
git add -A artefacts/ src/ 2>/dev/null || git add -A artefacts/
if git diff --cached --quiet; then echo "No changes to commit."; exit 0; fi
git commit -q -m "$msg"
[ "${SDLC_NO_PUSH:-}" = "1" ] && { echo "Committed locally (SDLC_NO_PUSH=1): $(git rev-parse --short HEAD) $msg"; exit 0; }
for attempt in 1 2 3; do
  if git pull -q --rebase --autostash origin "$branch" 2>/dev/null || [ "$attempt" = 1 ]; then
    if git push -q origin "HEAD:$branch"; then
      echo "Committed to $branch by '$name': $(git rev-parse --short HEAD) $msg"; exit 0
    fi
  fi
  echo "Push attempt $attempt failed, retrying..."; sleep 5
done
echo "::error::Could not push to $branch"; exit 1
