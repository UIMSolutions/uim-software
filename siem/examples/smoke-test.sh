#!/usr/bin/env bash
# Quick end-to-end check of a running service. For the full suite see backend/tests/smoke.sh.
#   BASE_URL=http://localhost:8175 PASSWORD=... examples/smoke-test.sh
set -euo pipefail
BASE_URL="${BASE_URL:-http://localhost:8175}"
fail() { echo "SMOKE TEST FAILED: $1" >&2; exit 1; }

code=$(curl -sS -o /dev/null -w "%{http_code}" "$BASE_URL/api/v1/health") || fail "health endpoint unreachable"
[[ "$code" == 200 ]] || fail "health endpoint returned HTTP $code"
code=$(curl -sS -o /dev/null -w "%{http_code}" "$BASE_URL/api/v1/siem/alerts")
[[ "$code" == 401 ]] || fail "API must require a token (got HTTP $code)"

out=$(bash "$(dirname "$0")/seed-data.sh")
[[ "$out" == *'"accepted":5'* ]] || fail "events were not ingested"
[[ "$out" == *'"incidentNumber"'* ]] || fail "alert was not escalated to an incident"
[[ "$out" == *'"riskScore"'* ]] || fail "asset risk not available"
echo "SMOKE TEST PASSED"
