#!/usr/bin/env bash
# HTTP smoke test against a running service with demo data.
#   MES_ADMIN_PASSWORD=Admin12345x MES_DEMO_PASSWORD=Demo12345xy ./build/uim-mes-platform-service &
#   BASE=http://localhost:8132 ADMIN_PW=Admin12345x DEMO_PW=Demo12345xy tests/smoke.sh
set -euo pipefail
BASE=${BASE:-http://localhost:8132}
ADMIN_PW=${ADMIN_PW:?set ADMIN_PW}
DEMO_PW=${DEMO_PW:?set DEMO_PW}
API="$BASE/api/v1/mes"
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
check "web ui login page" 200 "$(status "$BASE/ui/login")"
check "orders need token" 401 "$(status "$API/production-orders")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/production-orders")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' --data '{"username":"admin","password":"nope"}')"

ADMIN=$(token admin "$ADMIN_PW")
OPERATOR=$(token operator "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
SUPERVISOR=$(token supervisor "$DEMO_PW")
JSON=(-H 'Content-Type: application/json')

check "me" 200 "$(status -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/auth/me")"
check "list orders" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/production-orders?search=pump&orderby=plannedEnd%20desc&\$top=10")"
check "filter by status" 1 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/work-centers?status=maintenance" | json 'd["total"]')"
check "filter by field" 3 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/operations?productionOrderId=PO-1002" | json 'd["total"]')"
check "overview" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/overview")"
check "summary alias" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/summary")"
check "performance (OEE)" 5 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/performance?day=2026-12-02" | json 'len(d["workCenters"])')"
check "readiness ok" True "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/production-orders/PO-1001/readiness" | json 'd["ready"]')"
check "readiness blocked" False "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/production-orders/PO-1002/readiness" | json 'd["ready"]')"
check "genealogy" BAT-CAST1 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/batches/BAT-H100/genealogy" | json 'd["whereFrom"][0]["batchId"]')"
check "viewer cannot create" 403 "$(status -X POST -H "Authorization: Bearer $VIEWER" "${JSON[@]}" --data '{"workCenterCode":"X","name":"Y"}' "$API/work-centers")"
check "validation error" 400 "$(status -X POST -H "Authorization: Bearer $OPERATOR" "${JSON[@]}" --data '{}' "$API/work-centers")"
MSG=$(curl -s -X POST -H "Authorization: Bearer $OPERATOR" -H 'Accept-Language: de-DE' "${JSON[@]}" --data '{}' "$API/work-centers" | json 'd["error"]["details"][0]["message"]')
check "german message" "Geben Sie einen Wert ein." "$MSG"
check "bad json" 400 "$(status -X POST -H "Authorization: Bearer $OPERATOR" "${JSON[@]}" --data '{bad' "$API/work-centers")"
check "create work center" 201 "$(status -X POST -H "Authorization: Bearer $OPERATOR" "${JSON[@]}" --data '{"workCenterCode":"SMK-1","name":"Smoke"}' "$API/work-centers")"
check "duplicate work center code" 409 "$(status -X POST -H "Authorization: Bearer $OPERATOR" "${JSON[@]}" --data '{"workCenterCode":"SMK-1","name":"Twin"}' "$API/work-centers")"
check "operator cannot release" 403 "$(put "$OPERATOR" production-orders/PO-1005 '{"status":"released"}')"
check "order step skip" 409 "$(put "$SUPERVISOR" production-orders/PO-1005 '{"status":"completed"}')"
check "release" 200 "$(put "$SUPERVISOR" production-orders/PO-1005 '{"status":"released"}')"
OP=$(curl -s -H "Authorization: Bearer $VIEWER" "$API/operations?productionOrderId=PO-1005" | json 'd["resources"][0]["id"]')
check "default operation" 0010 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/operations/$OP" | json 'd["operationNumber"]')"
check "confirm before start" 409 "$(status -X POST -H "Authorization: Bearer $OPERATOR" "${JSON[@]}" --data "{\"operationId\":\"$OP\",\"yieldQuantity\":5}" "$API/production-confirmations")"
check "start operation" 200 "$(put "$OPERATOR" "operations/$OP" '{"status":"active"}')"
check "order in process" inProcess "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/production-orders/PO-1005" | json 'd["status"]')"
check "over-confirmation" 400 "$(status -X POST -H "Authorization: Bearer $OPERATOR" "${JSON[@]}" --data "{\"operationId\":\"$OP\",\"yieldQuantity\":45}" "$API/production-confirmations")"
check "confirmation" 201 "$(status -X POST -H "Authorization: Bearer $OPERATOR" "${JSON[@]}" --data "{\"operationId\":\"$OP\",\"yieldQuantity\":40,\"finalConfirmation\":true}" "$API/production-confirmations")"
check "operation completed" completed "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/operations/$OP" | json 'd["status"]')"
check "order yield rolled up" 40 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/production-orders/PO-1005" | json 'int(d["confirmedQuantity"])')"
check "batch on hold not consumable" 409 "$(status -X POST -H "Authorization: Bearer $OPERATOR" "${JSON[@]}" --data '{"productionOrderId":"PO-1005","batchId":"BAT-M02","quantity":1}' "$API/material-consumptions")"
check "consumption" 201 "$(status -X POST -H "Authorization: Bearer $OPERATOR" "${JSON[@]}" --data '{"productionOrderId":"PO-1005","batchId":"BAT-M01","quantity":40}' "$API/material-consumptions")"
check "batch reduced" 50 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/batches/BAT-M01" | json 'int(d["quantity"])')"
check "complete order" 200 "$(put "$OPERATOR" production-orders/PO-1005 '{"status":"completed"}')"
check "output batch" qualityHold "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/batches/$(curl -s -H "Authorization: Bearer $VIEWER" "$API/production-orders/PO-1005" | json 'd["outputBatchId"]')" | json 'd["status"]')"
check "completion gate blocks" 409 "$(put "$OPERATOR" production-orders/PO-1002 '{"status":"completed"}')"
GATE=$(curl -s -X PUT -H "Authorization: Bearer $OPERATOR" "${JSON[@]}" --data '{"status":"completed"}' "$API/production-orders/PO-1002" | json 'len(d["error"]["details"])')
check "gate details" 3 "$GATE"
check "operator cannot decide" 403 "$(put "$OPERATOR" quality-inspections/QI-0002 '{"status":"accepted"}')"
check "usage decision" 200 "$(put "$SUPERVISOR" quality-inspections/QI-0002 '{"status":"rejected"}')"
check "nonconformance opened" 1 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/nonconformances?inspectionId=QI-0002" | json 'd["total"]')"
check "work center in maintenance" 409 "$(put "$OPERATOR" operations/OP-1004-20 '{"status":"active"}')"
check "downtime closed" 30 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/downtime-events/DT-0001" | json 'int(d["durationMinutes"])')"
check "not found" 404 "$(status -H "Authorization: Bearer $VIEWER" "$API/work-centers/NOPE")"
check "unknown api route" 404 "$(status "$BASE/api/v1/nothing")"
check "iam needs admin" 403 "$(status -H "Authorization: Bearer $OPERATOR" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/users")"
check "iam roles" 4 "$(curl -s -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/roles" | json 'len(d["resources"])')"
check "iam audit" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/metrics")"
check "refresh" 200 "$(status -X POST -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/auth/refresh")"
check "old token revoked after refresh" 401 "$(status -H "Authorization: Bearer $VIEWER" "$API/production-orders")"
check "logout" 204 "$(status -X POST -H "Authorization: Bearer $OPERATOR" "$BASE/api/v1/auth/logout")"
check "revoked token" 401 "$(status -H "Authorization: Bearer $OPERATOR" "$API/production-orders")"

exit $fail
