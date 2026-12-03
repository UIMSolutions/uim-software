#!/usr/bin/env bash
# HTTP smoke test against a running service with demo data.
#   ALM_ADMIN_PASSWORD=Admin12345x ALM_DEMO_PASSWORD=Demo12345xy ./build/uim-alm-platform-service &
#   BASE=http://localhost:8160 ADMIN_PW=Admin12345x DEMO_PW=Demo12345xy tests/smoke.sh
set -euo pipefail
BASE=${BASE:-http://localhost:8160}
ADMIN_PW=${ADMIN_PW:?set ADMIN_PW}
DEMO_PW=${DEMO_PW:?set DEMO_PW}
API="$BASE/api/v1/alm"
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
check "solutions need token" 401 "$(status "$API/solutions")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/solutions")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' --data '{"username":"admin","password":"nope"}')"

ADMIN=$(token admin "$ADMIN_PW")
CONTRIB=$(token contributor "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
RM=$(token releasemanager "$DEMO_PW")

check "me" 200 "$(status -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/auth/me")"
check "list solutions" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/solutions?search=finance&orderby=name%20desc&\$top=10")"
check "filter by field" 1 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/tasks?status=blocked" | json 'd["total"]')"
check "overview" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/overview")"
check "summary alias" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/summary")"
check "readiness blocked" False "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/releases/REL-0001/readiness" | json 'd["ready"]')"
check "readiness ok" True "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/releases/REL-0004/readiness" | json 'd["ready"]')"
check "viewer cannot create" 403 "$(status -X POST -H "Authorization: Bearer $VIEWER" -H 'Content-Type: application/json' --data '{"code":"X","name":"Y"}' "$API/solutions")"
check "validation error" 400 "$(status -X POST -H "Authorization: Bearer $CONTRIB" -H 'Content-Type: application/json' --data '{}' "$API/solutions")"
MSG=$(curl -s -X POST -H "Authorization: Bearer $CONTRIB" -H 'Accept-Language: de-DE' -H 'Content-Type: application/json' --data '{}' "$API/solutions" | json 'd["error"]["details"][0]["message"]')
check "german message" "Geben Sie einen Wert ein." "$MSG"
check "bad json" 400 "$(status -X POST -H "Authorization: Bearer $CONTRIB" -H 'Content-Type: application/json' --data '{bad' "$API/solutions")"
check "create solution" 201 "$(status -X POST -H "Authorization: Bearer $CONTRIB" -H 'Content-Type: application/json' --data '{"code":"SMOKE","name":"Smoke"}' "$API/solutions")"
check "illegal stage jump" 409 "$(put "$CONTRIB" solutions/SOL-0004 '{"status":"run"}')"
check "contributor cannot approve" 403 "$(put "$CONTRIB" releases/REL-0001 '{"status":"approved"}')"
check "quality gate blocks" 409 "$(put "$RM" releases/REL-0001 '{"status":"approved"}')"
GATE=$(curl -s -X PUT -H "Authorization: Bearer $RM" -H 'Content-Type: application/json' --data '{"status":"approved"}' "$API/releases/REL-0001" | json 'len(d["error"]["details"])')
check "gate details" 3 "$GATE"
check "prod needs approval" 409 "$(put "$CONTRIB" deployments/DEP-0004 '{"status":"scheduled"}' >/dev/null; status -X POST -H "Authorization: Bearer $CONTRIB" -H 'Content-Type: application/json' --data '{"releaseId":"REL-0001","environmentId":"ENV-0003","status":"running"}' "$API/deployments")"
check "start approved rollout" 200 "$(put "$CONTRIB" deployments/DEP-0003 '{"status":"running"}')"
check "not found" 404 "$(status -H "Authorization: Bearer $VIEWER" "$API/solutions/NOPE")"
check "unknown api route" 404 "$(status "$BASE/api/v1/nothing")"
check "iam needs admin" 403 "$(status -H "Authorization: Bearer $CONTRIB" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/users")"
check "iam roles" 4 "$(curl -s -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/roles" | json 'len(d["resources"])')"
check "iam audit" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/metrics")"
check "refresh" 200 "$(status -X POST -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/auth/refresh")"
check "old token revoked after refresh" 401 "$(status -H "Authorization: Bearer $VIEWER" "$API/solutions")"
check "logout" 204 "$(status -X POST -H "Authorization: Bearer $CONTRIB" "$BASE/api/v1/auth/logout")"
check "revoked token" 401 "$(status -H "Authorization: Bearer $CONTRIB" "$API/solutions")"

exit $fail
