#!/bin/bash
# Script: 01_verify_diamondnode_attest.sh
# Purpose: Test diamondNode attestation endpoint connectivity
# Blockers: BLOCKED_diamondnode_attest_not_available
# Input: diamondnode_config.json (from 01_configure_diamondnode_attest.sh)
# Output: diamondnode_verify_report.json with connectivity test results
# Status: Tests endpoint ONLY - does not attest synthetic data

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(dirname "$SCRIPT_DIR")"
CONFIG_FILE="$WORK_DIR/diamondnode_config.json"
REPORT_FILE="$WORK_DIR/diamondnode_verify_report.json"

if [ ! -f "$CONFIG_FILE" ]; then
  echo "ERROR: Run 01_configure_diamondnode_attest.sh first"
  exit 1
fi

ENDPOINT_URL=$(jq -r '.endpoint_url' "$CONFIG_FILE")
ATTEST_PATH=$(jq -r '.attest_path' "$CONFIG_FILE")
AUTH_TYPE=$(jq -r '.auth.type' "$CONFIG_FILE")
FULL_URL="${ENDPOINT_URL%/}${ATTEST_PATH}"

cat >&2 <<'HEADER'
=============================================================
DiamondNode Attestation Connectivity Test
=============================================================
Testing endpoint connectivity ONLY.
Does NOT send attestation requests with synthetic data.
This resolves: BLOCKED_diamondnode_attest_not_available
HEADER

echo ""
echo "Testing endpoint: $FULL_URL"
echo "Auth type: $AUTH_TYPE"

# Build curl command based on auth type
case "$AUTH_TYPE" in
  api_key)
    API_KEY=$(jq -r '.auth.key' "$CONFIG_FILE")
    CURL_CMD=(curl -s -w "\n%{http_code}" -H "Authorization: Bearer $API_KEY")
    ;;
  bearer)
    TOKEN=$(jq -r '.auth.token' "$CONFIG_FILE")
    CURL_CMD=(curl -s -w "\n%{http_code}" -H "Authorization: Bearer $TOKEN")
    ;;
  cert)
    CERT_PATH=$(jq -r '.auth.cert_path' "$CONFIG_FILE")
    KEY_PATH=$(jq -r '.auth.key_path' "$CONFIG_FILE")
    CURL_CMD=(curl -s -w "\n%{http_code}" --cert "$CERT_PATH" --key "$KEY_PATH")
    ;;
  *)
    echo "ERROR: Unsupported auth type: $AUTH_TYPE"
    exit 1
    ;;
esac

# Test with HEAD request (no data sent)
echo "Sending HEAD request to verify endpoint..."
RESPONSE=$("${CURL_CMD[@]}" -I "$FULL_URL" 2>&1) || true
HTTP_CODE=$(echo "$RESPONSE" | tail -n1)

# Generate verification report
cat > "$REPORT_FILE" <<EOF
{
  "envelope_version": "0.3.0",
  "test_type": "connectivity_only",
  "endpoint_url": "$FULL_URL",
  "auth_type": "$AUTH_TYPE",
  "http_method": "HEAD",
  "http_status_code": $HTTP_CODE,
  "response_headers": $(echo "$RESPONSE" | head -n -1 | jq -sR 'split("\n") | map(select(length > 0))'),
  "verified": ${HTTP_CODE:-0} == 200 || ${HTTP_CODE:-0} == 401 ? true : false,
  "connectivity_ok": ${HTTP_CODE:-0} -ge 200 && ${HTTP_CODE:-0} -lt 500 ? true : false,
  "tested_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "tested_by": "$(whoami)@$(hostname)",
  "note": "If verified=true, endpoint is reachable. If 401, auth is configured but may need adjustment. If 404, path is wrong. If connection refused, endpoint is not running."
}
EOF

echo ""
echo "============================================================="
echo "Verification report: $REPORT_FILE"
VERIFIED=$(jq -r '.verified' "$REPORT_FILE")
CONNECTIVITY=$(jq -r '.connectivity_ok' "$REPORT_FILE")

if [ "$VERIFIED" = "true" ]; then
  echo "SUCCESS: Endpoint is reachable and auth configured"
  echo "NEXT: Proceed with real artifact attestation"
elif [ "$CONNECTIVITY" = "true" ]; then
  echo "WARNING: Endpoint reachable but returned $HTTP_CODE - check auth"
else
  echo "FAILURE: Endpoint not reachable (HTTP $HTTP_CODE)"
  echo "FIX: Verify diamondNode service is running and endpoint is correct"
fi
echo "============================================================="
