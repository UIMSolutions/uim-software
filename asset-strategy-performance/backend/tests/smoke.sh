#!/usr/bin/env bash
# HTTP smoke test against a freshly started service with demo data and the demo tenant (it creates fixed data:
# run once per start).
#   ASP_STORAGE=memory ASP_DEMO_TENANT=true ASP_ADMIN_PASSWORD=Admin-Pass-2026 ASP_DEMO_PASSWORD=Demo-Pass-2026 \
#     ./build/uim-asset-strategy-performance-platform-service &
#   BASE=http://localhost:8105 ADMIN_PW=Admin-Pass-2026 DEMO_PW=Demo-Pass-2026 tests/smoke.sh
set -euo pipefail
BASE=${BASE:-http://localhost:8105}
ADMIN_PW=${ADMIN_PW:?set ADMIN_PW}
DEMO_PW=${DEMO_PW:?set DEMO_PW}
API="$BASE/api/v1/asset-strategy-performance"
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
check "equipment needs token" 401 "$(status "$API/equipment")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/equipment")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data '{"username":"admin","password":"nope"}')"
check "unknown tenant" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data "{\"tenant\":\"nope\",\"username\":\"admin\",\"password\":\"$ADMIN_PW\"}")"

ADMIN=$(token admin "$ADMIN_PW")
TECHNICIAN=$(token technician "$DEMO_PW")
ENGINEER=$(token engineer "$DEMO_PW")
MANAGER=$(token manager "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
ACME=$(token engineer "$DEMO_PW" acme)
ACME_ADMIN=$(token admin "$DEMO_PW" acme)

# Session, profile, search, notifications, launchpad
check "me" viewer "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/me" | json 'd["username"]')"
check "tenant" default "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/tenant" | json 'd["id"]')"
check "profile language patch" de "$(curl -s -X PATCH -H "$(auth "$ENGINEER")" "${JSON[@]}" --data '{"language":"de"}' "$BASE/api/v1/auth/profile" | json 'd["language"]')"
check "profile invalid email" 400 "$(status -X PUT -H "$(auth "$ENGINEER")" "${JSON[@]}" --data '{"displayName":"A","email":"nope"}' "$BASE/api/v1/auth/profile")"
check "search" True "$(curl -s -H "$(auth "$VIEWER")" "$API/search?q=pump" | json 'd["total"] >= 3')"
check "search needs token" 401 "$(status "$API/search?q=pump")"
check "notifications" True "$(curl -s -H "$(auth "$ENGINEER")" "$API/notifications" | json 'd["attentionTotal"] > 0 and "items" in d')"
check "overview" True "$(curl -s -H "$(auth "$VIEWER")" "$API/overview" | json 'len(d["approvals"]) > 0 and d["metrics"]["equipment"] >= 9 and len(d["riskMatrix"]["cells"]) == 25')"

# Lists, filters, authorization and validation
check "list equipment" 200 "$(status -H "$(auth "$VIEWER")" "$API/equipment?search=pump&orderby=equipmentNumber%20desc&\$top=10")"
check "filter by field" True "$(curl -s -H "$(auth "$VIEWER")" "$API/equipment?criticality=high" | json 'd["total"] >= 1 and all(x["criticality"] == "high" for x in d["resources"])')"
check "filter overdue" True "$(curl -s -H "$(auth "$VIEWER")" "$API/equipment?maintenanceOverdue=true" | json 'd["total"] >= 1 and all(x["maintenanceOverdue"] for x in d["resources"])')"
check "viewer cannot create" 403 "$(status -X POST -H "$(auth "$VIEWER")" "${JSON[@]}" --data '{"name":"X"}' "$API/equipment")"
check "technician cannot maintain equipment" 403 "$(status -X POST -H "$(auth "$TECHNICIAN")" "${JSON[@]}" --data '{"name":"X","locationId":"FL-1110"}' "$API/equipment")"
check "validation error" 400 "$(status -X POST -H "$(auth "$ENGINEER")" "${JSON[@]}" --data '{}' "$API/equipment")"
MSG=$(curl -s -X POST -H "$(auth "$ENGINEER")" -H 'Accept-Language: de-DE' "${JSON[@]}" --data '{}' "$API/equipment" | json 'd["error"]["message"]')
check "German error message" True "$([[ "$MSG" != *"required"* ]] && echo True || echo False)"
check "used location is kept" 409 "$(status -X DELETE -H "$(auth "$ENGINEER")" "$API/locations/FL-1110")"
check "location cycle rejected" 400 "$(put "$ENGINEER" locations/FL-1000 '{"parentLocationId":"FL-1110"}')"
check "released instruction is locked" 409 "$(put "$MANAGER" instructions/INS-1001 '{"name":"changed"}')"
check "engineer cannot release" 403 "$(put "$ENGINEER" instructions/INS-1003 '{"status":"released"}')"

# Asset strategy: FMEA, assessments, condition monitoring
FM=$(post "$TECHNICIAN" "$API/failure-modes" '{"name":"Coupling misalignment","equipmentId":"EQ-1004","severity":9,"occurrence":4,"detection":5}')
check "technician reports failure mode" True "$(json 'd["riskPriorityNumber"] == 180 and d["riskLevel"] == "critical"' <<<"$FM")"
FM_ID=$(json 'd["id"]' <<<"$FM")
check "mitigation required" 400 "$(put "$TECHNICIAN" "failure-modes/$FM_ID" '{"status":"mitigationPlanned"}')"
check "technician cannot accept risk" 403 "$(put "$TECHNICIAN" "failure-modes/$FM_ID" '{"status":"accepted"}')"
check "equipment rolls up the RPN" True "$(curl -s -H "$(auth "$VIEWER")" "$API/equipment/EQ-1004" | json 'd["highestRpn"] >= 180')"
check "technician cannot approve" 403 "$(put "$TECHNICIAN" assessments/ASM-1005 '{"status":"approved"}')"
check "approval needs a review date" 400 "$(put "$MANAGER" assessments/ASM-1005 '{"status":"approved"}')"
check "manager approves assessment" 200 "$(put "$MANAGER" assessments/ASM-1005 '{"status":"approved","nextReviewDate":"2027-12-01"}')"
check "criticality transferred" True "$(curl -s -H "$(auth "$VIEWER")" "$API/equipment/EQ-1003" | json 'd["criticality"] != "unassessed" and d["riskScore"] == 8')"
check "approved assessment sealed" 409 "$(put "$MANAGER" assessments/ASM-1005 '{"findings":"changed"}')"
check "reading turns critical" critical "$(curl -s -X PUT -H "$(auth "$TECHNICIAN")" "${JSON[@]}" --data '{"currentValue":7.5}' "$API/indicators/IND-1001" | json 'd["status"]')"
check "condition rolled up" critical "$(curl -s -H "$(auth "$VIEWER")" "$API/equipment/EQ-1001" | json 'd["conditionStatus"]')"
check "risk profile" True "$(curl -s -H "$(auth "$VIEWER")" "$API/equipment/EQ-1001/risk-profile" | json 'd["failureModes"][0]["riskPriorityNumber"] >= d["failureModes"][-1]["riskPriorityNumber"] and len(d["indicators"]) == 3')"
check "installed equipment" True "$(curl -s -H "$(auth "$VIEWER")" "$API/locations/FL-1000/equipment" | json 'd["count"] == 9')"
check "risk matrix" True "$(curl -s -H "$(auth "$VIEWER")" "$API/risk-matrix" | json 'sum(c["count"] for c in d["cells"]) + d["unassessed"] == d["total"]')"
check "engineer cannot decommission" 403 "$(put "$ENGINEER" equipment/EQ-1002 '{"status":"decommissioned"}')"
check "manager decommissions" 200 "$(put "$MANAGER" equipment/EQ-1002 '{"status":"decommissioned"}')"
check "decommissioned equipment sealed" 409 "$(put "$MANAGER" equipment/EQ-1002 '{"name":"changed"}')"

# File storage: a technician attaches an inspection report to a piece of equipment
UPLOAD=$(mktemp) && printf 'EN 10204 3.1' > "$UPLOAD"
FILE=$(curl -s -H "$(auth "$TECHNICIAN")" -F "file=@$UPLOAD;filename=cert.txt;type=text/html" -F entitySet=equipment -F entityId=EQ-1001 "$BASE/api/v1/files" | json 'd["id"]')
check "viewer cannot upload" 403 "$(status -H "$(auth "$VIEWER")" -F "file=@$UPLOAD" "$BASE/api/v1/files")"
check "attachment listed" cert.txt "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/files?entitySet=equipment&entityId=EQ-1001" | json 'd["resources"][0]["name"]')"
check "download" "EN 10204 3.1" "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/files/$FILE/content")"
check "never shown inline" True "$(curl -s -D - -o /dev/null -H "$(auth "$VIEWER")" "$BASE/api/v1/files/$FILE/content" | grep -qi '^content-disposition: attachment' && echo True || echo False)"
check "file of another user" 403 "$(status -X DELETE -H "$(auth "$ENGINEER")" "$BASE/api/v1/files/$FILE")"
check "file of another tenant" 404 "$(status -H "$(auth "$ACME")" "$BASE/api/v1/files/$FILE/content")"
check "manager deletes it" 204 "$(status -X DELETE -H "$(auth "$MANAGER")" "$BASE/api/v1/files/$FILE")"

# Web UI (tabler.io): sign-in with CSRF token, both languages, sidebars, administration only for administrators
webLogin() { # user password -> cookie jar
  local jar csrf; jar=$(mktemp)
  csrf=$(curl -s -c "$jar" "$BASE/ui/login" | grep -o 'name="_csrf" value="[^"]*"' | head -1 | cut -d'"' -f4)
  curl -s -o /dev/null -b "$jar" -c "$jar" --data-urlencode "_csrf=$csrf" --data-urlencode "username=$1" --data-urlencode "password=$2" "$BASE/ui/login"
  echo "$jar"
}
has() { grep -q "$1" && echo True || echo False; }
check "web ui needs sign-in" 302 "$(status "$BASE/ui/")"
WEB=$(webLogin admin "$ADMIN_PW")
check "web ui English" True "$(curl -s -b "$WEB" "$BASE/ui/locations?lang=en" | has 'lang="en"')"
check "web ui German" True "$(curl -s -b "$WEB" "$BASE/ui/locations?lang=de" | has 'Fehlerarten')"
PAGE=$(curl -s -b "$WEB" "$BASE/ui/equipment/EQ-1001")
check "left sidebar" True "$(has 'data-asp-toggle="left"' <<<"$PAGE")"
check "right sidebar" True "$(has 'id="asp-sidebar-right"' <<<"$PAGE")"
check "risk profile on equipment page" True "$(has 'asp-insight' <<<"$PAGE")"
for page in "" search?q=pump notifications profile settings help files locations models equipment functions failure-modes assessments instructions indicators equipment/new failure-modes/new?equipmentId=EQ-1001 locations/FL-1000 models/MOD-100 failure-modes/FM-1001 assessments/ASM-1001 instructions/INS-1001 indicators/IND-1001 admin/users admin/users/new admin/roles admin/roles/new admin/roles/Viewer admin/audit; do
  check "web /ui/$page" 200 "$(status -b "$WEB" "$BASE/ui/$page")"
done
check "post needs csrf" 403 "$(status -b "$WEB" -X POST -d name=X "$BASE/ui/equipment/new")"
WEBVIEW=$(webLogin viewer "$DEMO_PW")
check "administration is protected" 403 "$(status -b "$WEBVIEW" "$BASE/ui/admin/roles")"
check "viewer has no create form" 403 "$(status -b "$WEBVIEW" "$BASE/ui/equipment/new")"
# Web file storage: inline preview only for verified images / text, description editing, role copy
csrfOf() { curl -s -b "$1" "$BASE/ui/files" | grep -o 'name="_csrf" value="[^"]*"' | head -1 | cut -d'"' -f4; }
WEBTECH=$(webLogin technician "$DEMO_PW")
PNG=$(mktemp); printf '\x89PNG\r\n\x1a\n\0\0\0\rIHDR' >"$PNG"
FAKE=$(mktemp); printf '<script>alert(1)</script>' >"$FAKE"
curl -s -o /dev/null -b "$WEBTECH" -F "_csrf=$(csrfOf "$WEBTECH")" -F "file=@$PNG;filename=pump.png;type=image/png" "$BASE/ui/files"
curl -s -o /dev/null -b "$WEBTECH" -F "_csrf=$(csrfOf "$WEBTECH")" -F "file=@$FAKE;filename=fake.png;type=image/png" "$BASE/ui/files"
fileId() { curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/files?search=$1" | json 'd["resources"][0]["id"]'; }
PNGID=$(fileId pump.png); FAKEID=$(fileId fake.png)
check "preview offered" True "$(curl -s -b "$WEBTECH" "$BASE/ui/files" | has "/ui/files/$PNGID/preview")"
check "image preview inline" True "$(curl -s -D - -o /dev/null -b "$WEBTECH" "$BASE/ui/files/$PNGID/preview" | grep -qi '^content-disposition: inline' && echo True || echo False)"
check "image preview type from content" True "$(curl -s -D - -o /dev/null -b "$WEBTECH" "$BASE/ui/files/$PNGID/preview" | grep -qi '^content-type: image/png' && echo True || echo False)"
check "disguised file downloaded instead" True "$(curl -s -D - -o /dev/null -b "$WEBTECH" "$BASE/ui/files/$FAKEID/preview" | grep -qi '^content-disposition: attachment' && echo True || echo False)"
check "describe own file" 302 "$(status -b "$WEBTECH" --data-urlencode "_csrf=$(csrfOf "$WEBTECH")" --data-urlencode "description=Pump P-101 nameplate" "$BASE/ui/files/$PNGID/describe")"
check "description saved" "Pump P-101 nameplate" "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/files/$PNGID" | json 'd["description"]')"
check "viewer cannot describe" 403 "$(status -b "$WEBVIEW" --data-urlencode "_csrf=$(csrfOf "$WEBVIEW")" --data-urlencode "description=x" "$BASE/ui/files/$PNGID/describe")"
check "copy role offered" True "$(curl -s -b "$WEB" "$BASE/ui/admin/roles/AssetManager" | has 'roles/new?from=AssetManager')"
COPY=$(curl -s -b "$WEB" "$BASE/ui/admin/roles/new?from=PlatformOperator")
check "copy drops tenant admin" False "$(has 'value="TenantAdmin" checked' <<<"$COPY")"
check "copy prefills scopes" True "$(curl -s -b "$WEB" "$BASE/ui/admin/roles/new?from=AssetManager" | has 'value="Approve" checked')"

# IAM: users, roles, password policy
check "iam needs admin" 403 "$(status -H "$(auth "$ENGINEER")" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/users")"
check "iam built-in roles" True "$(curl -s -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/roles" | json 'len([r for r in d["resources"] if r["builtIn"]]) >= 6')"
check "custom role" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"name":"ShiftLead","description":"Shift lead","scopes":["Display","Collaborate"]}' "$BASE/api/v1/iam/roles")"
check "custom role cannot grant TenantAdmin" 400 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"name":"Sneaky","scopes":["TenantAdmin"]}' "$BASE/api/v1/iam/roles")"
check "built-in role read only" 409 "$(status -X PUT -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"scopes":["Display"]}' "$BASE/api/v1/iam/roles/Viewer")"
check "create user" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data "{\"username\":\"broker\",\"displayName\":\"Shift Lead\",\"roles\":[\"ShiftLead\"],\"password\":\"Brok-Pass-2026\"}" "$BASE/api/v1/iam/users")"
BROKER=$(token broker Brok-Pass-2026)
check "weak password rejected" 400 "$(status -X POST -H "$(auth "$BROKER")" "${JSON[@]}" --data '{"currentPassword":"Brok-Pass-2026","newPassword":"short"}' "$BASE/api/v1/auth/password")"
check "change password" 204 "$(status -X POST -H "$(auth "$BROKER")" "${JSON[@]}" --data '{"currentPassword":"Brok-Pass-2026","newPassword":"Brok-Pass-2027"}' "$BASE/api/v1/auth/password")"
check "login with new password" True "$([[ -n "$(token broker Brok-Pass-2027)" ]] && echo True || echo False)"
check "iam audit" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/metrics")"

# Multi-tenancy: isolation and tenant lifecycle
check "acme sees only its equipment" True "$(curl -s -H "$(auth "$ACME")" "$API/equipment" | json 'all(a["tenantId"] == "acme" for a in d["resources"]) and d["total"] >= 1')"
check "acme cannot read provider equipment" 404 "$(status -H "$(auth "$ACME")" "$API/equipment/EQ-1001")"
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
