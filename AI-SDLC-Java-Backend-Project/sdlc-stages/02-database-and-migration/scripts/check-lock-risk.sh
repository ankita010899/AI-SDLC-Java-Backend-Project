```bash
#!/usr/bin/env bash
set -euo pipefail

# Deterministic PostgreSQL DDL Lock-Contention & Zero-Downtime Linter
# Used by Stage 02 Subagent before handing off to Stage 03 (TDD).

MIGRATION_FILE="${1:-}"

if [[ -z "$MIGRATION_FILE" || ! -f "$MIGRATION_FILE" ]]; then
  echo "ERROR: Valid migration SQL file path is required." >&2
  exit 1
fi

ERRORS=0
SQL_UPPER=$(tr '[:lower:]' '[:upper:]' < "$MIGRATION_FILE")

echo "Scanning $MIGRATION_FILE for PostgreSQL lock-contention and destructive DDL risks..."

# 1. Prevent blocking CREATE INDEX without CONCURRENTLY
if echo "$SQL_UPPER" | grep -E "CREATE[[:space:]]+(UNIQUE[[:space:]]+)?INDEX" | grep -qv "CONCURRENTLY"; then
  echo "FAIL [LOCK-01]: 'CREATE INDEX' detected without 'CONCURRENTLY'. This acquires a SHARE lock and blocks writes." >&2
  ERRORS=$((ERRORS + 1))
fi

# 2. If CONCURRENTLY is used, verify Flyway transaction override header exists
if echo "$SQL_UPPER" | grep -q "CONCURRENTLY"; then
  if ! grep -qi "flyway:executeInTransaction=false" "$MIGRATION_FILE"; then
    echo "FAIL [FLYWAY-01]: 'CONCURRENTLY' requires '-- flyway:executeInTransaction=false' at the top of the file." >&2
    ERRORS=$((ERRORS + 1))
  fi
fi

# 3. Block destructive DROP TABLE / DROP COLUMN in single-step migrations
if echo "$SQL_UPPER" | grep -Eq "DROP[[:space:]]+(TABLE|COLUMN)"; then
  echo "FAIL [DESTRUCTIVE-01]: 'DROP TABLE' or 'DROP COLUMN' detected. Use expand-and-contract deprecation instead." >&2
  ERRORS=$((ERRORS + 1))
fi

# 4. Block ALTER COLUMN TYPE (causes ACCESS EXCLUSIVE lock + full table rewrite)
if echo "$SQL_UPPER" | grep -Eq "ALTER[[:space:]]+TABLE.*ALTER[[:space:]]+COLUMN.*TYPE"; then
  echo "FAIL [LOCK-02]: 'ALTER COLUMN ... TYPE' triggers a full table rewrite under ACCESS EXCLUSIVE lock." >&2
  ERRORS=$((ERRORS + 1))
fi

# 5. Block VACUUM FULL or LOCK TABLE statements
if echo "$SQL_UPPER" | grep -Eq "(VACUUM[[:space:]]+FULL|LOCK[[:space:]]+TABLE)"; then
  echo "FAIL [LOCK-03]: Explicit 'LOCK TABLE' or 'VACUUM FULL' is prohibited in automated migrations." >&2
  ERRORS=$((ERRORS + 1))
fi

if [[ "$ERRORS" -gt 0 ]]; then
  echo "Migration check failed with $ERRORS violation(s)." >&2
  exit 1
fi

echo "PASS: Zero lock-contention or destructive DDL violations found."
exit 0