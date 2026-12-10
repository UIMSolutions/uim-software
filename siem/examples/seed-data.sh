#!/usr/bin/env bash
# Run once against a service (ids are fixed). Plays a small detection scenario through the REST API:
# asset, threshold rule (engineered, enabled by the SOC manager), a brute-force burst that raises an alert,
# assignment and escalation to an incident.
#   BASE_URL=http://localhost:8175 TENANT= USER_NAME=manager PASSWORD=... examples/seed-data.sh
set -euo pipefail
BASE_URL="${BASE_URL:-http://localhost:8175}"
TENANT="${TENANT:-}"
USER="${USER_NAME:-manager}"   # needs Edit, Engineer, Approve and Respond (SocManager)
PASSWORD="${PASSWORD:?set PASSWORD}"
API="$BASE_URL/api/v1/siem"

TOKEN=$(curl -sS -X POST "$BASE_URL/api/v1/auth/login" -H 'Content-Type: application/json' \
  --data "{\"tenant\":\"$TENANT\",\"username\":\"$USER\",\"password\":\"$PASSWORD\"}" \
  | python3 -c 'import sys,json; print(json.load(sys.stdin)["access_token"])')
call() { # method path [body]
  curl -sS -X "$1" "$API/$2" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' ${3:+--data "$3"}
  echo
}
field() { python3 -c "import sys,json; print(json.load(sys.stdin)$1)"; }

echo "Seeding an example detection scenario to $BASE_URL (tenant '${TENANT:-provider}') as $USER"
call POST assets '{"id":"AST-EX1","assetTag":"EX-VPN","name":"Example VPN gateway","hostname":"vpn-ex.corp.local","ipAddress":"10.9.0.1","assetType":"networkDevice","criticality":"high"}'
call POST correlation-rules '{"id":"RUL-EX1","ruleCode":"EX-AUTH-1","name":"Example VPN brute force","ruleType":"threshold","matchCategory":"authentication","matchField":"outcome","matchValue":"failure","groupBy":"sourceIp","threshold":5,"windowSeconds":300,"severity":"high","mitreTactic":"Credential Access","mitreTechnique":"T1110"}'
call PUT correlation-rules/RUL-EX1 '{"status":"enabled"}'

# five failed logins from one source within a minute
batch="["
for i in 0 1 2 3 4; do
  ts=$(date -u -d "-$((5 - i)) seconds" +%Y-%m-%dT%H:%M:%SZ)
  batch+="{\"timestamp\":\"$ts\",\"message\":\"VPN login failed\",\"source\":\"firewall\",\"category\":\"authentication\",\"eventType\":\"login\",\"outcome\":\"failure\",\"username\":\"svc-backup\",\"hostname\":\"vpn-ex.corp.local\",\"sourceIp\":\"192.0.2.77\"}"
  [[ $i -lt 4 ]] && batch+=","
done
batch+="]"
curl -sS -X POST "$API/ingest" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' --data "$batch"; echo

ALERT=$(call GET "alerts?correlationRuleId=RUL-EX1&\$top=1" | field '["resources"][0]["id"]')
call POST "alerts/$ALERT/assign" '{}'
INC=$(call POST alerts/escalate "{\"alertIds\":[\"$ALERT\"],\"title\":\"VPN brute force against svc-backup\",\"category\":\"unauthorizedAccess\"}" | field '["id"]')
call GET "incidents/$INC"
call GET "incidents/$INC/timeline"
call GET assets/AST-EX1/risk
