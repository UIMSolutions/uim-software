#!/usr/bin/env bash
# Run once against a service (ids are fixed). Creates a small maintenance scenario through the REST API:
# location, work center, equipment with a spare part, a breakdown notification, the order created from it,
# release, execution and technical completion; then a preventive maintenance plan and its scheduling.
#   BASE_URL=http://localhost:8120 USER_NAME=supervisor PASSWORD=... examples/seed-data.sh
set -euo pipefail
BASE_URL="${BASE_URL:-http://localhost:8120}"
USER="${USER_NAME:-supervisor}"
PASSWORD="${PASSWORD:?set PASSWORD}"
TENANT="${TENANT:-}"
API="$BASE_URL/api/v1/eam"

TOKEN=$(curl -sS -X POST "$BASE_URL/api/v1/auth/login" -H 'Content-Type: application/json' \
  --data "{\"username\":\"$USER\",\"password\":\"$PASSWORD\",\"tenant\":\"$TENANT\"}" \
  | python3 -c 'import sys,json; print(json.load(sys.stdin)["access_token"])')
call() { # method path [body]
  curl -sS -X "$1" "$API/$2" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' ${3:+--data "$3"}
  echo
}
field() { python3 -c "import sys,json; print(json.load(sys.stdin)$1)"; }

echo "Seeding an example maintenance scenario to $BASE_URL as $USER"
call POST functional-locations '{"id":"FL-EX1","locationLabel":"EX-01","name":"Example line","locationType":"line"}'
call POST work-centers '{"id":"WC-EX1","workCenterCode":"EX-MECH","name":"Example workshop","hourlyRate":75,"currency":"EUR"}'
call POST equipment '{"id":"EQ-EX1","equipmentNumber":"EX-100","name":"Example pump","functionalLocationId":"FL-EX1","workCenterId":"WC-EX1","criticality":"high"}'
call POST material-boms '{"id":"BOM-EX1","equipmentId":"EQ-EX1","materialNumber":"EX-SEAL","name":"Seal kit","critical":true}'
call POST maintenance-notifications '{"id":"MN-EX1","name":"Example pump stopped","notificationType":"breakdown","priority":"veryHigh","equipmentId":"EQ-EX1"}'
MO=$(call POST maintenance-notifications/MN-EX1/order '{"plannedHours":4}' | field '["id"]')
call PUT "maintenance-orders/$MO" '{"status":"released"}'
call PUT "maintenance-orders/$MO" '{"status":"inProgress"}'
call PUT "maintenance-orders/$MO" '{"status":"completed","actualHours":3,"notes":"Seal replaced"}'
call GET "maintenance-orders/$MO"
call GET maintenance-notifications/MN-EX1
call POST maintenance-plans '{"id":"MP-EX1","name":"Example monthly check","cycleLength":1,"cycleUnit":"months"}'
call POST maintenance-items '{"id":"MI-EX1","name":"Example pump","maintenancePlanId":"MP-EX1","equipmentId":"EQ-EX1","orderType":"inspection","plannedHours":1}'
call POST maintenance-plans/MP-EX1/schedule '{}'
call GET equipment/EQ-EX1/history
