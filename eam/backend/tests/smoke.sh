#!/usr/bin/env bash
# HTTP smoke test against a freshly started service with demo data (it creates fixed data: run once per start).
#   EAM_ADMIN_PASSWORD=Admin12345x EAM_DEMO_PASSWORD=Demo12345xy ./build/uim-eam-platform-service &
#   BASE=http://localhost:8120 ADMIN_PW=Admin12345x DEMO_PW=Demo12345xy tests/smoke.sh
set -euo pipefail
BASE=${BASE:-http://localhost:8120}
ADMIN_PW=${ADMIN_PW:?set ADMIN_PW}
DEMO_PW=${DEMO_PW:?set DEMO_PW}
API="$BASE/api/v1/eam"
fail=0

check() { # name expected actual
  if [[ "$2" == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1 (expected $2, got $3)"; fail=1; fi
}
status() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
json() { python3 -c "import sys,json; d=json.load(sys.stdin); print(eval(sys.argv[1]))" "$1"; }
token() { # user password [tenant]
  curl -s -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' \
    --data "{\"username\":\"$1\",\"password\":\"$2\",\"tenant\":\"${3:-}\"}" | json 'd["access_token"]'
}
put() { # token path body → status
  status -X PUT -H "Authorization: Bearer $1" -H 'Content-Type: application/json' --data "$3" "$API/$2"
}
post() { # token path body → status
  status -X POST -H "Authorization: Bearer $1" -H 'Content-Type: application/json' --data "$3" "$API/$2"
}

check "health" 200 "$(status "$BASE/api/v1/health")"
check "metadata public" 200 "$(status "$API/\$metadata")"
check "openapi public" 200 "$(status "$BASE/api/v1/openapi.json")"
check "auth config" True "$(curl -s "$BASE/api/v1/auth/config" | json '"multiTenant" in d')"
check "frontend served" 200 "$(status "$BASE/index.html")"
check "web ui login page" 200 "$(status "$BASE/ui/login")"
check "orders need token" 401 "$(status "$API/maintenance-orders")"
check "malformed token" 401 "$(status -H 'Authorization: Bearer x' "$API/maintenance-orders")"
check "wrong password" 401 "$(status -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' --data '{"username":"admin","password":"nope"}')"

ADMIN=$(token admin "$ADMIN_PW")
TECH=$(token technician "$DEMO_PW")
PLANNER=$(token planner "$DEMO_PW")
SUPERVISOR=$(token supervisor "$DEMO_PW")
VIEWER=$(token viewer "$DEMO_PW")
JSON=(-H 'Content-Type: application/json')
auth() { echo "Authorization: Bearer $1"; }

# Session, profile, search, notifications, overview
check "me" 200 "$(status -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/me")"
check "me has tenant" True "$(curl -s -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/me" | json 'len(d["tenantId"]) > 0')"
check "profile" planner "$(curl -s -H "$(auth "$PLANNER")" "$BASE/api/v1/auth/profile" | json 'd["username"]')"
check "profile language patch" de "$(curl -s -X PATCH -H "$(auth "$PLANNER")" "${JSON[@]}" --data '{"language":"de"}' "$BASE/api/v1/auth/profile" | json 'd["language"]')"
check "profile keeps name" "Maintenance Planner" "$(curl -s -H "$(auth "$PLANNER")" "$BASE/api/v1/auth/profile" | json 'd["displayName"]')"
check "profile invalid email" 400 "$(status -X PUT -H "$(auth "$PLANNER")" "${JSON[@]}" --data '{"displayName":"P","email":"nope"}' "$BASE/api/v1/auth/profile")"
check "search" True "$(curl -s -H "$(auth "$VIEWER")" "$API/search?q=pump" | json 'd["total"] >= 2')"
check "search needs token" 401 "$(status "$API/search?q=pump")"
check "notifications" True "$(curl -s -H "$(auth "$VIEWER")" "$API/notifications" | json 'd["total"] > 0 and d["items"][0]["severity"] == "Error"')"
check "overview" True "$(curl -s -H "$(auth "$VIEWER")" "$API/overview" | json 'len(d["tiles"]) == 8 and "orders" in d and "plans" in d')"

# Lists and technical objects
check "list orders" 200 "$(status -H "$(auth "$VIEWER")" "$API/maintenance-orders?search=pump&orderby=plannedStartDate%20desc&\$top=10")"
check "filter by status" 1 "$(curl -s -H "$(auth "$VIEWER")" "$API/equipment?status=inMaintenance" | json 'd["total"]')"
check "filter by field" 3 "$(curl -s -H "$(auth "$VIEWER")" "$API/material-boms?equipmentId=EQ-P101" | json 'd["total"]')"
check "equipment history" True "$(curl -s -H "$(auth "$VIEWER")" "$API/equipment/EQ-P101/history" | json 'len(d["spareParts"]) == 3 and d["breakdowns"] == 1')"
check "viewer cannot create" 403 "$(post "$VIEWER" functional-locations '{"locationLabel":"SMOKE","name":"X"}')"
check "validation error" 400 "$(post "$PLANNER" equipment '{}')"
MSG=$(curl -s -X POST -H "$(auth "$PLANNER")" -H 'Accept-Language: de-DE' "${JSON[@]}" --data '{}' "$API/equipment" | json 'd["error"]["details"][0]["message"]')
check "german message" "Geben Sie einen Wert ein." "$MSG"
MSG=$(curl -s -H 'Accept-Language: fr-BE,en;q=0.5' "$API/equipment" | json 'd["error"]["message"]')
check "french message" "Veuillez vous connecter." "$MSG"
MSG=$(curl -s "$API/equipment?lang=ja" | json 'd["error"]["message"]')
check "japanese message" "サインインしてください。" "$MSG"
check "languages" "en,fr,de,ja" "$(curl -s "$BASE/api/v1/auth/config" | json '",".join(d["languages"])')"
check "body must be json" 415 "$(status -X POST -H "$(auth "$PLANNER")" -H 'Content-Type: text/plain' --data '{}' "$API/equipment")"
check "security headers" 4 "$(curl -s -D - -o /dev/null "$BASE/api/v1/health" | grep -ciE '^(x-content-type-options|x-frame-options|content-security-policy|permissions-policy):')"
check "bad json" 400 "$(status -X POST -H "$(auth "$PLANNER")" "${JSON[@]}" --data '{bad' "$API/functional-locations")"
check "create location" 201 "$(post "$PLANNER" functional-locations '{"locationLabel":"SMOKE","name":"Smoke area","parentLocationId":"FL-HH"}')"
check "duplicate location label" 409 "$(post "$PLANNER" functional-locations '{"locationLabel":"SMOKE","name":"Twin"}')"
check "planner cannot decommission" 403 "$(put "$PLANNER" equipment/EQ-FL01 '{"status":"decommissioned"}')"

# Corrective maintenance: notification → order → release → work → completion
check "notification already has order" 409 "$(post "$TECH" maintenance-notifications/MN-1001/order '{}')"
ORDER=$(curl -s -X POST -H "$(auth "$TECH")" "${JSON[@]}" --data '{"plannedHours":3}' "$API/maintenance-notifications/MN-1002/order")
MO=$(echo "$ORDER" | json 'd["id"]')
check "order from notification" WC-MECH "$(echo "$ORDER" | json 'd["workCenterId"]')"
check "cost estimate" 234 "$(echo "$ORDER" | json 'int(d["estimatedCost"])')"
check "notification in process" inProcess "$(curl -s -H "$(auth "$VIEWER")" "$API/maintenance-notifications/MN-1002" | json 'd["status"]')"
check "technician cannot release" 403 "$(put "$TECH" "maintenance-orders/$MO" '{"status":"released"}')"
check "release order" 200 "$(put "$SUPERVISOR" "maintenance-orders/$MO" '{"status":"released"}')"
check "start work" 200 "$(put "$TECH" "maintenance-orders/$MO" '{"status":"inProgress"}')"
check "equipment down" inMaintenance "$(curl -s -H "$(auth "$VIEWER")" "$API/equipment/EQ-P101" | json 'd["status"]')"
check "complete order" 200 "$(put "$TECH" "maintenance-orders/$MO" '{"status":"completed","actualHours":2.5}')"
check "equipment back" active "$(curl -s -H "$(auth "$VIEWER")" "$API/equipment/EQ-P101" | json 'd["status"]')"
check "notification completed" completed "$(curl -s -H "$(auth "$VIEWER")" "$API/maintenance-notifications/MN-1002" | json 'd["status"]')"
check "close order" 200 "$(put "$SUPERVISOR" "maintenance-orders/$MO" '{"status":"closed"}')"
check "closed order sealed" 409 "$(put "$SUPERVISOR" "maintenance-orders/$MO" '{"notes":"late"}')"

# Preventive maintenance
check "schedule counter-based plan" 409 "$(post "$PLANNER" maintenance-plans/MP-3004/schedule '{}')"
check "scheduling run" 200 "$(post "$PLANNER" maintenance-plans/schedule '{}')"
check "not found" 404 "$(status -H "$(auth "$VIEWER")" "$API/equipment/NOPE")"

# Administration, tenants and session
check "unknown api route" 404 "$(status "$BASE/api/v1/nothing")"
check "iam needs admin" 403 "$(status -H "$(auth "$PLANNER")" "$BASE/api/v1/iam/users")"
check "iam users" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/users")"
check "iam roles" 6 "$(curl -s -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/roles" | json 'len(d["resources"])')"
check "iam audit" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/audit")"
check "audit top is validated" 400 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/iam/audit?top=x")"

# Users: validation, role change and password change take effect on issued tokens
IAM="$BASE/api/v1/iam/users"
check "user name is validated" 400 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"username":"No Good","password":"Smoke1234567","roles":["Viewer"]}' "$IAM")"
USER_ID=$(curl -s -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"username":"smoke.user","password":"Worker1234567","language":"ja","roles":["Viewer"]}' "$IAM" | json 'd["id"]')
WORKER=$(token smoke.user Worker1234567)
check "viewer token cannot edit" 403 "$(post "$WORKER" functional-locations '{"locationLabel":"SMOKE2","name":"X"}')"
check "grant role" 200 "$(status -X PATCH -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"roles":["Technician"]}' "$IAM/$USER_ID")"
check "role applies at once" 201 "$(post "$WORKER" functional-locations '{"locationLabel":"SMOKE2","name":"X"}')"
WORKER2=$(curl -s -X POST -H "$(auth "$WORKER")" "${JSON[@]}" --data '{"currentPassword":"Worker1234567","newPassword":"Changed1234567"}' "$BASE/api/v1/auth/password" | json 'd["access_token"]')
check "password change ends old token" 401 "$(status -H "$(auth "$WORKER")" "$API/equipment")"
check "password change returns new token" 200 "$(status -H "$(auth "$WORKER2")" "$API/equipment")"

# Web UI: sign-in, user administration, CSRF, languages
JAR=$(mktemp); trap 'rm -f "$JAR"' EXIT
web() { curl -s -b "$JAR" -c "$JAR" "$@"; }
csrf() { grep -oE 'name="_csrf" value="[^"]+"' | head -1 | sed 's/.*value="//;s/"//'; }
TOKEN=$(web "$BASE/ui/login" | csrf)
check "web sign-in" 302 "$(web -o /dev/null -w '%{http_code}' --data-urlencode "_csrf=$TOKEN" --data-urlencode username=admin --data-urlencode "password=$ADMIN_PW" "$BASE/ui/login")"
TOKEN=$(web "$BASE/ui/admin/users/new" | csrf)
check "web create user without csrf" 403 "$(web -o /dev/null -w '%{http_code}' --data 'username=web.user' "$BASE/ui/admin/users/new")"
check "web create user" 302 "$(web -o /dev/null -w '%{http_code}' --data-urlencode "_csrf=$TOKEN" --data 'username=web.user&displayName=Web&language=fr&active=true&roles=Viewer&roles=Technician&password=Webuser12345&confirmPassword=Webuser12345' "$BASE/ui/admin/users/new")"
check "web roles saved" "Viewer,Technician" "$(curl -s -H "$(auth "$ADMIN")" "$IAM" | json '",".join([u for u in d["resources"] if u["username"]=="web.user"][0]["roles"])')"
check "web password mismatch" 400 "$(web -o /dev/null -w '%{http_code}' --data-urlencode "_csrf=$TOKEN" --data 'username=web.two&roles=Viewer&password=Webuser12345&confirmPassword=other' "$BASE/ui/admin/users/new")"
check "web audit log" 200 "$(web -o /dev/null -w '%{http_code}' "$BASE/ui/admin/audit?search=web.user")"
for l in en:Users fr:Utilisateurs de:Benutzer ja:ユーザー; do
  check "web users page ${l%%:*}" 1 "$(web "$BASE/ui/admin/users?lang=${l%%:*}" | grep -c "<h2 class=\"page-title\">${l#*:}</h2>")"
done
check "metrics" 200 "$(status -H "$(auth "$ADMIN")" "$BASE/api/v1/metrics")"
check "tenants need platform" 403 "$(status -H "$(auth "$SUPERVISOR")" "$BASE/api/v1/platform/tenants")"
check "onboard tenant" 201 "$(status -X POST -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"id":"smoke","name":"Smoke Ltd","adminUsername":"admin","adminPassword":"SmokeChief12345"}' "$BASE/api/v1/platform/tenants")"
check "ambiguous login" 401 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data '{"username":"admin","password":"SmokeChief12345"}')"
SMOKE=$(token admin SmokeChief12345 smoke)
check "tenant is isolated" 0 "$(curl -s -H "$(auth "$SMOKE")" "$API/equipment" | json 'd["total"]')"
check "tenant roles hide platform" 5 "$(curl -s -H "$(auth "$SMOKE")" "$BASE/api/v1/iam/roles" | json 'len(d["resources"])')"
check "suspend tenant" 200 "$(status -X PATCH -H "$(auth "$ADMIN")" "${JSON[@]}" --data '{"status":"suspended"}' "$BASE/api/v1/platform/tenants/smoke")"
check "suspended tenant blocked" 401 "$(status -H "$(auth "$SMOKE")" "$API/equipment")"
check "offboard tenant" 204 "$(status -X DELETE -H "$(auth "$ADMIN")" "$BASE/api/v1/platform/tenants/smoke")"
check "refresh" 200 "$(status -X POST -H "$(auth "$VIEWER")" "$BASE/api/v1/auth/refresh")"
check "old token revoked after refresh" 401 "$(status -H "$(auth "$VIEWER")" "$API/maintenance-orders")"
check "logout" 204 "$(status -X POST -H "$(auth "$TECH")" "$BASE/api/v1/auth/logout")"
check "revoked token" 401 "$(status -H "$(auth "$TECH")" "$API/maintenance-orders")"

# Last: blocks further sign-ins from this address
for _ in $(seq 1 30); do status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data '{"username":"ghost","password":"nope"}' >/dev/null; done
check "sign-in throttled" 429 "$(status -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data '{"username":"viewer","password":"nope"}')"
check "retry-after" 1 "$(curl -s -D - -o /dev/null -X POST "$BASE/api/v1/auth/login" "${JSON[@]}" --data '{"username":"viewer","password":"nope"}' | grep -ci '^retry-after:')"

exit $fail
