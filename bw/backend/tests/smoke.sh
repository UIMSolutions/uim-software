#!/usr/bin/env bash
# HTTP smoke test against a freshly started service with demo data and the demo tenant (it creates fixed data:
# run once per start).
#   BW_STORAGE=memory BW_DEMO_TENANT=true BW_ADMIN_PASSWORD=Admin-Pass-2026 BW_DEMO_PASSWORD=Demo-Pass-2026 \
#     ./build/uim-bw-platform-service &
#   BASE=http://localhost:8290 ADMIN_PW=Admin-Pass-2026 DEMO_PW=Demo-Pass-2026 tests/smoke.sh
set -euo pipefail
BASE=${BASE:-http://localhost:8290}
ADMIN_PW=${ADMIN_PW:?set ADMIN_PW}
DEMO_PW=${DEMO_PW:?set DEMO_PW}
API="$BASE/api/v1/bw"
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
check "objects need token" 401 "$(status "$API/info-objects")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/info-objects")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data '{"username":"admin","password":"nope"}')"
check "unknown tenant" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data "{\"tenant\":\"nope\",\"username\":\"admin\",\"password\":\"$ADMIN_PW\"}")"

ADMIN=$(token admin "$ADMIN_PW")
ANALYST=$(token analyst "$DEMO_PW")
MODELER=$(token modeler "$DEMO_PW")
ENGINEER=$(token engineer "$DEMO_PW")
ARCHITECT=$(token architect "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
ACME=$(token analyst "$DEMO_PW" acme)
ACME_ADMIN=$(token admin "$DEMO_PW" acme)

# Session, profile, search, notifications, launchpad
check "me" viewer "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/me" | json 'd["username"]')"
check "tenant" default "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/tenant" | json 'd["id"]')"
check "profile language patch" de "$(curl -s -X PATCH -H "$(auth "$ANALYST")" "${JSON[@]}" --data '{"language":"de"}' "$BASE/api/v1/auth/profile" | json 'd["language"]')"
check "profile invalid email" 400 "$(status -X PUT -H "$(auth "$ANALYST")" "${JSON[@]}" --data '{"displayName":"A","email":"nope"}' "$BASE/api/v1/auth/profile")"
check "search" True "$(curl -s -H "$(auth "$VIEWER")" "$API/search?q=sales" | json 'd["total"] >= 2')"
check "search needs token" 401 "$(status "$API/search?q=sales")"
check "notifications" True "$(curl -s -H "$(auth "$VIEWER")" "$API/notifications" | json 'd["attentionTotal"] > 0 and "items" in d and "unread" in d')"
check "overview" True "$(curl -s -H "$(auth "$VIEWER")" "$API/overview" | json 'len(d["recentRuns"]) > 0 and d["attention"]["failedChains"] >= 1')"

# Lists, filters, authorization, validation
check "list info objects" 200 "$(status -H "$(auth "$VIEWER")" "$API/info-objects?search=amount&orderby=technicalName&\$top=10")"
check "filter by field" True "$(curl -s -H "$(auth "$VIEWER")" "$API/info-objects?infoObjectType=keyFigure" | json 'd["total"] >= 2 and all(i["infoObjectType"] == "keyFigure" for i in d["resources"])')"
check "viewer cannot create" 403 "$(status -X POST -H "$(auth "$VIEWER")" "${JSON[@]}" --data '{"technicalName":"ZIA_X","name":"X"}' "$API/info-areas")"
check "engineer cannot model" 403 "$(status -X POST -H "$(auth "$ENGINEER")" "${JSON[@]}" --data '{"technicalName":"ZIA_X","name":"X"}' "$API/info-areas")"
check "validation error" 400 "$(status -X POST -H "$(auth "$MODELER")" "${JSON[@]}" --data '{}' "$API/info-areas")"
MSG=$(curl -s -X POST -H "$(auth "$MODELER")" -H 'Accept-Language: de-DE' "${JSON[@]}" --data '{}' "$API/info-areas" | json 'd["error"]["details"][0]["message"]')
check "german validation message" "Geben Sie einen Wert ein." "$MSG"
check "technical name unique" 409 "$(status -X POST -H "$(auth "$MODELER")" "${JSON[@]}" --data '{"technicalName":"zia_sales","name":"Duplicate"}' "$API/info-areas")"

# Object versions: draft → active (Approve) → revised on change → active
IA=$(post "$MODELER" "$API/info-areas" '{"technicalName":"zia_smoke","name":"Smoke area"}' | json 'd["id"]')
check "created as draft, upper case name" "draft ZIA_SMOKE" "$(curl -s -H "$(auth "$VIEWER")" "$API/info-areas/$IA" | json 'd["status"] + " " + d["technicalName"]')"
check "modeler cannot activate" 403 "$(put "$MODELER" "info-areas/$IA" '{"status":"active"}')"
check "architect activates" 200 "$(put "$ARCHITECT" "info-areas/$IA" '{"status":"active"}')"
put "$MODELER" "info-areas/$IA" '{"name":"Smoke area (changed)"}' > /dev/null
check "change makes it revised" revised "$(curl -s -H "$(auth "$VIEWER")" "$API/info-areas/$IA" | json 'd["status"]')"
check "used object cannot be deleted" 409 "$(status -X DELETE -H "$(auth "$ARCHITECT")" "$API/info-objects/IO-UNIT")"
check "where-used" True "$(curl -s -H "$(auth "$VIEWER")" "$API/info-objects/IO-UNIT/where-used" | json 'd["total"] >= 1')"
check "lineage" True "$(curl -s -H "$(auth "$VIEWER")" "$API/process-chains/PC-SALES/lineage?depth=3" | json 'len(d["nodes"]) >= 3')"

# Loads and queries
check "viewer cannot run chain" 403 "$(status -X POST -H "$(auth "$VIEWER")" "$API/process-chains/PC-SALES/run")"
check "run chain" succeeded "$(post "$ENGINEER" "$API/process-chains/PC-SALES/run" '{}' | json 'd["status"]')"
check "failing chain" failed "$(post "$ENGINEER" "$API/process-chains/PC-FIN/run" '{}' | json 'd["status"]')"
check "draft chain cannot run" 409 "$(status -X POST -H "$(auth "$ENGINEER")" "$API/process-chains/PC-PLAN/run")"
check "run history" True "$(curl -s -H "$(auth "$VIEWER")" "$API/process-chains/PC-SALES/runs" | json 'd["count"] >= 2')"
check "query variable missing" 400 "$(status -X POST -H "$(auth "$ANALYST")" "${JSON[@]}" --data '{}' "$API/queries/Q-SALES/execute")"
check "execute query" 6 "$(post "$ANALYST" "$API/queries/Q-SALES/execute" '{"variables":{"VAR_YEAR":"2026"}}' | json 'len(d["rows"])')"
check "draft query not executable" 409 "$(status -X POST -H "$(auth "$ANALYST")" "${JSON[@]}" --data '{}' "$API/queries/Q-MARGIN/execute")"
check "viewer cannot execute" 403 "$(status -X POST -H "$(auth "$VIEWER")" "${JSON[@]}" --data '{}' "$API/queries/Q-TOPCUST/execute")"
check "api catalog" True "$(curl -s -H "$(auth "$VIEWER")" "$API/api-catalog" | json 'd["count"] >= 2')"

# IAM: users, roles, password policy
check "iam needs admin" 403 "$(status -H "$(auth "$ANALYST")" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/users")"
check "iam built-in roles" True "$(curl -s -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/roles" | json 'len([r for r in d["resources"] if r["builtIn"]]) >= 8')"
check "custom role" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"name":"ReportingLead","description":"Reporting lead","scopes":["Display","Analyze"]}' "$BASE/api/v1/iam/roles")"
check "custom role cannot grant TenantAdmin" 400 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"name":"Sneaky","scopes":["TenantAdmin"]}' "$BASE/api/v1/iam/roles")"
check "built-in role read only" 409 "$(status -X PUT -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"scopes":["Display"]}' "$BASE/api/v1/iam/roles/Viewer")"
check "create user" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data "{\"username\":\"lead\",\"displayName\":\"Reporting Lead\",\"roles\":[\"ReportingLead\"],\"password\":\"Report-Pass-2026\"}" "$BASE/api/v1/iam/users")"
LEAD=$(token lead Report-Pass-2026)
check "weak password rejected" 400 "$(status -X POST -H "$(auth "$LEAD")" "${JSON[@]}" --data '{"currentPassword":"Report-Pass-2026","newPassword":"short"}' "$BASE/api/v1/auth/password")"
check "change password" 204 "$(status -X POST -H "$(auth "$LEAD")" "${JSON[@]}" --data '{"currentPassword":"Report-Pass-2026","newPassword":"Report-Pass-2027"}' "$BASE/api/v1/auth/password")"
check "login with new password" True "$([[ -n "$(token lead Report-Pass-2027)" ]] && echo True || echo False)"
check "iam audit" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/metrics")"

# Multi-tenancy: isolation and tenant lifecycle
check "acme sees only its objects" True "$(curl -s -H "$(auth "$ACME")" "$API/info-objects" | json 'all(i["tenantId"] == "acme" for i in d["resources"]) and d["total"] == 3')"
check "acme cannot read provider object" 404 "$(status -H "$(auth "$ACME")" "$API/info-objects/IO-CUST")"
check "same key, own object" 201 "$(status -X POST -H "$(auth "$ACME_ADMIN")" "${JSON[@]}" --data '{"id":"IA-SALES","technicalName":"ZIA_ACME_SALES","name":"ACME sales"}' "$API/info-areas")"
check "provider object unchanged" True "$(curl -s -H "$(auth "$ADMIN")" "$API/info-areas/IA-SALES" | json 'd["name"] != "ACME sales"')"
check "acme admin sees own users" True "$(curl -s -H "$(auth "$ACME_ADMIN")" "$BASE/api/v1/iam/users" | json 'all(u["username"] != "modeler" for u in d["resources"])')"
check "tenants need operator" 403 "$(status -H "$(auth "$ACME_ADMIN")" "$BASE/api/v1/platform/tenants")"
check "onboard tenant" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"id":"smoke","name":"Smoke Warehouse","adminPassword":"Smoke-Pass-2026"}' "$BASE/api/v1/platform/tenants")"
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
