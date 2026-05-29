#!/bin/bash
# Script: 01_configure_diamondnode_attest.sh
# Purpose: Configure diamondNode attestation endpoint credentials
# Blockers: BLOCKED_diamondnode_attest_not_available
# Output: diamondnode_config.json with verified endpoint/creds
# Status: REQUIRES YOUR CREDENTIALS - cannot be automated without access

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(dirname "$SCRIPT_DIR")"
OUTPUT_FILE="$WORK_DIR/diamondnode_config.json"

cat >&2 <<'HEADER'
=============================================================
DiamondNode Attestation Configuration
=============================================================
This script requires manual input of diamondNode credentials.
It does NOT automatically configure or test the endpoint.
You must provide:
  - diamondNode API endpoint URL
  - Authentication credentials (API key, token, or cert)
  - Vault attestation path (/api/vault/attest)

This resolves: BLOCKED_diamondnode_attest_not_available
HEADER

echo ""
echo "Enter diamondNode attestation endpoint URL (e.g., https://diamondnode.example.com):"
read -r ENDPOINT_URL

echo "Enter authentication method (api_key/token/cert):"
read -r AUTH_METHOD

case "$AUTH_METHOD" in
  api_key)
    echo "Enter API key:"
    read -r API_KEY
    AUTH_CONFIG="{\"type\": \"api_key\", \"key\": \"$API_KEY\"}"
    ;;
  token)
    echo "Enter bearer token:"
    read -r TOKEN
    AUTH_CONFIG="{\"type\": \"bearer\", \"token\": \"$TOKEN\"}"
    ;;
  cert)
    echo "Enter certificate path:"
    read -r CERT_PATH
    echo "Enter private key path:"
    read -r KEY_PATH
    AUTH_CONFIG="{\"type\": \"cert\", \"cert_path\": \"$CERT_PATH\", \"key_path\": \"$KEY_PATH\"}"
    ;;
  *)
    echo "ERROR: Invalid auth method. Use api_key, token, or cert."
    exit 1
    ;;
esac

# Generate config - does NOT test connectivity
cat > "$OUTPUT_FILE" <<EOF
{
  "envelope_version": "0.3.0",
  "endpoint_url": "$ENDPOINT_URL",
  "attest_path": "/api/vault/attest",
  "auth": $AUTH_CONFIG,
  "config_type": "manual_entry",
  "verified": false,
  "verification_note": "Connectivity not tested. Run 01_verify_diamondnode_attest.sh to verify.",
  "configured_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "configured_by": "$(whoami)@$(hostname)"
}
EOF

echo ""
echo "============================================================="
echo "Config written to: $OUTPUT_FILE"
echo "WARNING: Credentials stored in plaintext. Secure this file."
echo ""
echo "NEXT: Run 01_verify_diamondnode_attest.sh to test connectivity"
echo "============================================================="
