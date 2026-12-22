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
check "products need token" 401 "$(status "$API/products")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/products")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data '{"username":"admin","password":"nope"}')"
check "unknown tenant" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data "{\"tenant\":\"nope\",\"username\":\"admin\",\"password\":\"$ADMIN_PW\"}")"

ADMIN=$(token admin "$ADMIN_PW")
SUPPLIER=$(token supplier "$DEMO_PW")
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
check "search" True "$(curl -s -H "$(auth "$VIEWER")" "$API/search?q=e-bike" | json 'd["total"] >= 3')"
check "search needs token" 401 "$(status "$API/search?q=e-bike")"
check "notifications" True "$(curl -s -H "$(auth "$ENGINEER")" "$API/notifications" | json 'd["attentionTotal"] > 0 and "items" in d and "unread" in d')"
check "overview" True "$(curl -s -H "$(auth "$VIEWER")" "$API/overview" | json 'len(d["approvals"]) > 0 and d["metrics"]["openChanges"] > 0 and d["alerts"]["criticalChanges"] == 1')"

# Lists, filters, authorization
check "list products" 200 "$(status -H "$(auth "$VIEWER")" "$API/products?search=bike&orderby=productNumber%20desc&\$top=10")"
check "filter by field" True "$(curl -s -H "$(auth "$VIEWER")" "$API/products?productType=rawMaterial" | json 'd["total"] >= 1 and all(x["productType"] == "rawMaterial" for x in d["resources"])')"
check "filter overdue" True "$(curl -s -H "$(auth "$VIEWER")" "$API/change-requests?overdue=true" | json 'd["total"] >= 1 and all(x["overdue"] for x in d["resources"])')"
check "viewer cannot create" 403 "$(status -X POST -H "$(auth "$VIEWER")" "${JSON[@]}" --data '{"name":"X"}' "$API/products")"
check "supplier cannot maintain products" 403 "$(status -X POST -H "$(auth "$SUPPLIER")" "${JSON[@]}" --data '{"name":"X"}' "$API/products")"
check "validation error" 400 "$(status -X POST -H "$(auth "$ENGINEER")" "${JSON[@]}" --data '{}' "$API/products")"
MSG=$(curl -s -X POST -H "$(auth "$ENGINEER")" -H 'Accept-Language: de-DE' "${JSON[@]}" --data '{}' "$API/products" | json 'd["error"]["details"][0]["message"]')
check "german validation message" "Geben Sie einen Wert ein." "$MSG"
check "used product is kept" 409 "$(status -X DELETE -H "$(auth "$ENGINEER")" "$API/products/PRD-1101")"
check "released BOM is locked" 409 "$(put "$MANAGER" boms/BOM-1000 '{"name":"changed"}')"
check "engineer cannot release" 403 "$(put "$ENGINEER" boms/BOM-1001 '{"status":"released"}')"
check "cyclic BOM rejected" 400 "$(status -X POST -H "$(auth "$ENGINEER")" "${JSON[@]}" --data '{"name":"Loop","productId":"PRD-1103","components":"PRD-1000:1"}' "$API/boms")"

# Explosion, where-used, impact
check "explosion" True "$(curl -s -H "$(auth "$VIEWER")" "$API/products/PRD-1000/explosion" | json 'd["bomId"] == "BOM-1000" and any(l["productId"] == "PRD-1202" and l["level"] == 2 and l["totalQuantity"] == 72 for l in d["lines"])')"
check "where used" True "$(curl -s -H "$(auth "$VIEWER")" "$API/products/PRD-1101/where-used" | json 'd["count"] >= 4')"
check "impact" True "$(curl -s -H "$(auth "$VIEWER")" "$API/change-requests/ECR-1000/impact" | json 'd["affectedCount"] == 2')"

# File storage: a supplier attaches a certificate to a document
UPLOAD=$(mktemp) && printf 'EN 10204 3.1' > "$UPLOAD"
FILE=$(curl -s -H "$(auth "$SUPPLIER")" -F "file=@$UPLOAD;filename=cert.txt;type=text/html" -F entitySet=documents -F entityId=DOC-1002 "$BASE/api/v1/files" | json 'd["id"]')
check "viewer cannot upload" 403 "$(status -H "$(auth "$VIEWER")" -F "file=@$UPLOAD" "$BASE/api/v1/files")"
check "attachment listed" cert.txt "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/files?entitySet=documents&entityId=DOC-1002" | json 'd["resources"][0]["name"]')"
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
check "web ui English" True "$(curl -s -b "$WEB" "$BASE/ui/products?lang=en" | has 'lang="en"')"
check "web ui German" True "$(curl -s -b "$WEB" "$BASE/ui/products?lang=de" | has 'Produkte')"
PAGE=$(curl -s -b "$WEB" "$BASE/ui/products/PRD-1000")
check "left sidebar" True "$(has 'data-asp-toggle="left"' <<<"$PAGE")"
check "right sidebar" True "$(has 'id="asp-sidebar-right"' <<<"$PAGE")"
check "explosion on product page" True "$(has 'id="explosion"' <<<"$PAGE")"
for page in "" search?q=bike notifications profile settings help files products product-structures boms specifications recipes documents change-requests collaborations products/new boms/new boms/BOM-1000 change-requests/ECR-1000 change-requests/new?productId=PRD-1000 product-structures/PSN-1003 recipes/RCP-1300 admin/users admin/users/new admin/roles admin/roles/new admin/roles/Viewer admin/audit; do
  check "web /ui/$page" 200 "$(status -b "$WEB" "$BASE/ui/$page")"
done
check "post needs csrf" 403 "$(status -b "$WEB" -X POST -d name=X "$BASE/ui/products/new")"
WEBVIEW=$(webLogin viewer "$DEMO_PW")
check "administration is protected" 403 "$(status -b "$WEBVIEW" "$BASE/ui/admin/roles")"
check "viewer has no create form" 403 "$(status -b "$WEBVIEW" "$BASE/ui/products/new")"

# Change control: approval revises the affected objects, implementation releases them
check "supplier cannot approve" 403 "$(put "$SUPPLIER" change-requests/ECR-1000 '{"status":"approved"}')"
check "manager approves" 200 "$(put "$MANAGER" change-requests/ECR-1000 '{"status":"approved"}')"
check "supplier cannot implement" 403 "$(put "$SUPPLIER" change-requests/ECR-1000 '{"status":"implemented"}')"
check "BOM opened for revision" "inReview/C" "$(curl -s -H "$(auth "$VIEWER")" "$API/boms/BOM-1000" | json 'd["status"] + "/" + d["revision"]')"
check "engineer changes the BOM" 200 "$(put "$ENGINEER" boms/BOM-1000 '{"description":"New brake set"}')"
check "engineer implements" 200 "$(put "$ENGINEER" change-requests/ECR-1000 '{"status":"implemented"}')"
check "BOM released again" released "$(curl -s -H "$(auth "$VIEWER")" "$API/boms/BOM-1000" | json 'd["status"]')"
check "implemented change sealed after close" 409 "$(put "$ENGINEER" change-requests/ECR-0990 '{"name":"changed"}')"

# IAM: users, roles, password policy
check "iam needs admin" 403 "$(status -H "$(auth "$ENGINEER")" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/users")"
check "iam built-in roles" True "$(curl -s -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/roles" | json 'len([r for r in d["resources"] if r["builtIn"]]) >= 6')"
check "custom role" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"name":"SupplierQuality","description":"Supplier quality","scopes":["Display","Collaborate"]}' "$BASE/api/v1/iam/roles")"
check "custom role cannot grant TenantAdmin" 400 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"name":"Sneaky","scopes":["TenantAdmin"]}' "$BASE/api/v1/iam/roles")"
check "built-in role read only" 409 "$(status -X PUT -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"scopes":["Display"]}' "$BASE/api/v1/iam/roles/Viewer")"
check "create user" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data "{\"username\":\"broker\",\"displayName\":\"Supplier Quality\",\"roles\":[\"SupplierQuality\"],\"password\":\"Brok-Pass-2026\"}" "$BASE/api/v1/iam/users")"
BROKER=$(token broker Brok-Pass-2026)
check "weak password rejected" 400 "$(status -X POST -H "$(auth "$BROKER")" "${JSON[@]}" --data '{"currentPassword":"Brok-Pass-2026","newPassword":"short"}' "$BASE/api/v1/auth/password")"
check "change password" 204 "$(status -X POST -H "$(auth "$BROKER")" "${JSON[@]}" --data '{"currentPassword":"Brok-Pass-2026","newPassword":"Brok-Pass-2027"}' "$BASE/api/v1/auth/password")"
check "login with new password" True "$([[ -n "$(token broker Brok-Pass-2027)" ]] && echo True || echo False)"
check "iam audit" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/metrics")"

# Multi-tenancy: isolation and tenant lifecycle
check "acme sees only its products" True "$(curl -s -H "$(auth "$ACME")" "$API/products" | json 'all(a["tenantId"] == "acme" for a in d["resources"]) and d["total"] >= 1')"
check "acme cannot read provider product" 404 "$(status -H "$(auth "$ACME")" "$API/products/PRD-1000")"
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
