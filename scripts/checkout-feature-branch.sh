#!/usr/bin/env bash
# Put the job on feature/<TICKET_KEY>: resume the remote branch if it exists, otherwise create it from the
# default branch. Every stage job runs this after actions/checkout so it sees what earlier stages committed.
set -euo pipefail
: "${TICKET_KEY:?TICKET_KEY must be set}"
branch="feature/${TICKET_KEY}"; base="${SDLC_BASE_BRANCH:-main}"
git fetch -q origin "+refs/heads/*:refs/remotes/origin/*"
if git show-ref --verify -q "refs/remotes/origin/$branch"; then
  git checkout -q -B "$branch" "origin/$branch"; echo "Resumed existing branch $branch at $(git rev-parse --short HEAD)"
else
  git checkout -q -B "$branch" "origin/$base"; echo "Created $branch from origin/$base at $(git rev-parse --short HEAD)"
fi
echo "branch=$branch" >> "${GITHUB_OUTPUT:-/dev/null}"
