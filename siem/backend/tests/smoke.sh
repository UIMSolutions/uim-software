#!/usr/bin/env bash
# HTTP smoke test against a freshly started service with demo data and the demo tenant (it creates fixed data:
# run once per start).
#   SIEM_STORAGE=memory SIEM_DEMO_TENANT=true SIEM_ADMIN_PASSWORD=Admin-Pass-2026 SIEM_DEMO_PASSWORD=Demo-Pass-2026 \
#     ./build/uim-siem-platform-service &
#   BASE=http://localhost:8175 ADMIN_PW=Admin-Pass-2026 DEMO_PW=Demo-Pass-2026 tests/smoke.sh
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
token() { # user password [tenant]
  curl -s -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' \
    --data "{\"tenant\":\"${3:-}\",\"username\":\"$1\",\"password\":\"$2\"}" | json 'd["access_token"]'
}
JSON=(-H 'Content-Type: application/json')
auth() { echo "Authorization: Bearer $1"; }
put() { # token path body → status
  status -X PUT -H "$(auth "$1")" "${JSON[@]}" --data "$3" "$API/$2"
}
post() { # token url body → body
  curl -s -X POST -H "$(auth "$1")" "${JSON[@]}" --data "$3" "$2"
}

# Public endpoints and protection
check "health" 200 "$(status "$BASE/api/v1/health")"
check "metadata public" 200 "$(status "$API/\$metadata")"
check "openapi public" 200 "$(status "$BASE/api/v1/openapi.json")"
check "auth config public" True "$(curl -s "$BASE/api/v1/auth/config" | json 'd["multiTenant"]')"
check "frontend served" 200 "$(status "$BASE/index.html")"
check "web ui login page" 200 "$(status "$BASE/ui/login")"
check "alerts need token" 401 "$(status "$API/alerts")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/alerts")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data '{"username":"admin","password":"nope"}')"
check "unknown tenant" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data "{\"tenant\":\"nope\",\"username\":\"admin\",\"password\":\"$ADMIN_PW\"}")"

ADMIN=$(token admin "$ADMIN_PW")
ANALYST=$(token analyst "$DEMO_PW")
RESPONDER=$(token responder "$DEMO_PW")
ENGINEER=$(token engineer "$DEMO_PW")
MANAGER=$(token manager "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
ACME=$(token analyst "$DEMO_PW" acme)
ACME_ADMIN=$(token admin "$DEMO_PW" acme)

# Session, profile, search, notifications, launchpad
check "me" viewer "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/me" | json 'd["username"]')"
check "tenant" default "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/tenant" | json 'd["id"]')"
check "profile language patch" de "$(curl -s -X PATCH -H "$(auth "$ANALYST")" "${JSON[@]}" --data '{"language":"de"}' "$BASE/api/v1/auth/profile" | json 'd["language"]')"
check "profile invalid email" 400 "$(status -X PUT -H "$(auth "$ANALYST")" "${JSON[@]}" --data '{"displayName":"A","email":"nope"}' "$BASE/api/v1/auth/profile")"
check "search" True "$(curl -s -H "$(auth "$VIEWER")" "$API/search?q=web" | json 'd["total"] >= 2')"
check "search needs token" 401 "$(status "$API/search?q=web")"
check "notifications" True "$(curl -s -H "$(auth "$VIEWER")" "$API/notifications" | json 'd["attentionTotal"] > 0 and "items" in d and "unread" in d')"
check "overview" True "$(curl -s -H "$(auth "$VIEWER")" "$API/overview" | json 'len(d["topAlerts"]) > 0')"

# Lists, filters, authorization
check "list alerts" 200 "$(status -H "$(auth "$VIEWER")" "$API/alerts?search=brute&orderby=riskScore%20desc&\$top=10")"
check "filter by field" True "$(curl -s -H "$(auth "$VIEWER")" "$API/alerts?severity=critical" | json 'd["total"] >= 1 and all(a["severity"] == "critical" for a in d["resources"])')"
check "viewer cannot create" 403 "$(status -X POST -H "$(auth "$VIEWER")" "${JSON[@]}" --data '{"assetTag":"X-1","name":"X"}' "$API/assets")"
check "validation error" 400 "$(status -X POST -H "$(auth "$ANALYST")" "${JSON[@]}" --data '{}' "$API/assets")"
MSG=$(curl -s -X POST -H "$(auth "$ANALYST")" -H 'Accept-Language: de-DE' "${JSON[@]}" --data '{}' "$API/assets" | json 'd["error"]["details"][0]["message"]')
check "german validation message" "Geben Sie einen Wert ein." "$MSG"
check "analyst cannot enable rule" 403 "$(put "$ANALYST" correlation-rules/RUL-ADMIN '{"status":"enabled"}')"
check "asset risk" True "$(curl -s -H "$(auth "$VIEWER")" "$API/assets/AST-WEB01/risk" | json '"riskScore" in d')"
check "indicator sightings" 200 "$(status -H "$(auth "$VIEWER")" "$API/threat-indicators/IOC-0001/sightings")"
check "rule test needs engineer" 403 "$(status -X POST -H "$(auth "$ANALYST")" "$API/correlation-rules/RUL-BRUTE/test")"
check "rule test" 200 "$(status -X POST -H "$(auth "$ENGINEER")" "$API/correlation-rules/RUL-BRUTE/test")"

# Ingestion and correlation: a threat indicator sighting raises an alert
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
RES=$(post "$ANALYST" "$API/ingest" "[{\"timestamp\":\"$NOW\",\"message\":\"smoke outbound\",\"category\":\"network\",\"sourceIp\":\"10.0.10.42\",\"destinationIp\":\"185.220.101.47\"},{\"message\":\"no timestamp\"}]")
check "ingest accepted / rejected" "1/1" "$(echo "$RES" | json 'str(d["accepted"]) + "/" + str(d["rejected"])')"
check "viewer cannot ingest" 403 "$(status -X POST -H "$(auth "$VIEWER")" "${JSON[@]}" --data "{\"timestamp\":\"$NOW\",\"message\":\"x\"}" "$API/ingest")"

# Triage and response
ALERT=$(curl -s -H "$(auth "$VIEWER")" "$API/alerts?status=open&orderby=riskScore%20desc&\$top=1" | json 'd["resources"][0]["id"]')
check "assign to me" analyst "$(post "$ANALYST" "$API/alerts/$ALERT/assign" '{}' | json 'd["assignedTo"]')"
check "analyst cannot escalate" 403 "$(status -X POST -H "$(auth "$ANALYST")" "${JSON[@]}" --data "{\"alertIds\":[\"$ALERT\"]}" "$API/alerts/escalate")"
INC=$(post "$RESPONDER" "$API/alerts/escalate" "{\"alertIds\":[\"$ALERT\"],\"title\":\"Smoke incident\",\"category\":\"malware\"}" | json 'd["id"]')
check "escalated" escalated "$(curl -s -H "$(auth "$VIEWER")" "$API/alerts/$ALERT" | json 'd["status"]')"
check "timeline" True "$(curl -s -H "$(auth "$VIEWER")" "$API/incidents/$INC/timeline" | json 'len(d["entries"]) >= 2')"
check "responder cannot close" 403 "$(put "$RESPONDER" "incidents/$INC" '{"status":"closed","summary":"s","lessonsLearned":"l"}')"
check "close needs summary" 400 "$(put "$MANAGER" "incidents/$INC" '{"status":"closed"}')"
check "manager closes" 200 "$(put "$MANAGER" "incidents/$INC" '{"status":"closed","summary":"Smoke","lessonsLearned":"None"}')"
check "closed incident sealed" 409 "$(put "$MANAGER" "incidents/$INC" '{"title":"changed"}')"

# IAM: users, roles, password policy
check "iam needs admin" 403 "$(status -H "$(auth "$ANALYST")" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/users")"
check "iam built-in roles" True "$(curl -s -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/roles" | json 'len([r for r in d["resources"] if r["builtIn"]]) >= 6')"
check "custom role" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"name":"ThreatHunter","description":"Threat hunting","scopes":["Display","Engineer"]}' "$BASE/api/v1/iam/roles")"
check "custom role cannot grant TenantAdmin" 400 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"name":"Sneaky","scopes":["TenantAdmin"]}' "$BASE/api/v1/iam/roles")"
check "built-in role read only" 409 "$(status -X PUT -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"scopes":["Display"]}' "$BASE/api/v1/iam/roles/Viewer")"
check "create user" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data "{\"username\":\"hunter\",\"displayName\":\"Hunter\",\"roles\":[\"ThreatHunter\"],\"password\":\"Hunt-Pass-2026\"}" "$BASE/api/v1/iam/users")"
HUNTER=$(token hunter Hunt-Pass-2026)
check "weak password rejected" 400 "$(status -X POST -H "$(auth "$HUNTER")" "${JSON[@]}" --data '{"currentPassword":"Hunt-Pass-2026","newPassword":"short"}' "$BASE/api/v1/auth/password")"
check "change password" 204 "$(status -X POST -H "$(auth "$HUNTER")" "${JSON[@]}" --data '{"currentPassword":"Hunt-Pass-2026","newPassword":"Hunt-Pass-2027"}' "$BASE/api/v1/auth/password")"
check "login with new password" True "$([[ -n "$(token hunter Hunt-Pass-2027)" ]] && echo True || echo False)"
check "iam audit" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/metrics")"

# Multi-tenancy: isolation and tenant lifecycle
check "acme sees only its assets" True "$(curl -s -H "$(auth "$ACME")" "$API/assets" | json 'all(a["tenantId"] == "acme" for a in d["resources"]) and d["total"] >= 1')"
check "acme cannot read provider asset" 404 "$(status -H "$(auth "$ACME")" "$API/assets/AST-WEB01")"
check "same key, own object" 201 "$(status -X POST -H "$(auth "$ACME")" "${JSON[@]}" --data '{"id":"AST-WEB01","assetTag":"ACME-WEB01","name":"ACME web server"}' "$API/assets")"
check "provider asset unchanged" True "$(curl -s -H "$(auth "$ADMIN")" "$API/assets/AST-WEB01" | json 'd["name"] != "ACME web server"')"
check "acme admin sees own users" True "$(curl -s -H "$(auth "$ACME_ADMIN")" "$BASE/api/v1/iam/users" | json 'all(u["username"] != "manager" for u in d["resources"])')"
check "tenants need operator" 403 "$(status -H "$(auth "$ACME_ADMIN")" "$BASE/api/v1/platform/tenants")"
check "onboard tenant" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"id":"smoke","name":"Smoke SOC","adminPassword":"Smoke-Pass-2026"}' "$BASE/api/v1/platform/tenants")"
check "new tenant admin login" True "$([[ -n "$(token admin Smoke-Pass-2026 smoke)" ]] && echo True || echo False)"
check "offboard needs suspension" 409 "$(status -X DELETE -H "$(auth "$ADMIN")" "$BASE/api/v1/platform/tenants/smoke")"
check "suspend tenant" 200 "$(status -X PUT -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"status":"suspended"}' "$BASE/api/v1/platform/tenants/smoke")"
check "suspended tenant login refused" error.tenantSuspended "$(curl -s -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data '{"tenant":"smoke","username":"admin","password":"Smoke-Pass-2026"}' | json 'd["error"]["messageKey"]')"
check "offboard tenant" 200 "$(status -X DELETE -H "$(auth "$ADMIN")" "$BASE/api/v1/platform/tenants/smoke")"

# Sign out
check "logout" 204 "$(status -X POST -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/logout")"
check "revoked token" 401 "$(status -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/me")"

if [[ $fail -ne 0 ]]; then echo "SMOKE TEST FAILED"; exit 1; fi
echo "all smoke checks passed"
