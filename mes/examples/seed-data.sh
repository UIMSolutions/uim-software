#!/usr/bin/env bash
# Run once against a service (ids are fixed). Creates a small production scenario through the REST API: work center, material, order, release,
# start of the default operation, confirmation and completion.
#   BASE_URL=http://localhost:8132 USER_NAME=supervisor PASSWORD=... examples/seed-data.sh
set -euo pipefail
BASE_URL="${BASE_URL:-http://localhost:8132}"
USER="${USER_NAME:-supervisor}"
PASSWORD="${PASSWORD:?set PASSWORD}"
API="$BASE_URL/api/v1/mes"

TOKEN=$(curl -sS -X POST "$BASE_URL/api/v1/auth/login" -H 'Content-Type: application/json' \
  --data "{\"username\":\"$USER\",\"password\":\"$PASSWORD\"}" | python3 -c 'import sys,json; print(json.load(sys.stdin)["access_token"])')
call() { # method path [body]
  curl -sS -X "$1" "$API/$2" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' ${3:+--data "$3"}
  echo
}
field() { python3 -c "import sys,json; print(json.load(sys.stdin)$1)"; }

echo "Seeding an example order to $BASE_URL as $USER"
call POST work-centers '{"id":"WC-EX1","workCenterCode":"EX-ASM","name":"Example assembly cell","plant":"1000","idealRatePerHour":20}'
call POST materials '{"id":"MAT-EX1","materialNumber":"EX-100","name":"Example valve","baseUnit":"EA","shelfLifeDays":365}'
call POST production-orders '{"id":"PO-EX1","orderNumber":"EX-1","materialId":"MAT-EX1","workCenterId":"WC-EX1","plannedQuantity":20,"plannedStart":"2026-12-03","plannedEnd":"2026-12-04"}'
call PUT production-orders/PO-EX1 '{"status":"released"}'

OP=$(curl -sS -H "Authorization: Bearer $TOKEN" "$API/operations?productionOrderId=PO-EX1" | field '["resources"][0]["id"]')
call PUT "operations/$OP" '{"status":"active"}'
call POST production-confirmations "{\"operationId\":\"$OP\",\"yieldQuantity\":20,\"finalConfirmation\":true}"
call PUT production-orders/PO-EX1 '{"status":"completed"}'
call GET production-orders/PO-EX1/readiness
