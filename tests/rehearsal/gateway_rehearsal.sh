#!/usr/bin/env bash
# stonescriptphp-accounting :: REAL StoneScriptDB Gateway rehearsal.
#
# Starts a throwaway postgres:16 container (published on 127.0.0.1 only) and a gateway binary bound to
# 127.0.0.1, then deploys this package's schema the way a consuming platform does (files staged into the
# platform's postgresql/{tables,functions} next to the app's own objects) and checks:
#   A. a FRESH database: create + 2 migrate passes complete (clean no-op redeploys), and the posting and
#      report functions work through the gateway's /call (JSON array -> jsonb parameter binding);
#   B. a database that PREDATES the package (an app table with data): migrate adds the accounting schema,
#      leaves the app data alone, completes, and accounting works on first call (lazy accounting_ensure_setup);
#   C. A and B end up with the same columns, indexes, constraints, functions and triggers.
#
# NEVER point this at a shared or production gateway or database: it creates both itself and removes
# them on exit.
#
# Usage: GATEWAY_BIN=/path/to/stonescriptdb-gateway WORK=/path/to/empty/scratch/dir bash tests/rehearsal/gateway_rehearsal.sh
# Needs: docker, curl, jq, tar.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
: "${GATEWAY_BIN:?set GATEWAY_BIN to a stonescriptdb-gateway binary}" "${WORK:?set WORK to an empty scratch dir}"
mkdir -p "$WORK"
PG="accounting-rh-pg-$$"
GW_PID=""
PASS=0
FAIL=0
pass() { echo "  ok:   $*"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $*" >&2; FAIL=$((FAIL + 1)); }
check() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (expected [$2], got [$3])"; fi; }
cleanup() {
    [ -n "$GW_PID" ] && kill "$GW_PID" 2>/dev/null
    docker rm -f "$PG" >/dev/null 2>&1
}
trap cleanup EXIT

# ---- postgres + gateway ------------------------------------------------------------------------------
docker run -d --name "$PG" -e POSTGRES_PASSWORD=pw -p 127.0.0.1::5432 postgres:16 >/dev/null
for _ in $(seq 60); do docker exec "$PG" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1 && break; sleep 1; done
for _ in $(seq 30); do docker exec "$PG" psql -h 127.0.0.1 -U postgres -tAc 'SELECT 1' >/dev/null 2>&1 && break; sleep 1; done
PG_PORT="$(docker port "$PG" 5432/tcp | head -1 | sed 's/.*://')"
q() { docker exec "$PG" psql -h 127.0.0.1 -U postgres -d "$1" -v ON_ERROR_STOP=1 -tAqc "$2"; }

GW_PORT="$(( 20000 + RANDOM % 20000 ))"
ADMIN_TOKEN="rehearsal-$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
mkdir -p "$WORK/data"
DATABASE_URL="postgres://postgres:pw@127.0.0.1:$PG_PORT/postgres" GATEWAY_HOST=127.0.0.1 GATEWAY_PORT="$GW_PORT" \
    DATA_DIR="$WORK/data" LOG_DIR="$WORK/logs" ADMIN_TOKEN="$ADMIN_TOKEN" ALLOWED_ADMIN_IPS=127.0.0.1 RUST_LOG=warn \
    "$GATEWAY_BIN" > "$WORK/gateway.log" 2>&1 &
GW_PID=$!
GW="http://127.0.0.1:$GW_PORT"
for _ in $(seq 60); do curl -sf "$GW/health" >/dev/null 2>&1 && break; sleep 1; done
echo "== gateway $(curl -s "$GW/health" | jq -r .version) on :$GW_PORT, postgres on :$PG_PORT"

api() { # api <method> <path> <json> [token]
    local args=(-s -m 120 -o "$WORK/resp.json" -w '%{http_code}' -X "$1" "$GW$2" -H 'Content-Type: application/json')
    [ -n "${4:-}" ] && args+=(-H "Authorization: Bearer $4")
    [ -n "${3:-}" ] && args+=(-d "$3")
    HTTP=$(curl "${args[@]}")
}
TOKEN=""      # deploy-scope token: create database, migrate
RT_TOKEN=""   # runtime-scope token: /call
register() {
    api POST /platform/register "{\"platform\":\"$1\"}" "$ADMIN_TOKEN"
    case "$HTTP" in 2??) ;; *) fail "register $1: HTTP $HTTP $(cat "$WORK/resp.json")"; exit 1 ;; esac
    api POST /admin/platform-token "{\"platform\":\"$1\",\"scope\":\"deploy\"}" "$ADMIN_TOKEN"
    TOKEN=$(jq -r .token "$WORK/resp.json")
    [ -n "$TOKEN" ] && [ "$TOKEN" != null ] || { fail "deploy token for $1: HTTP $HTTP $(cat "$WORK/resp.json")"; exit 1; }
    api POST /admin/platform-token "{\"platform\":\"$1\",\"scope\":\"runtime\"}" "$ADMIN_TOKEN"
    RT_TOKEN=$(jq -r .token "$WORK/resp.json")
    [ -n "$RT_TOKEN" ] && [ "$RT_TOKEN" != null ] || { fail "runtime token for $1: HTTP $HTTP $(cat "$WORK/resp.json")"; exit 1; }
}
stage() { # stage <dir> <with_accounting:0|1>
    rm -rf "$1"; mkdir -p "$1/postgresql/tables" "$1/postgresql/functions" "$1/postgresql/migrations"
    printf 'CREATE TABLE app_customers (\n    id SERIAL PRIMARY KEY,\n    name TEXT NOT NULL\n);\n' > "$1/postgresql/tables/app_customers.pgsql"
    printf 'CREATE OR REPLACE FUNCTION app_ping()\nRETURNS TEXT\nLANGUAGE plpgsql\nAS $$\nBEGIN\n    RETURN %s;\nEND;\n$$;\n' "'pong'" > "$1/postgresql/functions/app_ping.pgsql"
    if [ "$2" = 1 ]; then
        # the real stager, as an app runs it (its .accounting-staged.json manifest rides along in the upload)
        php "$ROOT/bin/accounting-stage-tenant-schema" "$1/postgresql" >/dev/null || { fail "stager failed"; exit 1; }
    fi
}
upload() { # upload <platform> <dir>
    tar -czf "$WORK/schema.tar.gz" -C "$2" postgresql
    HTTP=$(curl -s -m 120 -o "$WORK/resp.json" -w '%{http_code}' -X POST "$GW/platform/$1/schema" \
        -H "Authorization: Bearer $TOKEN" -F "schema_name=main" -F "schema=@$WORK/schema.tar.gz")
}
migrate() { api POST /v2/migrate "{\"platform\":\"$1\",\"schema_name\":\"main\"}" "$TOKEN"; }
call() { # call <platform> <function> <params-json-array>
    api POST /call "{\"platform\":\"$1\",\"schema_name\":\"main\",\"function\":\"$2\",\"params\":$3}" "$RT_TOKEN"
}
is2xx() { case "$HTTP" in 2??) echo 2xx ;; *) echo "HTTP $HTTP: $(cut -c1-400 "$WORK/resp.json")" ;; esac; }
fullshape() {
    q "$1" "SELECT 'cols=' || (SELECT md5(string_agg(table_name || '.' || column_name || ':' || data_type || ':' || is_nullable || ':' || coalesce(column_default,''), ',' ORDER BY table_name, column_name))
                             FROM information_schema.columns WHERE table_schema='public' AND table_name LIKE 'accounting%')
          || ' idx=' || (SELECT md5(string_agg(indexname || '=' || indexdef, ';' ORDER BY indexname)) FROM pg_indexes WHERE schemaname='public' AND tablename LIKE 'accounting%')
          || ' con=' || (SELECT md5(string_agg(conrelid::regclass::text || '.' || conname || '=' || pg_get_constraintdef(oid), ';' ORDER BY conrelid::regclass::text, conname))
                           FROM pg_constraint WHERE connamespace = 'public'::regnamespace AND conrelid::regclass::text LIKE 'accounting%')
          || ' fns=' || (SELECT md5(string_agg(p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')', ';' ORDER BY p.proname, pg_get_function_identity_arguments(p.oid)))
                           FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.prokind = 'f' AND p.proname LIKE 'accounting%')
          || ' trg=' || (SELECT md5(string_agg(c.relname || '.' || t.tgname, ';' ORDER BY c.relname, t.tgname))
                           FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid WHERE NOT t.tgisinternal AND c.relname LIKE 'accounting%')"
}
NFN=$(find "$ROOT/src" -path '*/Schema/functions/*.pgsql' | wc -l)
NTB=$(find "$ROOT/src" -path '*/Schema/tables/*.pgsql' | wc -l)
RUN="bk$(date +%s)"

# ---- A. fresh database -------------------------------------------------------------------------------
PA="${RUN}a"
register "$PA"
stage "$WORK/A" 1
upload "$PA" "$WORK/A"; check "A upload app + accounting schema" 2xx "$(is2xx)"
api POST /admin/database/create "{\"platform\":\"$PA\",\"schema_name\":\"main\"}" "$TOKEN"; check "A create database" 2xx "$(is2xx)"
DBA="${PA}_main"
check "A all accounting tables created" "$NTB" "$(q "$DBA" "SELECT count(*) FROM pg_tables WHERE schemaname='public' AND tablename LIKE 'accounting\_%'")"
check "A one accounting function per file" "$NFN" "$(q "$DBA" "SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname LIKE 'accounting%'")"
check "A guard triggers installed (incl. the deferred balance trigger)" t \
    "$(q "$DBA" "SELECT count(*) >= 20 AND bool_or(tgname = 'accounting_journal_lines_balanced' AND tgdeferrable) FROM pg_trigger WHERE tgname LIKE 'accounting%'")"
for pass in 1 2; do
    migrate "$PA"; check "A migrate pass $pass" 200 "$HTTP"
    check "A migrate pass $pass status" completed "$(jq -r .status "$WORK/resp.json")"
done

SALE='["INV-1","2025-06-01",[{"taxable":"1000.00","cgst":"90.00","sgst":"90.00"}],"Ravi Stores","C-1","sundry_debtors",0,1180,null,"rehearsal"]'
call "$PA" accounting_post_sale_invoice "$SALE"
check "A /call accounting_post_sale_invoice (JSON array -> jsonb)" 2xx "$(is2xx)"
check "A posting result" posted "$(jq -r '.. | objects | select(has("status")) | .status' "$WORK/resp.json" | grep -m1 -E 'posted|existing')"
call "$PA" accounting_post_sale_invoice "$SALE"
check "A same call again is idempotent through the gateway" existing "$(jq -r '.. | objects | select(has("status")) | .status' "$WORK/resp.json" | grep -m1 -E 'posted|existing')"
call "$PA" accounting_post_sale_invoice '["INV-1","2025-06-01",[{"taxable":"1000.00","igst":"180.00"}],"Ravi Stores","C-1","sundry_debtors",0,1180,null,"rehearsal"]'
if [ "${HTTP:0:1}" != 2 ] && grep -q 'ACCOUNTING_SOURCE_CONFLICT' "$WORK/resp.json"; then pass "A same-total edit refused through the gateway ($HTTP)"; else fail "A same-total edit not refused: HTTP $HTTP $(cut -c1-300 "$WORK/resp.json")"; fi
call "$PA" accounting_post_journal '["J-BAD","2025-06-02",[{"account":"cash","debit":"10"},{"account":"capital","credit":"9"}],null,"rehearsal"]'
if [ "${HTTP:0:1}" != 2 ] && grep -q 'ACCOUNTING_UNBALANCED' "$WORK/resp.json"; then pass "A unbalanced journal refused through the gateway ($HTTP)"; else fail "A unbalanced journal not refused: HTTP $HTTP $(cut -c1-300 "$WORK/resp.json")"; fi
call "$PA" accounting_post_journal '["J-NOACTOR","2025-06-02",[{"account":"cash","debit":"10"},{"account":"capital","credit":"10"}]]'
if [ "${HTTP:0:1}" != 2 ] && grep -q 'created_by is required' "$WORK/resp.json"; then pass "A post without created_by refused through the gateway"; else fail "A post without created_by not refused: HTTP $HTTP $(cut -c1-300 "$WORK/resp.json")"; fi
call "$PA" accounting_post_receipt '["R-1","2025-06-05",1180,"bank","sundry_debtors","Ravi Stores","C-1",null,"rehearsal"]'
check "A /call accounting_post_receipt" 2xx "$(is2xx)"
call "$PA" accounting_trial_balance '["2025-04-01","2026-03-31"]'
check "A /call accounting_trial_balance" 2xx "$(is2xx)"
check "A trial balance sums to zero (SQL)" 0.00 "$(q "$DBA" "SELECT sum(closing_balance) FROM accounting_trial_balance('2025-04-01','2026-03-31')")"
check "A entries stored with lines (sale 4 lines + receipt 2)" "2|6" "$(q "$DBA" "SELECT (SELECT count(*) FROM accounting_journal_entries) || '|' || (SELECT count(*) FROM accounting_journal_lines)")"
call "$PA" accounting_add_asset '["LAP-1","Laptop","COMPUTER_END_USER","2025-10-01","2025-10-01",100000,null,null,null,null,null,null,null,"bank",0,null,"rehearsal"]'
check "A /call accounting_add_asset" 2xx "$(is2xx)"
call "$PA" accounting_run_depreciation '["2025-26","ca"]'
check "A /call accounting_run_depreciation" 2xx "$(is2xx)"
check "A depreciation through the gateway (182/365 days x 40%)" 19945.21 "$(q "$DBA" "SELECT total_depreciation FROM accounting_depreciation_runs WHERE fy_label='2025-26'")"
call "$PA" accounting_reverse_source '["sale_invoice","INV-1",null,"cancelled","rehearsal"]'
check "A /call accounting_reverse_source (cancel)" 2xx "$(is2xx)"
call "$PA" accounting_post_sale_invoice "$SALE"
check "A late retry after cancel returns cancelled through the gateway" cancelled "$(jq -r '.. | objects | select(has("status")) | .status' "$WORK/resp.json" | grep -m1 -E 'posted|existing|cancelled')"
migrate "$PA"; check "A migrate after data is still a clean pass" completed "$(jq -r .status "$WORK/resp.json")"
check "A data survives the redeploy (sale, receipt, asset, run, reversal)" 5 "$(q "$DBA" "SELECT count(*) FROM accounting_journal_entries")"
stage "$WORK/A" 1
check "A restaging the same version is a no-op" "0 created, 0 updated" \
    "$(php "$ROOT/bin/accounting-stage-tenant-schema" "$WORK/A/postgresql" | head -1 | sed 's/, [0-9]* unchanged//')"

# ---- B. database that predates the package -------------------------------------------------------------
PB="${RUN}b"
register "$PB"
stage "$WORK/B0" 0
upload "$PB" "$WORK/B0"; check "B0 upload app-only schema" 2xx "$(is2xx)"
api POST /admin/database/create "{\"platform\":\"$PB\",\"schema_name\":\"main\"}" "$TOKEN"; check "B0 create app database" 2xx "$(is2xx)"
DBB="${PB}_main"
q "$DBB" "INSERT INTO app_customers (name) VALUES ('keep me')" >/dev/null
stage "$WORK/B1" 1
upload "$PB" "$WORK/B1"; check "B1 upload app + accounting schema" 2xx "$(is2xx)"
for pass in 1 2; do
    migrate "$PB"; check "B migrate pass $pass" 200 "$HTTP"
    check "B migrate pass $pass status" completed "$(jq -r .status "$WORK/resp.json")"
done
check "B app data untouched" "keep me" "$(q "$DBB" "SELECT name FROM app_customers")"
call "$PB" accounting_post_expense '["E-1","2025-06-20",[{"taxable":"15000","account":"rent"}],"cash",null,null,0,null,null,"rehearsal"]'
check "B first accounting call on an existing tenant sets up and posts" 2xx "$(is2xx)"
check "B chart of accounts seeded lazily" 57 "$(q "$DBB" "SELECT count(*) FROM accounting_accounts")"

# ---- C. same shape --------------------------------------------------------------------------------------
check "C fresh and upgraded databases have the same accounting schema" "$(fullshape "$DBA")" "$(fullshape "$DBB")"

echo "== gateway rehearsal: $PASS passed, $FAIL failed"
if [ "$FAIL" -ne 0 ]; then
    echo "-- gateway log tail:"; tail -30 "$WORK/gateway.log"
    exit 1
fi
