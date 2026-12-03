#!/usr/bin/env bash
# HTTP smoke test of a running service with demo data (delegates to backend/tests/smoke.sh).
#   (cd backend && EWM_ADMIN_PASSWORD=Admin12345x EWM_DEMO_PASSWORD=Demo12345xy ./build/uim-ewm-platform-service) &
#   BASE=http://localhost:8132 ADMIN_PW=Admin12345x DEMO_PW=Demo12345xy examples/smoke-test.sh
set -euo pipefail
exec bash "$(dirname "$0")/../backend/tests/smoke.sh" "$@"
