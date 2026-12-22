#!/usr/bin/env bash
# HTTP smoke test against a freshly started service with demo data and the demo tenant (it creates fixed data:
# run once per start).
#   GTT_STORAGE=memory GTT_DEMO_TENANT=true GTT_ADMIN_PASSWORD=Admin-Pass-2026 GTT_DEMO_PASSWORD=Demo-Pass-2026 \
#     ./build/uim-gtt-platform-service &
#   BASE=http://localhost:8115 ADMIN_PW=Admin-Pass-2026 DEMO_PW=Demo-Pass-2026 tests/smoke.sh
set -euo pipefail
BASE=${BASE:-http://localhost:8115}
ADMIN_PW=${ADMIN_PW:?set ADMIN_PW}
DEMO_PW=${DEMO_PW:?set DEMO_PW}
API="$BASE/api/v1/gtt"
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
check "shipments need token" 401 "$(status "$API/shipments")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/shipments")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data '{"username":"admin","password":"nope"}')"
check "unknown tenant" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data "{\"tenant\":\"nope\",\"username\":\"admin\",\"password\":\"$ADMIN_PW\"}")"

ADMIN=$(token admin "$ADMIN_PW")
CARRIER=$(token carrier "$DEMO_PW")
SPECIALIST=$(token specialist "$DEMO_PW")
DESIGNER=$(token designer "$DEMO_PW")
MANAGER=$(token manager "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
ACME=$(token specialist "$DEMO_PW" acme)
ACME_ADMIN=$(token admin "$DEMO_PW" acme)

# Session, profile, search, notifications, launchpad
check "me" viewer "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/me" | json 'd["username"]')"
check "tenant" default "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/tenant" | json 'd["id"]')"
check "profile language patch" de "$(curl -s -X PATCH -H "$(auth "$SPECIALIST")" "${JSON[@]}" --data '{"language":"de"}' "$BASE/api/v1/auth/profile" | json 'd["language"]')"
check "profile invalid email" 400 "$(status -X PUT -H "$(auth "$SPECIALIST")" "${JSON[@]}" --data '{"displayName":"A","email":"nope"}' "$BASE/api/v1/auth/profile")"
check "search" True "$(curl -s -H "$(auth "$VIEWER")" "$API/search?q=pumps" | json 'd["total"] >= 3')"
check "search needs token" 401 "$(status "$API/search?q=pumps")"
check "notifications" True "$(curl -s -H "$(auth "$SPECIALIST")" "$API/notifications" | json 'd["attentionTotal"] > 0 and "items" in d and "unread" in d')"
check "overview" True "$(curl -s -H "$(auth "$VIEWER")" "$API/overview" | json 'len(d["arrivals"]) > 0 and d["metrics"]["activeShipments"] > 0')"

# Lists, filters, authorization
check "list shipments" 200 "$(status -H "$(auth "$VIEWER")" "$API/shipments?search=pumps&orderby=plannedArrival%20desc&\$top=10")"
check "filter by field" True "$(curl -s -H "$(auth "$VIEWER")" "$API/shipments?transportMode=air" | json 'd["total"] >= 1 and all(x["transportMode"] == "air" for x in d["resources"])')"
check "filter overdue" True "$(curl -s -H "$(auth "$VIEWER")" "$API/shipments?overdue=true" | json 'd["total"] >= 1 and all(x["overdue"] for x in d["resources"])')"
check "viewer cannot create" 403 "$(status -X POST -H "$(auth "$VIEWER")" "${JSON[@]}" --data '{"name":"X","carrierName":"X"}' "$API/shipments")"
check "validation error" 400 "$(status -X POST -H "$(auth "$SPECIALIST")" "${JSON[@]}" --data '{}' "$API/shipments")"
MSG=$(curl -s -X POST -H "$(auth "$SPECIALIST")" -H 'Accept-Language: de-DE' "${JSON[@]}" --data '{}' "$API/shipments" | json 'd["error"]["details"][0]["message"]')
check "german validation message" "Geben Sie einen Wert ein." "$MSG"
check "designer cannot activate a model" 403 "$(put "$DESIGNER" tracking-models/MOD-COLD '{"status":"active"}')"
check "manager activates it" 200 "$(put "$MANAGER" tracking-models/MOD-COLD '{"status":"active"}')"
check "used location is kept" 409 "$(status -X DELETE -H "$(auth "$SPECIALIST")" "$API/locations/LOC-MUC")"

# File storage: a carrier attaches a proof of delivery
UPLOAD=$(mktemp) && printf 'signed by Smith' > "$UPLOAD"
FILE=$(curl -s -H "$(auth "$CARRIER")" -F "file=@$UPLOAD;filename=pod.txt;type=text/html" -F entitySet=shipments -F entityId=SHP-1001 "$BASE/api/v1/files" | json 'd["id"]')
check "viewer cannot upload" 403 "$(status -H "$(auth "$VIEWER")" -F "file=@$UPLOAD" "$BASE/api/v1/files")"
check "attachment listed" pod.txt "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/files?entitySet=shipments&entityId=SHP-1001" | json 'd["resources"][0]["name"]')"
check "download" "signed by Smith" "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/files/$FILE/content")"
check "never shown inline" True "$(curl -s -D - -o /dev/null -H "$(auth "$VIEWER")" "$BASE/api/v1/files/$FILE/content" | grep -qi '^content-disposition: attachment' && echo True || echo False)"
check "file of another user" 403 "$(status -X DELETE -H "$(auth "$SPECIALIST")" "$BASE/api/v1/files/$FILE")"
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
check "web ui English" True "$(curl -s -b "$WEB" "$BASE/ui/shipments?lang=en" | has 'lang="en"')"
check "web ui German" True "$(curl -s -b "$WEB" "$BASE/ui/shipments?lang=de" | has 'Transporte')"
PAGE=$(curl -s -b "$WEB" "$BASE/ui/shipments/SHP-1001")
check "left sidebar" True "$(has 'data-gtt-toggle="left"' <<<"$PAGE")"
check "right sidebar" True "$(has 'id="gtt-sidebar-right"' <<<"$PAGE")"
for page in "" search?q=pumps notifications profile settings help files deliveries purchase-orders sales-orders tracking-events tracked-processes locations tracking-models shipments/new tracking-events/new tracked-processes/PRC-501 admin/users admin/users/new admin/roles admin/roles/new admin/roles/Viewer admin/audit; do
  check "web /ui/$page" 200 "$(status -b "$WEB" "$BASE/ui/$page")"
done
check "post needs csrf" 403 "$(status -b "$WEB" -X POST -d name=X "$BASE/ui/shipments/new")"
WEBVIEW=$(webLogin viewer "$DEMO_PW")
check "administration is protected" 403 "$(status -b "$WEBVIEW" "$BASE/ui/admin/roles")"
check "viewer has no create form" 403 "$(status -b "$WEBVIEW" "$BASE/ui/shipments/new")"

# Correlation: an event by document number moves shipment, delivery and process
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
RES=$(post "$CARRIER" "$API/ingest" "[{\"eventType\":\"arrival\",\"trackedObjectId\":\"FR-2026-1001\",\"locationId\":\"LOC-PAR\",\"eventTimestamp\":\"$NOW\"},{\"eventType\":\"arrival\"}]")
check "ingest accepted / rejected" "1/1" "$(echo "$RES" | json 'str(d["accepted"]) + "/" + str(d["rejected"])')"
check "shipment delivered" delivered "$(curl -s -H "$(auth "$VIEWER")" "$API/shipments/SHP-1001" | json 'd["status"]')"
check "process progress" 66 "$(curl -s -H "$(auth "$VIEWER")" "$API/tracked-processes/PRC-501" | json 'd["completionPercent"]')"
check "timeline" True "$(curl -s -H "$(auth "$VIEWER")" "$API/shipments/SHP-1001/timeline" | json 'd["entries"][0]["eventType"] == "arrival" and len(d["expected"]) == 3')"
check "viewer cannot ingest" 403 "$(status -X POST -H "$(auth "$VIEWER")" "${JSON[@]}" --data '{"trackedObjectId":"SHP-1001"}' "$API/ingest")"
check "carrier cannot maintain" 403 "$(put "$CARRIER" shipments/SHP-1001 '{"name":"X"}')"
check "event is evidence" 409 "$(put "$MANAGER" tracking-events/EVT-0001 '{"eventType":"arrival"}')"

# An event for an unknown shipment waits for the document
LOST=$(curl -s -H "$(auth "$VIEWER")" "$API/tracking-events?status=error" | json 'd["resources"][0]["id"]')
check "reprocess needs Edit" 403 "$(status -X POST -H "$(auth "$CARRIER")" "$API/tracking-events/$LOST/reprocess")"
check "reprocess" 200 "$(status -X POST -H "$(auth "$SPECIALIST")" "$API/tracking-events/$LOST/reprocess")"
check "create the shipment" 201 "$(status -X POST -H "$(auth "$SPECIALIST")" "${JSON[@]}" --data '{"id":"SHP-1099","shipmentNumber":"FR-2026-1099","name":"Late master data","carrierName":"Alpine Logistics"}' "$API/shipments")"
check "event matched" processed "$(curl -s -H "$(auth "$VIEWER")" "$API/tracking-events/$LOST" | json 'd["status"]')"
check "specialist cannot cancel" 403 "$(put "$SPECIALIST" shipments/SHP-1006 '{"status":"cancelled"}')"
check "manager cancels" 200 "$(put "$MANAGER" shipments/SHP-1006 '{"status":"cancelled"}')"
check "cancelled shipment sealed" 409 "$(put "$MANAGER" shipments/SHP-1006 '{"name":"changed"}')"

# IAM: users, roles, password policy
check "iam needs admin" 403 "$(status -H "$(auth "$SPECIALIST")" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/users")"
check "iam built-in roles" True "$(curl -s -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/roles" | json 'len([r for r in d["resources"] if r["builtIn"]]) >= 6')"
check "custom role" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"name":"CustomsBroker","description":"Customs broker","scopes":["Display","Report"]}' "$BASE/api/v1/iam/roles")"
check "custom role cannot grant TenantAdmin" 400 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"name":"Sneaky","scopes":["TenantAdmin"]}' "$BASE/api/v1/iam/roles")"
check "built-in role read only" 409 "$(status -X PUT -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"scopes":["Display"]}' "$BASE/api/v1/iam/roles/Viewer")"
check "create user" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data "{\"username\":\"broker\",\"displayName\":\"Broker\",\"roles\":[\"CustomsBroker\"],\"password\":\"Brok-Pass-2026\"}" "$BASE/api/v1/iam/users")"
BROKER=$(token broker Brok-Pass-2026)
check "weak password rejected" 400 "$(status -X POST -H "$(auth "$BROKER")" "${JSON[@]}" --data '{"currentPassword":"Brok-Pass-2026","newPassword":"short"}' "$BASE/api/v1/auth/password")"
check "change password" 204 "$(status -X POST -H "$(auth "$BROKER")" "${JSON[@]}" --data '{"currentPassword":"Brok-Pass-2026","newPassword":"Brok-Pass-2027"}' "$BASE/api/v1/auth/password")"
check "login with new password" True "$([[ -n "$(token broker Brok-Pass-2027)" ]] && echo True || echo False)"
check "iam audit" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/audit")"
check "metrics" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/metrics")"

# Multi-tenancy: isolation and tenant lifecycle
check "acme sees only its shipments" True "$(curl -s -H "$(auth "$ACME")" "$API/shipments" | json 'all(a["tenantId"] == "acme" for a in d["resources"]) and d["total"] >= 1')"
check "acme cannot read provider shipment" 404 "$(status -H "$(auth "$ACME")" "$API/shipments/SHP-1002")"
check "same key, own object" ACME-1 "$(curl -s -H "$(auth "$ACME")" "$API/shipments/SHP-1001" | json 'd["shipmentNumber"]')"
check "acme admin sees own users" True "$(curl -s -H "$(auth "$ACME_ADMIN")" "$BASE/api/v1/iam/users" | json 'all(u["username"] != "manager" for u in d["resources"])')"
check "tenants need operator" 403 "$(status -H "$(auth "$ACME_ADMIN")" "$BASE/api/v1/platform/tenants")"
check "onboard tenant" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"id":"smoke","name":"Smoke Logistics","adminPassword":"Smoke-Pass-2026"}' "$BASE/api/v1/platform/tenants")"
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
