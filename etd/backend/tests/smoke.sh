#!/usr/bin/env bash
# HTTP smoke test against a running service with demo data.
#   ETD_ADMIN_PASSWORD=Admin12345x ETD_DEMO_PASSWORD=Demo12345xy ./build/uim-etd-platform-service &
#   BASE=http://localhost:8168 ADMIN_PW=Admin12345x DEMO_PW=Demo12345xy tests/smoke.sh
set -euo pipefail
BASE=${BASE:-http://localhost:8168}
ADMIN_PW=${ADMIN_PW:?set ADMIN_PW}
DEMO_PW=${DEMO_PW:?set DEMO_PW}
API="$BASE/api/v1/etd"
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
check "incidents need token" 401 "$(status "$API/incidents")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/incidents")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' --data '{"username":"admin","password":"nope"}')"

ADMIN=$(token admin "$ADMIN_PW")
ANALYST=$(token analyst "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
LEAD=$(token lead "$DEMO_PW")
post() { # token path body → status
  status -X POST -H "Authorization: Bearer $1" -H 'Content-Type: application/json' --data "$3" "$API/$2"
}

check "me" 200 "$(status -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/auth/me")"
check "list incidents" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/incidents?search=sap_all&orderby=title%20desc&\$top=10")"
check "filter by status" 1 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/log-sources?status=silent" | json 'd["total"]')"
check "overview" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/overview")"
check "summary alias" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/summary")"
check "assessment blocked" False "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/incidents/INC-0001/assessment" | json 'd["ready"]')"
check "assessment ok" True "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/incidents/INC-0002/assessment" | json 'd["ready"]')"
check "viewer cannot create" 403 "$(post "$VIEWER" log-sources '{"code":"X","name":"Y"}')"
check "validation error" 400 "$(post "$ANALYST" detection-rules '{}')"
MSG=$(curl -s -X POST -H "Authorization: Bearer $ANALYST" -H 'Accept-Language: de-DE' -H 'Content-Type: application/json' --data '{}' "$API/detection-rules" | json 'd["error"]["details"][0]["message"]')
check "german message" "Geben Sie einen Wert ein." "$MSG"
check "bad json" 400 "$(status -X POST -H "Authorization: Bearer $ANALYST" -H 'Content-Type: application/json' --data '{bad' "$API/incidents")"
check "invalid ip indicator" 400 "$(post "$ANALYST" threat-indicators '{"indicatorType":"ip","value":"999.1.1.1"}')"
check "analyst cannot activate rule" 403 "$(put "$ANALYST" detection-rules/RUL-0005 '{"status":"active"}')"
check "lead activates rule" 200 "$(put "$LEAD" detection-rules/RUL-0005 '{"status":"active"}')"
check "illegal phase jump" 409 "$(put "$ANALYST" incidents/INC-0003 '{"status":"closed"}')"
check "closure gate blocks" 409 "$(put "$LEAD" incidents/INC-0001 '{"status":"recovered"}' >/dev/null; put "$LEAD" incidents/INC-0001 '{"status":"closed"}')"
check "analyst cannot close critical" 403 "$(put "$ANALYST" incidents/INC-0001 '{"status":"closed"}')"
check "close high incident" 200 "$(put "$LEAD" incidents/INC-0002 '{"status":"closed"}')"
check "ingest event" 201 "$(post "$ANALYST" security-events '{"eventType":"rfc.logon","logSourceId":"SRC-0001","sourceIp":"10.10.9.9","actorUser":"RFC_X"}')"
check "event correlated" 1 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/alerts?ruleId=RUL-0005" | json 'd["total"]')"
ALERT=$(curl -s -H "Authorization: Bearer $VIEWER" "$API/alerts?ruleId=RUL-0005" | json 'd["resources"][0]["id"]')
check "escalate alert" 201 "$(post "$ANALYST" "alerts/$ALERT/escalate" '{"category":"insiderThreat"}')"
check "escalate twice" 409 "$(post "$ANALYST" "alerts/$ALERT/escalate" '{}')"
check "threat intel sync" 200 "$(post "$ANALYST" threat-indicators/IOC-0001/sync '{}')"
check "sync expired" 409 "$(post "$ANALYST" threat-indicators/IOC-0004/sync '{}')"
check "not found" 404 "$(status -H "Authorization: Bearer $VIEWER" "$API/incidents/NOPE")"
check "unknown api route" 404 "$(status "$BASE/api/v1/nothing")"
check "iam needs admin" 403 "$(status -H "Authorization: Bearer $ANALYST" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/users")"
check "iam roles" 4 "$(curl -s -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/roles" | json 'len(d["resources"])')"
check "iam audit" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/metrics")"
check "refresh" 200 "$(status -X POST -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/auth/refresh")"
check "old token revoked after refresh" 401 "$(status -H "Authorization: Bearer $VIEWER" "$API/incidents")"
check "logout" 204 "$(status -X POST -H "Authorization: Bearer $ANALYST" "$BASE/api/v1/auth/logout")"
check "revoked token" 401 "$(status -H "Authorization: Bearer $ANALYST" "$API/incidents")"

exit $fail
