#!/usr/bin/env bash
# HTTP smoke test against a freshly started service with demo data and the demo tenant (it creates fixed data:
# run once per start).
#   PS_STORAGE=memory PS_DEMO_TENANT=true PS_ADMIN_PASSWORD=Admin-Pass-2026 PS_DEMO_PASSWORD=Demo-Pass-2026 \
#     ./build/uim-ps-platform-service &
#   BASE=http://localhost:8121 ADMIN_PW=Admin-Pass-2026 DEMO_PW=Demo-Pass-2026 tests/smoke.sh
set -euo pipefail
BASE=${BASE:-http://localhost:8121}
ADMIN_PW=${ADMIN_PW:?set ADMIN_PW}
DEMO_PW=${DEMO_PW:?set DEMO_PW}
API="$BASE/api/v1/ps"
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
check "projects need a token" 401 "$(status "$API/projects")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/projects")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data '{"username":"admin","password":"nope"}')"
check "unknown tenant" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data "{\"tenant\":\"nope\",\"username\":\"admin\",\"password\":\"$ADMIN_PW\"}")"

ADMIN=$(token admin "$ADMIN_PW")
MEMBER=$(token member "$DEMO_PW")
PLANNER=$(token planner "$DEMO_PW")
MANAGER=$(token manager "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
ACME=$(token planner "$DEMO_PW" acme)
ACME_ADMIN=$(token admin "$DEMO_PW" acme)

# Session, profile, search, notifications, launchpad
check "me" viewer "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/me" | json 'd["username"]')"
check "tenant" default "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/tenant" | json 'd["id"]')"
check "profile language patch" de "$(curl -s -X PATCH -H "$(auth "$PLANNER")" "${JSON[@]}" --data '{"language":"de"}' "$BASE/api/v1/auth/profile" | json 'd["language"]')"
check "profile invalid email" 400 "$(status -X PUT -H "$(auth "$PLANNER")" "${JSON[@]}" --data '{"displayName":"A","email":"nope"}' "$BASE/api/v1/auth/profile")"
check "search" True "$(curl -s -H "$(auth "$VIEWER")" "$API/search?q=hall" | json 'd["total"] >= 1')"
check "search needs token" 401 "$(status "$API/search?q=hall")"
check "notifications" True "$(curl -s -H "$(auth "$PLANNER")" "$API/notifications" | json 'd["attentionTotal"] > 0 and "items" in d')"
check "overview" True "$(curl -s -H "$(auth "$VIEWER")" "$API/overview" | json 'len(d["approvals"]) > 0 and d["metrics"]["activeProjects"] >= 4 and len(d["finances"]) >= 1')"

# Lists, filters, authorization and validation
check "list projects" 200 "$(status -H "$(auth "$VIEWER")" "$API/projects?search=hall&orderby=projectDefinition%20desc&\$top=10")"
check "filter by field" True "$(curl -s -H "$(auth "$VIEWER")" "$API/projects?budgetHealth=exceeded" | json 'd["total"] >= 1 and all(x["budgetHealth"] == "exceeded" for x in d["resources"])')"
check "filter overdue" True "$(curl -s -H "$(auth "$VIEWER")" "$API/milestones?overdue=true" | json 'd["total"] >= 1 and all(x["overdue"] for x in d["resources"])')"
for set in wbs-elements network-activities milestones costs budgets; do
  check "list $set" True "$(curl -s -H "$(auth "$VIEWER")" "$API/$set" | json 'd["count"] >= 5')"
done
check "viewer cannot create" 403 "$(status -X POST -H "$(auth "$VIEWER")" "${JSON[@]}" --data '{"name":"X"}' "$API/projects")"
check "team member cannot plan" 403 "$(status -X POST -H "$(auth "$MEMBER")" "${JSON[@]}" --data '{"projectId":"PRJ-1001","activityNumber":"9999"}' "$API/network-activities")"
check "validation error" 400 "$(status -X POST -H "$(auth "$PLANNER")" "${JSON[@]}" --data '{}' "$API/projects")"
MSG=$(curl -s -X POST -H "$(auth "$PLANNER")" -H 'Accept-Language: de-DE' "${JSON[@]}" --data '{}' "$API/projects" | json 'd["error"]["message"]')
check "German error message" True "$([[ "$MSG" == *"Daten"* || "$MSG" == *"Felder"* ]] && echo True || echo False)"
check "used project is kept" 409 "$(status -X DELETE -H "$(auth "$PLANNER")" "$API/projects/PRJ-1001")"
check "WBS cycle rejected" 400 "$(put "$PLANNER" wbs-elements/WBS-1001 '{"parentId":"WBS-1004"}')"
check "closed project is sealed" 409 "$(put "$MANAGER" projects/PRJ-1006 '{"name":"changed"}')"
check "locked project is frozen" 409 "$(put "$PLANNER" wbs-elements/WBS-6001 '{"name":"changed"}')"
check "planner cannot release" 403 "$(put "$PLANNER" projects/PRJ-1004 '{"status":"released"}')"
check "manager releases" 200 "$(put "$MANAGER" projects/PRJ-1004 '{"status":"released"}')"

# Project execution: confirmations, milestones, costs against budgets
check "team member confirms work" 60 "$(curl -s -X PUT -H "$(auth "$MEMBER")" "${JSON[@]}" --data '{"actualWork":540}' "$API/network-activities/ACT-1004" | json 'int(d["remainingWork"])')"
check "team member cannot change the plan" 403 "$(put "$MEMBER" network-activities/ACT-1004 '{"plannedWork":1}')"
check "team member reports a milestone" True "$(curl -s -X PUT -H "$(auth "$MEMBER")" "${JSON[@]}" --data '{"isReached":true}' "$API/milestones/MS-2002" | json 'd["isReached"] and len(d["actualDate"]) == 10')"
check "budget control" 409 "$(status -X POST -H "$(auth "$PLANNER")" "${JSON[@]}" --data '{"projectId":"PRJ-1003","actualCost":50000}' "$API/costs")"
check "costs within the budget" 201 "$(status -X POST -H "$(auth "$PLANNER")" "${JSON[@]}" --data '{"projectId":"PRJ-1003","actualCost":"100.50"}' "$API/costs")"
check "costs rolled up" 67100.5 "$(curl -s -H "$(auth "$VIEWER")" "$API/projects/PRJ-1003" | json 'd["totalActualCost"]')"
check "locked budget takes no costs" 409 "$(status -X POST -H "$(auth "$PLANNER")" "${JSON[@]}" --data '{"projectId":"PRJ-1005","actualCost":1}' "$API/costs")"
check "planner cannot approve a budget" 403 "$(put "$PLANNER" budgets/BDG-4001 '{"status":"approved"}')"
check "manager approves a budget" 200 "$(put "$MANAGER" budgets/BDG-4001 '{"status":"approved"}')"
check "project structure" True "$(curl -s -H "$(auth "$VIEWER")" "$API/projects/PRJ-1001/structure" | json 'd["entries"][0]["id"] == "WBS-1001" and d["count"] == 17')"
check "cost report" True "$(curl -s -H "$(auth "$VIEWER")" "$API/projects/PRJ-1001/cost-report" | json 'd["budget"] == 2350000 and abs(sum(c["actual"] for c in d["categories"]) - d["actual"]) < 0.01')"

# IAM: users, roles, password policy
check "iam needs admin" 403 "$(status -H "$(auth "$PLANNER")" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/users")"
check "iam built-in roles" True "$(curl -s -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/roles" | json 'len([r for r in d["resources"] if r["builtIn"]]) >= 6')"
check "custom role" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"name":"SiteLead","description":"Site lead","scopes":["Display","Collaborate"]}' "$BASE/api/v1/iam/roles")"
check "custom role cannot grant TenantAdmin" 400 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"name":"Sneaky","scopes":["TenantAdmin"]}' "$BASE/api/v1/iam/roles")"
check "built-in role read only" 409 "$(status -X PUT -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"scopes":["Display"]}' "$BASE/api/v1/iam/roles/Viewer")"
check "create user" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data "{\"username\":\"sitelead\",\"displayName\":\"Site Lead\",\"roles\":[\"SiteLead\"],\"password\":\"Site-Pass-2026\"}" "$BASE/api/v1/iam/users")"
SITELEAD=$(token sitelead Site-Pass-2026)
check "weak password rejected" 400 "$(status -X POST -H "$(auth "$SITELEAD")" "${JSON[@]}" --data '{"currentPassword":"Site-Pass-2026","newPassword":"short"}' "$BASE/api/v1/auth/password")"
check "change password" 204 "$(status -X POST -H "$(auth "$SITELEAD")" "${JSON[@]}" --data '{"currentPassword":"Site-Pass-2026","newPassword":"Site-Pass-2027"}' "$BASE/api/v1/auth/password")"
check "login with new password" True "$([[ -n "$(token sitelead Site-Pass-2027)" ]] && echo True || echo False)"
check "iam audit" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/metrics")"

# Multi-tenancy: isolation and tenant lifecycle
check "acme sees only its projects" True "$(curl -s -H "$(auth "$ACME")" "$API/projects" | json 'all(a["tenantId"] == "acme" for a in d["resources"]) and d["total"] >= 1')"
check "acme cannot read provider projects" 404 "$(status -H "$(auth "$ACME")" "$API/projects/PRJ-1002")"
check "acme admin sees own users" True "$(curl -s -H "$(auth "$ACME_ADMIN")" "$BASE/api/v1/iam/users" | json 'all(u["username"] != "manager" for u in d["resources"])')"
check "tenants need operator" 403 "$(status -H "$(auth "$ACME_ADMIN")" "$BASE/api/v1/platform/tenants")"
check "onboard tenant" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"id":"smoke","name":"Smoke Industries","adminPassword":"Smoke-Pass-2026"}' "$BASE/api/v1/platform/tenants")"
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
