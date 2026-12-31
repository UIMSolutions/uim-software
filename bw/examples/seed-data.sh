#!/usr/bin/env bash
# Run once against a service (ids are fixed). Builds a small data flow through the REST API and puts it into
# productive use: flat-file DataSource → transformation → DataStore object → DTP → process chain, a
# CompositeProvider and a query on top; every object is activated, the chain runs and the query is executed.
#   BASE_URL=http://localhost:8290 TENANT= USER_NAME=architect PASSWORD=... examples/seed-data.sh
set -euo pipefail
BASE_URL="${BASE_URL:-http://localhost:8290}"
TENANT="${TENANT:-}"
USER="${USER_NAME:-architect}"   # needs Edit, Integrate, Analyze and Approve (BwArchitect)
PASSWORD="${PASSWORD:?set PASSWORD}"
API="$BASE_URL/api/v1/bw"

TOKEN=$(curl -sS -X POST "$BASE_URL/api/v1/auth/login" -H 'Content-Type: application/json' \
  --data "{\"tenant\":\"$TENANT\",\"username\":\"$USER\",\"password\":\"$PASSWORD\"}" \
  | python3 -c 'import sys,json; print(json.load(sys.stdin)["access_token"])')
call() { # method path [body]
  curl -sS -X "$1" "$API/$2" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' ${3:+--data "$3"}
  echo
}
create_active() { # set body: create as draft, then activate (dependencies first)
  local id
  id=$(call POST "$1" "$2" | python3 -c 'import sys,json; print(json.load(sys.stdin)["id"])')
  call PUT "$1/$id" '{"status":"active"}' > /dev/null
  echo "$1/$id active"
}

echo "Seeding an example data flow to $BASE_URL (tenant '${TENANT:-provider}') as $USER"
create_active info-areas '{"id":"IA-EX","technicalName":"ZIA_EXAMPLE","name":"Example area"}'
create_active data-sources '{"id":"DS-EX","technicalName":"ZFF_EXAMPLE","name":"Example flat file","sourceSystem":"FILES","sourceType":"file","deltaMethod":"full","endpoint":"/inbound/example.csv"}'
create_active adsos '{"id":"ADSO-EX","technicalName":"ZEX_01","name":"Example data","infoAreaId":"IA-EX","adsoType":"standard","keyFields":"0MATERIAL","dataFields":"0AMOUNT"}'
create_active transformations '{"id":"TRF-EX","technicalName":"ZTR_EXAMPLE","name":"Flat file to ZEX_01","sourceId":"DS-EX","targetId":"ADSO-EX","ruleCount":2}'
create_active data-transfer-processes '{"id":"DTP-EX","technicalName":"ZDTP_EXAMPLE","name":"Full load example","transformationId":"TRF-EX","extractionMode":"full","packageSize":10000}'
create_active process-chains '{"id":"PC-EX","technicalName":"ZPC_EXAMPLE","name":"Example load","schedule":"daily","startTime":"04:00","steps":["DTP-EX"]}'
create_active composite-providers '{"id":"CP-EX","technicalName":"ZCP_EXAMPLE","name":"Example provider","infoAreaId":"IA-EX","primaryAdsoId":"ADSO-EX","joinType":"unionAll"}'
create_active queries '{"id":"Q-EX","technicalName":"ZQ_EXAMPLE","name":"Example query","providerId":"CP-EX","rows":"0MATERIAL","columns":"0AMOUNT"}'

call POST process-chains/PC-EX/run '{}'
call POST queries/Q-EX/execute '{}'
call GET "process-chains/PC-EX/lineage?depth=4"
