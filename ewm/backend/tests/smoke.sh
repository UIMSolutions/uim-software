#!/usr/bin/env bash
# HTTP smoke test against a running service with demo data.
#   EWM_ADMIN_PASSWORD=Admin12345x EWM_DEMO_PASSWORD=Demo12345xy ./build/uim-ewm-platform-service &
#   BASE=http://localhost:8132 ADMIN_PW=Admin12345x DEMO_PW=Demo12345xy tests/smoke.sh
set -euo pipefail
BASE=${BASE:-http://localhost:8132}
ADMIN_PW=${ADMIN_PW:?set ADMIN_PW}
DEMO_PW=${DEMO_PW:?set DEMO_PW}
API="$BASE/api/v1/ewm"
fail=0

check() { # name expected actual
  if [[ "$2" == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1 (expected $2, got $3)"; fail=1; fi
}
status() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
json() { python3 -c "import sys,json; d=json.load(sys.stdin); print(eval(sys.argv[1]))" "$1"; }
token() {
  curl -s -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' \
    --data "{\"username\":\"$1\",\"password\":\"$2\"}" | json 'd["access_token"]'
}
put() { # token path body → status
  status -X PUT -H "Authorization: Bearer $1" -H 'Content-Type: application/json' --data "$3" "$API/$2"
}

check "health" 200 "$(status "$BASE/api/v1/health")"
check "metadata public" 200 "$(status "$API/\$metadata")"
check "openapi public" 200 "$(status "$BASE/api/v1/openapi.json")"
check "frontend served" 200 "$(status "$BASE/index.html")"
check "areas need token" 401 "$(status "$API/planning-areas")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/planning-areas")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' --data '{"username":"admin","password":"nope"}')"

ADMIN=$(token admin "$ADMIN_PW")
PLANNER=$(token planner "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
MANAGER=$(token manager "$DEMO_PW")

check "me" 200 "$(status -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/auth/me")"
check "list areas" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/planning-areas?search=europe&orderby=name%20desc&\$top=10")"
check "filter by status" 1 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/demand-plans?status=inReview" | json 'd["total"]')"
check "filter by field" 3 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/demand-plans?planningAreaId=PA-0001" | json 'd["total"]')"
check "overview" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/overview")"
check "summary alias" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/summary")"
check "readiness blocked" False "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/sop-cycles/SOP-0001/readiness" | json 'd["ready"]')"
check "readiness ok" True "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/sop-cycles/SOP-0004/readiness" | json 'd["ready"]')"
check "viewer cannot create" 403 "$(status -X POST -H "Authorization: Bearer $VIEWER" -H 'Content-Type: application/json' --data '{"code":"X","name":"Y"}' "$API/planning-areas")"
check "validation error" 400 "$(status -X POST -H "Authorization: Bearer $PLANNER" -H 'Content-Type: application/json' --data '{}' "$API/planning-areas")"
MSG=$(curl -s -X POST -H "Authorization: Bearer $PLANNER" -H 'Accept-Language: de-DE' -H 'Content-Type: application/json' --data '{}' "$API/planning-areas" | json 'd["error"]["details"][0]["message"]')
check "german message" "Geben Sie einen Wert ein." "$MSG"
check "bad json" 400 "$(status -X POST -H "Authorization: Bearer $PLANNER" -H 'Content-Type: application/json' --data '{bad' "$API/planning-areas")"
check "create area" 201 "$(status -X POST -H "Authorization: Bearer $PLANNER" -H 'Content-Type: application/json' --data '{"code":"SMOKE","name":"Smoke"}' "$API/planning-areas")"
check "S&OP step skip" 409 "$(put "$PLANNER" sop-cycles/SOP-0002 '{"status":"reconciliation"}')"
check "planner cannot approve" 403 "$(put "$PLANNER" demand-plans/DMP-0002 '{"status":"approved"}')"
check "planner cannot sign off" 403 "$(put "$PLANNER" sop-cycles/SOP-0001 '{"status":"closed"}')"
check "consensus gate blocks" 409 "$(put "$MANAGER" sop-cycles/SOP-0001 '{"status":"closed"}')"
GATE=$(curl -s -X PUT -H "Authorization: Bearer $MANAGER" -H 'Content-Type: application/json' --data '{"status":"closed"}' "$API/sop-cycles/SOP-0001" | json 'len(d["error"]["details"])')
check "gate details" 3 "$GATE"
check "supply gate" 409 "$(put "$PLANNER" supply-plans/SUP-0002 '{"status":"inReview"}' >/dev/null; put "$MANAGER" supply-plans/SUP-0002 '{"status":"approved"}')"
check "over-confirmation" 400 "$(put "$PLANNER" response-plans/RSP-0003 '{"confirmedQuantity":5000}')"
check "sign-off" 200 "$(put "$MANAGER" sop-cycles/SOP-0004 '{"status":"executiveReview"}' >/dev/null; put "$MANAGER" sop-cycles/SOP-0004 '{"status":"closed"}')"
check "plan released by sign-off" released "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/demand-plans/DMP-0005" | json 'd["status"]')"
check "not found" 404 "$(status -H "Authorization: Bearer $VIEWER" "$API/planning-areas/NOPE")"
check "unknown api route" 404 "$(status "$BASE/api/v1/nothing")"
check "iam needs admin" 403 "$(status -H "Authorization: Bearer $PLANNER" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/users")"
check "iam roles" 4 "$(curl -s -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/roles" | json 'len(d["resources"])')"
check "iam audit" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/metrics")"
check "refresh" 200 "$(status -X POST -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/auth/refresh")"
check "old token revoked after refresh" 401 "$(status -H "Authorization: Bearer $VIEWER" "$API/planning-areas")"
check "logout" 204 "$(status -X POST -H "Authorization: Bearer $PLANNER" "$BASE/api/v1/auth/logout")"
check "revoked token" 401 "$(status -H "Authorization: Bearer $PLANNER" "$API/planning-areas")"

exit $fail
