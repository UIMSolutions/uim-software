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
check "warehouses need token" 401 "$(status "$API/warehouses")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/warehouses")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' --data '{"username":"admin","password":"nope"}')"

ADMIN=$(token admin "$ADMIN_PW")
CLERK=$(token clerk "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
SUPERVISOR=$(token supervisor "$DEMO_PW")

check "me" 200 "$(status -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/auth/me")"
check "list warehouses" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/warehouses?search=hamburg&orderby=name%20desc&\$top=10")"
check "filter by status" 1 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/storage-bins?status=blockedPutaway" | json 'd["total"]')"
check "filter by field" 1 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/stock-items?productId=PRD-1001&storageBinId=BIN-0101" | json 'd["total"]')"
check "overview" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/overview")"
check "summary alias" 200 "$(status -H "Authorization: Bearer $VIEWER" "$API/summary")"
check "readiness ok" True "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/outbound-deliveries/OBD-0001/readiness" | json 'd["ready"]')"
check "readiness blocked" False "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/outbound-deliveries/OBD-0002/readiness" | json 'd["ready"]')"
check "viewer cannot create" 403 "$(status -X POST -H "Authorization: Bearer $VIEWER" -H 'Content-Type: application/json' --data '{"warehouseNumber":"9999","name":"Y"}' "$API/warehouses")"
check "validation error" 400 "$(status -X POST -H "Authorization: Bearer $CLERK" -H 'Content-Type: application/json' --data '{}' "$API/warehouses")"
MSG=$(curl -s -X POST -H "Authorization: Bearer $CLERK" -H 'Accept-Language: de-DE' -H 'Content-Type: application/json' --data '{}' "$API/warehouses" | json 'd["error"]["details"][0]["message"]')
check "german message" "Geben Sie einen Wert ein." "$MSG"
check "bad json" 400 "$(status -X POST -H "Authorization: Bearer $CLERK" -H 'Content-Type: application/json' --data '{bad' "$API/warehouses")"
check "create warehouse" 201 "$(status -X POST -H "Authorization: Bearer $CLERK" -H 'Content-Type: application/json' --data '{"warehouseNumber":"SMK1","name":"Smoke"}' "$API/warehouses")"
check "duplicate warehouse number" 409 "$(status -X POST -H "Authorization: Bearer $CLERK" -H 'Content-Type: application/json' --data '{"warehouseNumber":"SMK1","name":"Twin"}' "$API/warehouses")"
check "inbound step skip" 409 "$(put "$CLERK" inbound-deliveries/IBD-0001 '{"status":"received"}')"
check "over-delivery" 400 "$(put "$CLERK" inbound-deliveries/IBD-0002 '{"status":"unloading"}' >/dev/null; put "$CLERK" inbound-deliveries/IBD-0002 '{"status":"received","receivedQuantity":700}')"
check "goods receipt" 200 "$(put "$CLERK" inbound-deliveries/IBD-0002 '{"status":"received","receivedQuantity":600}')"
PUTAWAY=$(curl -s -H "Authorization: Bearer $VIEWER" "$API/warehouse-tasks?inboundDeliveryId=IBD-0002" | json 'd["resources"][0]["id"]')
check "putaway task confirmed" 200 "$(put "$CLERK" "warehouse-tasks/$PUTAWAY" '{"status":"confirmed"}')"
check "putaway completed" putawayCompleted "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/inbound-deliveries/IBD-0002" | json 'd["status"]')"
check "insufficient stock" 409 "$(put "$CLERK" warehouse-tasks/WT-0001 '{"quantity":999}' >/dev/null; put "$CLERK" warehouse-tasks/WT-0001 '{"status":"confirmed"}')"
check "blocked bin" 409 "$(status -X POST -H "Authorization: Bearer $CLERK" -H 'Content-Type: application/json' --data '{"warehouseId":"WH-1710","processType":"putaway","productId":"PRD-1001","batch":"B2026-41","quantity":1,"destinationBinId":"BIN-0103"}' "$API/warehouse-tasks")"
check "clerk cannot post goods issue" 403 "$(put "$CLERK" outbound-deliveries/OBD-0001 '{"status":"loaded"}' >/dev/null; put "$CLERK" outbound-deliveries/OBD-0001 '{"status":"goodsIssued"}')"
put "$CLERK" outbound-deliveries/OBD-0002 '{"status":"picked"}' >/dev/null
put "$CLERK" outbound-deliveries/OBD-0002 '{"status":"loaded"}' >/dev/null
check "goods issue gate blocks" 409 "$(put "$SUPERVISOR" outbound-deliveries/OBD-0002 '{"status":"goodsIssued"}')"
GATE=$(curl -s -X PUT -H "Authorization: Bearer $SUPERVISOR" -H 'Content-Type: application/json' --data '{"status":"goodsIssued"}' "$API/outbound-deliveries/OBD-0002" | json 'len(d["error"]["details"])')
check "gate details" 3 "$GATE"
check "goods issue" 200 "$(put "$SUPERVISOR" outbound-deliveries/OBD-0001 '{"status":"goodsIssued"}')"
check "handling unit shipped" shipped "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/handling-units/HU-0001" | json 'd["status"]')"
check "clerk cannot post count" 403 "$(put "$CLERK" physical-inventories/PI-0001 '{"status":"posted","differenceReason":"damaged"}')"
check "count needs reason" 400 "$(put "$SUPERVISOR" physical-inventories/PI-0001 '{"status":"posted"}')"
check "count posted" 200 "$(put "$SUPERVISOR" physical-inventories/PI-0001 '{"status":"posted","differenceReason":"damaged packaging"}')"
check "stock adjusted" 176 "$(curl -s -H "Authorization: Bearer $VIEWER" "$API/stock-items/STK-0002" | json 'int(d["quantity"])')"
check "not found" 404 "$(status -H "Authorization: Bearer $VIEWER" "$API/warehouses/NOPE")"
check "unknown api route" 404 "$(status "$BASE/api/v1/nothing")"
check "iam needs admin" 403 "$(status -H "Authorization: Bearer $CLERK" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/users")"
check "iam roles" 4 "$(curl -s -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/roles" | json 'len(d["resources"])')"
check "iam audit" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/metrics")"
lang() { curl -s -H "Accept-Language: $1" "$API/warehouses" | json 'd["error"]["message"]'; }
check "japanese message" "サインインしてください。" "$(lang ja-JP)"
check "norwegian message (nb)" "Logg på." "$(lang nb-NO)"
check "turkish message (q-values)" "Lütfen oturum açın." "$(lang 'zh;q=1, tr;q=0.8, de;q=0.5')"
check "30 languages" 30 "$(curl -s "$BASE/api/v1/auth/config" | json 'len(d["languages"])')"
account() { # token method path body → status
  status -X "$2" -H "Authorization: Bearer $1" -H 'Content-Type: application/json' --data "$4" "$BASE/api/v1/$3"
}
check "own profile" 200 "$(account "$VIEWER" PUT auth/profile '{"displayName":"Smoke Viewer","language":"fi"}')"
check "unknown language" 400 "$(account "$VIEWER" PUT auth/profile '{"language":"xx"}')"
SMOKE_USER="smoke$$"
check "create user" 201 "$(account "$ADMIN" POST iam/users "{\"username\":\"$SMOKE_USER\",\"password\":\"Initial12345\",\"roles\":[\"Viewer\"],\"mustChangePassword\":true}")"
NEW=$(token "$SMOKE_USER" Initial12345)
check "initial password opens nothing" 403 "$(status -H "Authorization: Bearer $NEW" "$API/warehouses")"
CHANGED=$(curl -s -X POST -H "Authorization: Bearer $NEW" -H 'Content-Type: application/json' --data '{"currentPassword":"Initial12345","newPassword":"MyOwnSecret1"}' "$BASE/api/v1/auth/password" | json 'd["access_token"]')
check "new password opens the app" 200 "$(status -H "Authorization: Bearer $CHANGED" "$API/warehouses")"
check "old token ended by password change" 401 "$(status -H "Authorization: Bearer $NEW" "$API/warehouses")"
SMOKE_ID=$(curl -s -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/users" | json "[u['id'] for u in d['resources'] if u['username']=='$SMOKE_USER'][0]")
check "end sessions" 200 "$(account "$ADMIN" PUT "iam/users/$SMOKE_ID" '{"endSessions":true}')"
check "session ended" 401 "$(status -H "Authorization: Bearer $CHANGED" "$API/warehouses")"
check "delete user" 204 "$(status -X DELETE -H "Authorization: Bearer $ADMIN" "$BASE/api/v1/iam/users/$SMOKE_ID")"
HEADERS=$(curl -s -D - -o /dev/null "$BASE/index.html" | tr -d '\r')
check "csp without inline scripts" 0 "$(grep -i '^content-security-policy:' <<<"$HEADERS" | grep -o 'script-src[^;]*' | grep -c unsafe-inline || true)"
check "nosniff" 1 "$(grep -ic '^x-content-type-options: nosniff' <<<"$HEADERS")"
check "web sign-in page" 200 "$(status "$BASE/ui/login?lang=ja")"
check "refresh" 200 "$(status -X POST -H "Authorization: Bearer $VIEWER" "$BASE/api/v1/auth/refresh")"
check "old token revoked after refresh" 401 "$(status -H "Authorization: Bearer $VIEWER" "$API/warehouses")"
check "logout" 204 "$(status -X POST -H "Authorization: Bearer $CLERK" "$BASE/api/v1/auth/logout")"
check "revoked token" 401 "$(status -H "Authorization: Bearer $CLERK" "$API/warehouses")"

# Last, because it blocks further sign-ins from this address for a minute (default: 20 failures per minute).
for _ in $(seq 25); do
  LIMIT=$(status -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' --data '{"username":"nobody","password":"nope"}')
  [[ "$LIMIT" == 429 ]] && break
done
check "sign-in rate limit" 429 "$LIMIT"

exit $fail
