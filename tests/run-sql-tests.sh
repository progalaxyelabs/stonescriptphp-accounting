#!/usr/bin/env bash
# stonescriptphp-accounting :: SQL test runner.
#
# Starts a THROWAWAY postgres:16 container (no network), loads the schema in the StoneScriptDB Gateway's
# deploy order, then runs every tests/sql/*.psql file (each is strict: ON_ERROR_STOP, the first failed
# assertion fails the run).
#
# Gateway order reproduced here (stonescriptdb-gateway src/api/migrate.rs): types -> tables (one file at a
# time, dependency order; our basenames already sort parent-before-child) -> functions (sorted by file name,
# each file executed whole) -> migrations. The functions are then deployed a SECOND time, because the gateway
# redeploys every function file on every migrate: the trigger-creating DO blocks must be idempotent.
#
# Usage: tests/run-sql-tests.sh [test-file-glob]     e.g. tests/run-sql-tests.sh '02*'
# Needs: docker. Never touches any real database: the container is created here and removed on exit.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATTERN="${1:-*}"
NAME="accounting-sqltest-$$"
IMAGE="${ACCOUNTING_TEST_PG_IMAGE:-postgres:16}"

cleanup() { docker rm -f "$NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT

docker run -d --name "$NAME" --network none -e POSTGRES_PASSWORD=pw -e POSTGRES_DB=accounting_test \
    -v "$ROOT:/pkg:ro" "$IMAGE" >/dev/null
for _ in $(seq 90); do
    if docker exec "$NAME" pg_isready -h 127.0.0.1 -U postgres -d accounting_test >/dev/null 2>&1; then break; fi
    sleep 1
done
# the image restarts postgres once after init; wait for a real query to work
for _ in $(seq 30); do
    if docker exec "$NAME" psql -h 127.0.0.1 -U postgres -d accounting_test -tAc 'SELECT 1' >/dev/null 2>&1; then break; fi
    sleep 1
done

psql_file() { docker exec -e PGOPTIONS='-c client_min_messages=warning' "$NAME" psql -h 127.0.0.1 -U postgres -d accounting_test -v ON_ERROR_STOP=1 -q -f "$1"; }

sorted() { find "$ROOT/src" -path "*/Schema/$1/*.pgsql" | awk -F/ '{print $NF"\t"$0}' | sort | cut -f2- | sed "s#^$ROOT#/pkg#"; }

echo "== deploy tables"
while IFS= read -r f; do echo "   $(basename "$f")"; psql_file "$f" >/dev/null; done < <(sorted tables)
for pass in 1 2; do
    echo "== deploy functions (pass $pass)"
    n=0
    while IFS= read -r f; do psql_file "$f" >/dev/null; n=$((n + 1)); done < <(sorted functions)
    echo "   $n function files"
done

rc=0
failed=""
for t in "$ROOT"/tests/sql/$PATTERN.psql; do
    [ -e "$t" ] || continue
    name="$(basename "$t")"
    echo "== $name"
    # each test file runs in its own fresh database cloned from the deployed one (no cross-test state)
    docker exec "$NAME" psql -h 127.0.0.1 -U postgres -d postgres -q -v ON_ERROR_STOP=1 \
        -c "DROP DATABASE IF EXISTS accounting_case" -c "CREATE DATABASE accounting_case TEMPLATE accounting_test" >/dev/null
    # pipefail (set above): the pipeline fails when psql fails, whatever sed does
    if ! docker exec "$NAME" psql -h 127.0.0.1 -U postgres -d accounting_case -v ON_ERROR_STOP=1 -q -f "/pkg/tests/sql/$name" 2>&1 \
        | sed 's/^psql:[^ ]* NOTICE:  /   /'; then
        rc=1
        failed="$failed $name"
    fi
done
if [ -n "$failed" ]; then
    echo "!! FAILED:$failed"
    exit 1
fi
echo "== ALL SQL TEST FILES PASSED"
exit $rc
