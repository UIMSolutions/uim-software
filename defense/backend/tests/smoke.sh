#!/usr/bin/env bash
# HTTP smoke test against a running service.
#   DEFENSE_ADMIN_PASSWORD=Admin12345x DEFENSE_DEMO_PASSWORD=Demo12345xy ./build/uim-defense-platform-service &
#   BASE=http://localhost:8130 ADMIN_PW=Admin12345x DEMO_PW=Demo12345xy tests/smoke.sh
set -euo pipefail
BASE=${BASE:-http://localhost:8130}
ADMIN_PW=${ADMIN_PW:?set ADMIN_PW}
DEMO_PW=${DEMO_PW:?set DEMO_PW}
fail=0

check() { # name expected actual
  if [[ "$2" == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1 (expected $2, got $3)"; fail=1; fi
}
status() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
token() {
  curl -s -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' \
    --data "{\"username\":\"$1\",\"password\":\"$2\"}" | python3 -c 'import sys,json; print(json.load(sys.stdin)["access_token"])'
}

check "health" 200 "$(status "$BASE/api/v1/health")"
check "metadata public" 200 "$(status "$BASE/api/v1/defense/\$metadata")"
check "openapi public" 200 "$(status "$BASE/api/v1/openapi.json")"
check "missions need token" 401 "$(status "$BASE/api/v1/defense/missions")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$BASE/api/v1/defense/missions")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' --data '{"username":"admin","password":"nope"}')"

ADMIN=$(token admin "$ADMIN_PW")
PLANNER=$(token planner "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
APPROVER=$(token approver "$DEMO_PW")

check "me" 200 "$(status -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/auth/me")"
check "list missions" 200 "$(status -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/defense/missions?search=north&orderby=name%20desc&\$top=10")"
check "overview" 200 "$(status -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/defense/overview")"
check "viewer cannot create" 403 "$(status -X POST -H "Authorization: Bearer $VIEWER" -H 'Content-Type: application/json' --data '{"reference":"X","name":"Y"}' "$BASE/api/v1/defense/missions")"
check "validation error" 400 "$(status -X POST -H "Authorization: Bearer $PLANNER" -H 'Content-Type: application/json' --data '{}' "$BASE/api/v1/defense/missions")"
MSG=$(curl -s -X POST -H "Authorization: Bearer $PLANNER" -H 'Accept-Language: de-DE' -H 'Content-Type: application/json' --data '{}' "$BASE/api/v1/defense/missions" | python3 -c 'import sys,json; print(json.load(sys.stdin)["error"]["details"][0]["message"])')
check "german message" "Geben Sie einen Wert ein." "$MSG"
check "bad json" 400 "$(status -X POST -H "Authorization: Bearer $PLANNER" -H 'Content-Type: application/json' --data '{bad' "$BASE/api/v1/defense/missions")"
check "create mission" 201 "$(status -X POST -H "Authorization: Bearer $PLANNER" -H 'Content-Type: application/json' --data '{"reference":"OP-SMOKE","name":"Smoke"}' "$BASE/api/v1/defense/missions")"
check "illegal transition" 409 "$(status -X PUT -H "Authorization: Bearer $PLANNER" -H 'Content-Type: application/json' --data '{"status":"planned"}' "$BASE/api/v1/defense/missions/MIS-0003")"
check "planner cannot approve" 403 "$(status -X PUT -H "Authorization: Bearer $PLANNER" -H 'Content-Type: application/json' --data '{"status":"approved"}' "$BASE/api/v1/defense/redeployment-orders/RDO-0001")"
check "approver approves" 200 "$(status -X PUT -H "Authorization: Bearer $APPROVER" -H 'Content-Type: application/json' --data '{"status":"approved"}' "$BASE/api/v1/defense/redeployment-orders/RDO-0001")"
check "not found" 404 "$(status -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/defense/missions/NOPE")"
check "unknown api route" 404 "$(status "$BASE/api/v1/nothing")"
check "iam needs admin" 403 "$(status -H "Authorization: Bearer $PLANNER" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/users")"
check "iam audit" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/metrics")"
check "logout" 204 "$(status -X POST -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/auth/logout")"
check "revoked token" 401 "$(status -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/defense/missions")"

exit $fail
