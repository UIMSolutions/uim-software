#!/usr/bin/env bash
# Run once against a service (ids are fixed). Creates a small procurement scenario through the REST API:
# material, vendor, info record, requisition, release, conversion into a purchase order, release and goods receipt.
#   BASE_URL=http://localhost:8150 USER_NAME=manager PASSWORD=... examples/seed-data.sh
set -euo pipefail
BASE_URL="${BASE_URL:-http://localhost:8150}"
USER="${USER_NAME:-manager}"
PASSWORD="${PASSWORD:?set PASSWORD}"
API="$BASE_URL/api/v1/siem"

TOKEN=$(curl -sS -X POST "$BASE_URL/api/v1/auth/login" -H 'Content-Type: application/json' \
  --data "{\"username\":\"$USER\",\"password\":\"$PASSWORD\"}" | python3 -c 'import sys,json; print(json.load(sys.stdin)["access_token"])')
call() { # method path [body]
  curl -sS -X "$1" "$API/$2" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' ${3:+--data "$3"}
  echo
}
field() { python3 -c "import sys,json; print(json.load(sys.stdin)$1)"; }

echo "Seeding an example procurement to $BASE_URL as $USER"
call POST plants '{"id":"PL-EX1","plantCode":"EX01","name":"Example plant","currency":"EUR"}'
call POST storage-locations '{"id":"SL-EX1","storageLocationCode":"0001","name":"Example store","plantId":"PL-EX1"}'
call POST materials '{"id":"MAT-EX1","materialNumber":"EX-1000","name":"Example bearing","materialType":"rawMaterial","baseUnit":"PC","standardPrice":2.5,"currency":"EUR","reorderPoint":100,"safetyStock":20}'
call POST vendors '{"id":"VEN-EX1","vendorNumber":"EX-100","name":"Example Supplies Ltd.","currency":"EUR"}'
call POST purchasing-info-records '{"id":"PIR-EX1","materialId":"MAT-EX1","vendorId":"VEN-EX1","netPrice":2.2,"currency":"EUR","orderUnit":"PC","leadTimeDays":5}'
call POST purchase-requisitions '{"id":"PR-EX1","materialId":"MAT-EX1","plantId":"PL-EX1","storageLocationId":"SL-EX1","quantity":200,"unit":"PC","requiredDate":"2027-01-15"}'
call PUT purchase-requisitions/PR-EX1 '{"status":"released"}'
PO=$(call POST purchase-requisitions/PR-EX1/convert '{}' | field '["id"]')
call PUT "purchase-orders/$PO" '{"status":"released"}'
call POST goods-receipts "{\"id\":\"GR-EX1\",\"purchaseOrderId\":\"$PO\",\"quantity\":200}"
call GET "purchase-orders/$PO"
call GET materials/MAT-EX1/stock
