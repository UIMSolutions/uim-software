#!/usr/bin/env bash
# Walks through one warehouse flow over the REST API (JWT):
# warehouse + bins + product → inbound delivery → goods receipt → putaway task (putaway strategy) → confirm
# → outbound delivery → picking tasks (FIFO) → confirm → load → goods issue gate → goods issue.
#   BASE_URL=http://localhost:8132 EWM_USER=admin EWM_PASSWORD=... examples/seed-data.sh
# The user needs the Approve scope for the goods issue (ShiftSupervisor or Administrator).
set -euo pipefail

BASE_URL="${BASE_URL:-http://localhost:8132}"
EWM_USER="${EWM_USER:-admin}"
EWM_PASSWORD="${EWM_PASSWORD:?set EWM_PASSWORD}"
API="$BASE_URL/api/v1/ewm"
SUFFIX="${SUFFIX:-$(date +%H%M)}"   # 4 characters: also used as warehouse number

TOKEN=$(curl -sS -X POST "$BASE_URL/api/v1/auth/login" -H 'Content-Type: application/json' \
  --data "{\"username\":\"$EWM_USER\",\"password\":\"$EWM_PASSWORD\"}" \
  | python3 -c 'import sys,json; print(json.load(sys.stdin)["access_token"])')

call() { # method path [json] → body
  curl -sS -X "$1" "$API/$2" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' ${3:+--data "$3"}
}
id() { python3 -c 'import sys,json; d=json.load(sys.stdin); print(d["id"]) if "id" in d else sys.exit("error: " + json.dumps(d.get("error", d)))'; }
field() { python3 -c "import sys,json; print(json.load(sys.stdin)$1)"; }

WH=$(call POST warehouses "{\"warehouseNumber\":\"$SUFFIX\",\"name\":\"Demo Warehouse\",\"city\":\"Hamburg\",\"country\":\"DE\",\"status\":\"active\"}" | id)
DOOR=$(call POST storage-bins "{\"binCode\":\"GR-01\",\"warehouseId\":\"$WH\",\"category\":\"door\",\"storageType\":\"9010\"}" | id)
STAGE=$(call POST storage-bins "{\"binCode\":\"GI-01\",\"warehouseId\":\"$WH\",\"category\":\"staging\",\"storageType\":\"9020\"}" | id)
call POST storage-bins "{\"binCode\":\"0010-01-01\",\"warehouseId\":\"$WH\",\"storageType\":\"0010\",\"maxQuantity\":500}" >/dev/null
PRD=$(call POST products "{\"productNumber\":\"DEMO-$SUFFIX\",\"name\":\"Demo product\",\"baseUnit\":\"EA\",\"putawayStorageType\":\"0010\"}" | id)
echo "warehouse $WH, product $PRD"

IBD=$(call POST inbound-deliveries "{\"deliveryNumber\":\"ASN-$SUFFIX\",\"warehouseId\":\"$WH\",\"productId\":\"$PRD\",\"expectedQuantity\":100,\"doorBinId\":\"$DOOR\"}" | id)
for s in arrived unloading; do call PUT "inbound-deliveries/$IBD" "{\"status\":\"$s\"}" >/dev/null; done
call PUT "inbound-deliveries/$IBD" '{"status":"received","receivedQuantity":100}' >/dev/null
PUTAWAY=$(call GET "warehouse-tasks?inboundDeliveryId=$IBD" | field '["resources"][0]["id"]')
call PUT "warehouse-tasks/$PUTAWAY" '{"status":"confirmed"}' >/dev/null
echo "inbound $IBD: $(call GET "inbound-deliveries/$IBD" | field '["status"]') (putaway task $PUTAWAY)"

OBD=$(call POST outbound-deliveries "{\"deliveryNumber\":\"OBD-$SUFFIX\",\"warehouseId\":\"$WH\",\"customer\":\"Demo customer\",\"productId\":\"$PRD\",\"requestedQuantity\":60,\"stagingBinId\":\"$STAGE\"}" | id)
call PUT "outbound-deliveries/$OBD" '{"status":"picking"}' >/dev/null
for t in $(call GET "warehouse-tasks?outboundDeliveryId=$OBD" | python3 -c 'import sys,json; print(" ".join(r["id"] for r in json.load(sys.stdin)["resources"]))'); do
  call PUT "warehouse-tasks/$t" '{"status":"confirmed"}' >/dev/null
done
call PUT "outbound-deliveries/$OBD" '{"status":"loaded"}' >/dev/null
echo "Goods issue gate of $OBD:"
call GET "outbound-deliveries/$OBD/readiness"; echo
call PUT "outbound-deliveries/$OBD" '{"status":"goodsIssued"}' | field '["status"]'
