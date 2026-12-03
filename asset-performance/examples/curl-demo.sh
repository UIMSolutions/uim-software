#!/usr/bin/env bash
# End-to-end walk through the REST API: logon (JWT), demo data, CRUD, IAM.
set -euo pipefail

BASE_URL="${BASE_URL:-http://localhost:8105}"
APM_USER="${APM_USER:-admin}"
APM_PASSWORD="${APM_PASSWORD:?set APM_PASSWORD to the administrator password}"
API="${BASE_URL}/api/v1/asset-performance"
json=(-H "Content-Type: application/json")

echo "== Log on =="
TOKEN=$(curl -sS -X POST "${BASE_URL}/api/v1/auth/login" "${json[@]}" \
  -d "{\"username\":\"${APM_USER}\",\"password\":\"${APM_PASSWORD}\"}" | jq -r .token)
auth=(-H "Authorization: Bearer ${TOKEN}")
curl -sS "${BASE_URL}/api/v1/auth/me" "${auth[@]}" | jq .

echo "== Demo data (APM.Admin) =="
curl -sS -X POST "${API}/demo/seed" "${auth[@]}" | jq .

echo "== Overview =="
curl -sS "${API}/overview" "${auth[@]}" | jq '{counts, overdueCount, criticalIndicators: [.criticalIndicators[].name]}'

echo "== Equipment: list, search, filter, create, patch, delete =="
curl -sS "${API}/equipment?\$orderby=name&\$top=10" "${auth[@]}" | jq '.count, [.resources[].name]'
curl -sS "${API}/equipment?\$search=pump&criticality=high" "${auth[@]}" | jq '[.resources[].id]'
curl -sS -X POST "${API}/equipment" "${auth[@]}" "${json[@]}" \
  -d '{"id":"eq-pump-2001","modelId":"mdl-pump-001","locationId":"loc-plant-a-unit-1","serialNumber":"SN-CP-2001","name":"Feed Pump P-2001","criticality":"medium","maintenanceStrategy":"Condition-based"}' | jq .
curl -sS -X PATCH "${API}/equipment/eq-pump-2001" "${auth[@]}" "${json[@]}" -d '{"firmwareVersion":"3.3.0","status":"inMaintenance"}' | jq '{id, status, firmwareVersion, modifiedBy}'
curl -sS -o /dev/null -w "delete -> %{http_code}\n" -X DELETE "${API}/equipment/eq-pump-2001" "${auth[@]}"

echo "== Failure mode: RPN is derived (8 x 4 x 7 = 224) =="
curl -sS -X POST "${API}/failure-modes" "${auth[@]}" "${json[@]}" \
  -d '{"name":"Impeller erosion","modelId":"mdl-pump-001","severity":"major","occurrenceProbability":4,"detectability":7}' | jq '{id, riskPriorityNumber, riskClass}'

echo "== Validation error (German message) =="
curl -sS -X POST "${API}/indicators" "${auth[@]}" "${json[@]}" -H "Accept-Language: de" -d '{"name":"","value":"abc"}' | jq .

echo "== IAM: create an editor =="
curl -sS -X POST "${BASE_URL}/api/v1/iam/users" "${auth[@]}" "${json[@]}" \
  -d '{"username":"jane.doe","displayName":"Jane Doe","roles":["APM.Display","APM.Edit"],"password":"Change1234"}' | jq .
