#!/usr/bin/env bash
# Creates a small planning scenario through the REST API (JWT).
#   BASE_URL=http://localhost:8132 IBP_USER=planner IBP_PASSWORD=... examples/seed-data.sh
set -euo pipefail

BASE_URL="${BASE_URL:-http://localhost:8132}"
IBP_USER="${IBP_USER:-admin}"
IBP_PASSWORD="${IBP_PASSWORD:?set IBP_PASSWORD}"
API="$BASE_URL/api/v1/ibp"

TOKEN=$(curl -sS -X POST "$BASE_URL/api/v1/auth/login" -H 'Content-Type: application/json' \
  --data "{\"username\":\"$IBP_USER\",\"password\":\"$IBP_PASSWORD\"}" \
  | python3 -c 'import sys,json; print(json.load(sys.stdin)["access_token"])')

post() { # path json → id
  curl -sS -X POST "$API/$1" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' --data "$2" \
    | python3 -c 'import sys,json; d=json.load(sys.stdin); print(d.get("id") or d)'
}

AREA=$(post planning-areas '{"code":"DEMO","name":"Demo Planning Area","status":"active","timeBucket":"month","currency":"EUR"}')
CYCLE=$(post sop-cycles "{\"name\":\"Demo S&OP\",\"planningAreaId\":\"$AREA\",\"cyclePeriod\":\"2027-02\"}")
DEMAND=$(post demand-plans "{\"name\":\"Demo demand\",\"planningAreaId\":\"$AREA\",\"sopCycleId\":\"$CYCLE\",\"productId\":\"FG-1\",\"consensusQuantity\":1000}")
SUPPLY=$(post supply-plans "{\"name\":\"Demo supply\",\"planningAreaId\":\"$AREA\",\"demandPlanId\":\"$DEMAND\",\"productId\":\"FG-1\",\"location\":\"Plant 1\",\"plannedQuantity\":1000,\"availableCapacity\":1200}")
echo "planning area $AREA, cycle $CYCLE, demand $DEMAND, supply $SUPPLY"
echo "Consensus gate:"
curl -sS -H "Authorization: Bearer $TOKEN" "$API/sop-cycles/$CYCLE/readiness"; echo
