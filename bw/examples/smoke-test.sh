#!/usr/bin/env bash
# Quick end-to-end check of a running service with demo users. For the full suite see backend/tests/smoke.sh.
#   BASE_URL=http://localhost:8290 PASSWORD=<demo password> examples/smoke-test.sh
set -euo pipefail
BASE_URL="${BASE_URL:-http://localhost:8290}"
fail() { echo "SMOKE TEST FAILED: $1" >&2; exit 1; }

code=$(curl -sS -o /dev/null -w "%{http_code}" "$BASE_URL/api/v1/health") || fail "health endpoint unreachable"
[[ "$code" == 200 ]] || fail "health endpoint returned HTTP $code"
code=$(curl -sS -o /dev/null -w "%{http_code}" "$BASE_URL/api/v1/bw/info-objects")
[[ "$code" == 401 ]] || fail "API must require a token (got HTTP $code)"

out=$(bash "$(dirname "$0")/seed-data.sh")
[[ "$out" == *'queries/Q-EX active'* ]] || fail "objects were not activated"
[[ "$out" == *'"status":"succeeded"'* ]] || fail "process chain did not succeed"
[[ "$out" == *'"rows":['* ]] || fail "query was not executed"
[[ "$out" == *'"nodes":['* ]] || fail "lineage not available"
echo "SMOKE TEST PASSED"
