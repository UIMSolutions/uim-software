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


# --- languages, user administration and session security ---------------------------------------------------------
JSON='Content-Type: application/json'
field() { python3 -c 'import sys,json; d=json.load(sys.stdin)
for k in sys.argv[1].split("."): d=d[k]
print(d)' "$1"; }
check "30 languages" 30 "$(curl -s "$BASE/api/v1/auth/config" | python3 -c 'import sys,json; print(len(json.load(sys.stdin)["languages"]))')"
check "japanese message" "サインインしてください。" "$(curl -s -H 'Accept-Language: zh, ja;q=0.8, en;q=0.5' "$BASE/api/v1/defense/missions" | field error.message)"
check "bad top parameter" 400 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/audit?\$top=abc")"

NEW="smoke$RANDOM"
ID=$(curl -s -X POST -H "Authorization: Bearer $ADMIN" -H "$JSON" --data "{\"username\":\"$NEW\",\"password\":\"Initial12345\",\"roles\":[\"Planner\"],\"language\":\"fr\"}" "$BASE/api/v1/iam/users" | field id)
FIRST=$(token "$NEW" Initial12345)
check "initial password blocks data" "error.passwordChangeRequired" "$(curl -s -H "Authorization: Bearer $FIRST" "$BASE/api/v1/defense/missions" | field error.messageKey)"
SECOND=$(curl -s -X POST -H "Authorization: Bearer $FIRST" -H "$JSON" --data '{"currentPassword":"Initial12345","newPassword":"Changed12345"}' "$BASE/api/v1/auth/password" | field access_token)
check "new token works" 200 "$(status -H "Authorization: Bearer $SECOND" "$BASE/api/v1/defense/missions")"
check "old token is dead" 401 "$(status -H "Authorization: Bearer $FIRST" "$BASE/api/v1/defense/missions")"
curl -s -o /dev/null -X PUT -H "Authorization: Bearer $ADMIN" -H "$JSON" --data '{"roles":["Viewer"]}' "$BASE/api/v1/iam/users/$ID"
check "role change is immediate" 403 "$(status -X POST -H "Authorization: Bearer $SECOND" -H "$JSON" --data '{"reference":"X","name":"Y"}' "$BASE/api/v1/defense/missions")"
curl -s -o /dev/null -X PUT -H "Authorization: Bearer $ADMIN" -H "$JSON" --data '{"endSessions":true}' "$BASE/api/v1/iam/users/$ID"
check "sessions ended" 401 "$(status -H "Authorization: Bearer $SECOND" "$BASE/api/v1/auth/me")"
check "delete user" 204 "$(status -X DELETE -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/users/$ID")"

# Keep last: uses up the sign-in budget of this address (DEFENSE_LOGIN_RATE_LIMIT, default 20 per minute).
LAST=0
for _ in $(seq 1 25); do LAST=$(status -X POST "$BASE/api/v1/auth/login" -H "$JSON" --data '{"username":"nobody","password":"x"}'); done
check "sign-in rate limit" 429 "$LAST"

exit $fail
