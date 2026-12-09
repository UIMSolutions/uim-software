#!/usr/bin/env bash
# HTTP smoke test against a freshly started service with demo data (it creates fixed data: run once per start).
#   SIEM_ADMIN_PASSWORD=Admin12345x SIEM_DEMO_PASSWORD=Demo12345xy ./build/uim-siem-platform-service &
#   BASE=http://localhost:8175 ADMIN_PW=Admin12345x DEMO_PW=Demo12345xy tests/smoke.sh
set -euo pipefail
BASE=${BASE:-http://localhost:8175}
ADMIN_PW=${ADMIN_PW:?set ADMIN_PW}
DEMO_PW=${DEMO_PW:?set DEMO_PW}
API="$BASE/api/v1/siem"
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
check "orders need token" 401 "$(status "$API/purchase-orders")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/purchase-orders")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' --data '{"username":"admin","password":"nope"}')"

ADMIN=$(token admin "$ADMIN_PW")
CLERK=$(token clerk "$DEMO_PW")
BUYER=$(token buyer "$DEMO_PW")
MANAGER=$(token manager "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
JSON=(-H 'Content-Type: application/json')
auth() { echo "Authorization: Bearer $1"; }

# Session, profile, search, notifications
check "me" 200 "$(status -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/me")"
check "profile" buyer "$(curl -s -H "$(auth "$BUYER")" "$BASE/api/v1/auth/profile" | json 'd["username"]')"
check "profile language patch" de "$(curl -s -X PATCH -H "$(auth "$BUYER")" "${JSON[@]}" --data '{"language":"de"}' "$BASE/api/v1/auth/profile" | json 'd["language"]')"
check "profile keeps name" "Strategic Buyer" "$(curl -s -H "$(auth "$BUYER")" "$BASE/api/v1/auth/profile" | json 'd["displayName"]')"
check "profile invalid email" 400 "$(status -X PUT -H "$(auth "$BUYER")" "${JSON[@]}" --data '{"displayName":"B","email":"nope"}' "$BASE/api/v1/auth/profile")"
check "search" True "$(curl -s -H "$(auth "$VIEWER")" "$API/search?q=motor" | json 'd["total"] >= 2')"
check "search needs token" 401 "$(status "$API/search?q=motor")"
check "notifications" True "$(curl -s -H "$(auth "$VIEWER")" "$API/notifications" | json 'd["total"] > 0 and d["items"][0]["severity"] == "Error"')"
check "overview" True "$(curl -s -H "$(auth "$VIEWER")" "$API/overview" | json 'len(d["tiles"]) == 9 and "deliveries" in d and "reorder" in d')"

# Lists and master data
check "list orders" 200 "$(status -H "$(auth "$VIEWER")" "$API/purchase-orders?search=4500&orderby=deliveryDate%20desc&\$top=10")"
check "filter by status" 1 "$(curl -s -H "$(auth "$VIEWER")" "$API/vendors?status=blocked" | json 'd["total"]')"
check "filter by field" 2 "$(curl -s -H "$(auth "$VIEWER")" "$API/goods-receipts?purchaseOrderId=PO-4501" | json 'd["total"]')"
check "material stock" True "$(curl -s -H "$(auth "$VIEWER")" "$API/materials/MAT-MOTOR/stock" | json 'd["belowReorderPoint"] and d["openOrderQuantity"] == 6')"
check "viewer cannot create" 403 "$(status -X POST -H "$(auth "$VIEWER")" "${JSON[@]}" --data '{"plantCode":"9000","name":"X"}' "$API/plants")"
check "validation error" 400 "$(status -X POST -H "$(auth "$CLERK")" "${JSON[@]}" --data '{}' "$API/materials")"
MSG=$(curl -s -X POST -H "$(auth "$CLERK")" -H 'Accept-Language: de-DE' "${JSON[@]}" --data '{}' "$API/materials" | json 'd["error"]["details"][0]["message"]')
check "german message" "Geben Sie einen Wert ein." "$MSG"
check "bad json" 400 "$(status -X POST -H "$(auth "$CLERK")" "${JSON[@]}" --data '{bad' "$API/plants")"
check "create plant" 201 "$(status -X POST -H "$(auth "$CLERK")" "${JSON[@]}" --data '{"plantCode":"9000","name":"Smoke plant"}' "$API/plants")"
check "duplicate plant code" 409 "$(status -X POST -H "$(auth "$CLERK")" "${JSON[@]}" --data '{"plantCode":"9000","name":"Twin"}' "$API/plants")"
check "buyer cannot block vendor" 403 "$(put "$BUYER" vendors/VEN-COAT '{"status":"blocked"}')"

# Procurement: requisition → order → release → goods receipt → stock
check "buyer cannot release requisition" 403 "$(put "$BUYER" purchase-requisitions/PR-1002 '{"status":"released"}')"
check "convert open requisition" 409 "$(status -X POST -H "$(auth "$BUYER")" "${JSON[@]}" --data '{}' "$API/purchase-requisitions/PR-1002/convert")"
ORDER=$(curl -s -X POST -H "$(auth "$BUYER")" "${JSON[@]}" --data '{}' "$API/purchase-requisitions/PR-1001/convert")
PO=$(echo "$ORDER" | json 'd["id"]')
check "converted order value" 8950 "$(echo "$ORDER" | json 'int(d["netValue"])')"
check "requisition converted" converted "$(curl -s -H "$(auth "$VIEWER")" "$API/purchase-requisitions/PR-1001" | json 'd["status"]')"
check "receipt before release" 409 "$(status -X POST -H "$(auth "$CLERK")" "${JSON[@]}" --data "{\"purchaseOrderId\":\"$PO\",\"quantity\":10}" "$API/goods-receipts")"
check "buyer cannot release order" 403 "$(put "$BUYER" "purchase-orders/$PO" '{"status":"released"}')"
check "release order" 200 "$(put "$MANAGER" "purchase-orders/$PO" '{"status":"released"}')"
BEFORE=$(curl -s -H "$(auth "$VIEWER")" "$API/materials/MAT-STEEL/stock" | json 'int(d["unrestrictedQuantity"])')
check "over-delivery" 400 "$(status -X POST -H "$(auth "$CLERK")" "${JSON[@]}" --data "{\"purchaseOrderId\":\"$PO\",\"quantity\":6000}" "$API/goods-receipts")"
GR=$(curl -s -X POST -H "$(auth "$CLERK")" "${JSON[@]}" --data "{\"purchaseOrderId\":\"$PO\",\"quantity\":2000}" "$API/goods-receipts" | json 'd["id"]')
check "order partially received" partiallyReceived "$(curl -s -H "$(auth "$VIEWER")" "$API/purchase-orders/$PO" | json 'd["status"]')"
check "stock booked" $((BEFORE + 2000)) "$(curl -s -H "$(auth "$VIEWER")" "$API/materials/MAT-STEEL/stock" | json 'int(d["unrestrictedQuantity"])')"
check "receipt is immutable" 409 "$(put "$CLERK" "goods-receipts/$GR" '{"quantity":1}')"
check "clerk cannot reverse" 403 "$(put "$CLERK" "goods-receipts/$GR" '{"status":"reversed","reversalReason":"wrong"}')"
check "reversal needs reason" 400 "$(put "$MANAGER" "goods-receipts/$GR" '{"status":"reversed"}')"
check "reverse receipt" 200 "$(put "$MANAGER" "goods-receipts/$GR" '{"status":"reversed","reversalReason":"Wrong delivery"}')"
check "stock restored" "$BEFORE" "$(curl -s -H "$(auth "$VIEWER")" "$API/materials/MAT-STEEL/stock" | json 'int(d["unrestrictedQuantity"])')"
check "order released again" released "$(curl -s -H "$(auth "$VIEWER")" "$API/purchase-orders/$PO" | json 'd["status"]')"
check "not found" 404 "$(status -H "$(auth "$VIEWER")" "$API/plants/NOPE")"

# Administration and session
check "unknown api route" 404 "$(status "$BASE/api/v1/nothing")"
check "iam needs admin" 403 "$(status -H "$(auth "$CLERK")" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/users")"
check "iam roles" 5 "$(curl -s -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/roles" | json 'len(d["resources"])')"
check "iam audit" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/metrics")"
check "refresh" 200 "$(status -X POST -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/refresh")"
check "old token revoked after refresh" 401 "$(status -H "$(auth "$VIEWER")" "$API/purchase-orders")"
check "logout" 204 "$(status -X POST -H "$(auth "$CLERK")" "$BASE/api/v1/auth/logout")"
check "revoked token" 401 "$(status -H "$(auth "$CLERK")" "$API/purchase-orders")"

exit $fail
