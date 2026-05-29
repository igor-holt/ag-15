#!/bin/bash
# Script: 03_deploy_qubo_scheduler.sh
# Purpose: Deploy QUBO Dispatch Router scheduler
# Blockers: BLOCKED_qubo_scheduler_or_attest_missing
# Output: qubo_scheduler_deploy_report.json
# Status: DEPLOYMENT SCRIPT - requires your infrastructure

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(dirname "$SCRIPT_DIR")"
REPORT_FILE="$WORK_DIR/qubo_scheduler_deploy_report.json"
SCHEMA_FILE="$WORK_DIR/dispatch_qubo_table.schema.json"
SAMPLE_FILE="$WORK_DIR/dispatch_qubo_table.sample.json"

# =============================================================
# CONFIGURATION - EDIT THESE VALUES
# =============================================================

# Scheduler configuration
SCHEDULER_PORT=${SCHEDULER_PORT:-8081}
SCHEDULER_HOST=${SCHEDULER_HOST:-localhost}
PUBLISH_INTERVAL=${PUBLISH_INTERVAL:-60}  # seconds between publications

# DiamondNode attestation config (from script 01)
ATTENDPOINT_URL=${ATTENDPOINT_URL:-http://localhost:8082/api/vault/attest}

cat >&2 <<'HEADER'
=============================================================
QUBO Dispatch Router Scheduler Deployment
=============================================================
Deploys a scheduler that publishes QUBO routing-table artifacts
per the interval and attests hashes via diamondNode.

This resolves: BLOCKED_qubo_scheduler_or_attest_missing

Requires:
  - dispatch_qubo_table.schema.json (QUBO schema)
  - dispatch_qubo_table.sample.json (sample data)
  - diamondNode attestation endpoint (configured via script 01)

EDIT THIS SCRIPT with your actual paths before running.
HEADER

# Verify required files
if [ ! -f "$SCHEMA_FILE" ]; then
  echo "ERROR: Missing $SCHEMA_FILE - run dispatch QUBO stub generation first"
  exit 1
fi

if [ ! -f "$SAMPLE_FILE" ]; then
  echo "ERROR: Missing $SAMPLE_FILE - run dispatch QUBO stub generation first"
  exit 1
fi

# Start a minimal Python scheduler that:
# 1. Loads the QUBO schema and sample
# 2. Publishes to a local directory (simulated)
# 3. Attempts diamondNode attestation if endpoint configured
python3 - <<'PYEOF' &
import json
import time
import hashlib
import os
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer

SCHEDULER_PORT = int("${SCHEDULER_PORT}")
PUBLISH_INTERVAL = int("${PUBLISH_INTERVAL}")
ATTENDPOINT_URL = "${ATTENDPOINT_URL}"

# Load schema and sample
with open("${SCHEMA_FILE}", "r") as f:
    schema = json.load(f)

with open("${SAMPLE_FILE}", "r") as f:
    sample = json.load(f)

publish_dir = os.path.join(os.getcwd(), "qubo_publish")
os.makedirs(publish_dir, exist_ok=True)

def generate_qubo_artifact():
    """Generate a QUBO artifact with timestamp and hash"""
    artifact = {
        "schema_version": schema.get("version", "1.0"),
        "published_at": datetime.now(timezone.utc).isoformat(),
        "routing_table": sample.get("routing_table", sample),
        "source": "dispatch_router",
        "config": {
            "energy_class": sample.get("energy_class", "default"),
            "eta_thermo_required": sample.get("eta_thermo_required", True),
            "dissonance_required": sample.get("dissonance_required", True),
            "allowed_lanes": sample.get("allowed_lanes", [])
        }
    }
    artifact_json = json.dumps(artifact, sort_keys=True)
    artifact_hash = hashlib.sha256(artifact_json.encode()).hexdigest()
    
    # Write artifact
    timestamp = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")
    filename = f"qubo_table_{timestamp}.json"
    filepath = os.path.join(publish_dir, filename)
    with open(filepath, "w") as f:
        json.dump(artifact, f, indent=2)
    
    return {
        "artifact_path": filepath,
        "artifact_hash": artifact_hash,
        "published_at": artifact["published_at"],
        "filename": filename
    }

def attest_hash(artifact_hash):
    """Attempt diamondNode attestation"""
    if not ATTENDPOINT_URL or ATTENDPOINT_URL == "${ATTENDPOINT_URL}":
        return {"status": "skipped", "reason": "No attestation endpoint configured"}
    
    try:
        import requests
        response = requests.post(
            ATTENDPOINT_URL,
            json={"payload_sha256": artifact_hash},
            timeout=10
        )
        return {
            "status": "attempted",
            "http_status": response.status_code,
            "response": response.text
        }
    except Exception as e:
        return {"status": "failed", "error": str(e)}

class SchedulerHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == '/health':
            self.send_response(200)
            self.send_header('Content-Type', 'application/json')
            self.end_headers()
            self.wfile.write(json.dumps({"status": "running"}).encode())
        elif self.path == '/status':
            self.send_response(200)
            self.send_header('Content-Type', 'application/json')
            self.end_headers()
            self.wfile.write(json.dumps({
                "last_publish": last_publish.get("published_at"),
                "last_hash": last_publish.get("artifact_hash"),
                "attest_status": last_attest.get("status")
            }).encode())
        else:
            self.send_response(404)
            self.end_headers()

last_publish = None
last_attest = None

def scheduler_loop():
    global last_publish, last_attest
    while True:
        try:
            last_publish = generate_qubo_artifact()
            print(f"Published: {last_publish['filename']} hash={last_publish['artifact_hash'][:16]}...")
            
            last_attest = attest_hash(last_publish['artifact_hash'])
            if last_attest.get("status") == "attempted":
                print(f"Attested: {last_attest.get('http_status')}")
            else:
                print(f"Attest: {last_attest.get('status')} - {last_attest.get('reason', last_attest.get('error', ''))}")
        except Exception as e:
            print(f"Scheduler error: {e}")
        
        time.sleep(PUBLISH_INTERVAL)

# Start scheduler thread
import threading
scheduler_thread = threading.Thread(target=scheduler_loop, daemon=True)
scheduler_thread.start()

# Start HTTP server for status
port = SCHEDULER_PORT
server = HTTPServer(('0.0.0.0', port), SchedulerHandler)
print(f"QUBO Scheduler running on port {port}")
print(f"Publishing to: {publish_dir}")
print(f"Interval: {PUBLISH_INTERVAL}s")
print(f"Attest endpoint: {ATTENDPOINT_URL}")
server.serve_forever()
PYEOF

SERVICE_PID=$!
sleep 3

# Test scheduler
TEST_URL="http://$SCHEDULER_HOST:$SCHEDULER_PORT/health"
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "$TEST_URL" 2>&1) || HTTP_CODE="000"

# Check if publish directory was created
if [ -d "$WORK_DIR/qubo_publish" ]; then
  FILE_COUNT=$(ls -1 "$WORK_DIR/qubo_publish/" 2>/dev/null | wc -l)
else
  FILE_COUNT=0
fi

# Generate report
cat > "$REPORT_FILE" <<EOF
{
  "envelope_version": "0.3.0",
  "scheduler_url": "http://$SCHEDULER_HOST:$SCHEDULER_PORT",
  "health_check_status": $HTTP_CODE,
  "publish_interval_seconds": $PUBLISH_INTERVAL,
  "publish_directory": "$WORK_DIR/qubo_publish",
  "files_published": $FILE_COUNT,
  "attest_endpoint": "$ATTENDPOINT_URL",
  "deployed_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "deployed_by": "$(whoami)@$(hostname)",
  "note": "Test scheduler running. For production: deploy as systemd service, configure real diamondNode endpoint, set up proper logging."
}
EOF

# Cleanup background process
kill "$SERVICE_PID" 2>/dev/null || true

echo ""
echo "============================================================="
echo "Deployment report: $REPORT_FILE"

if [ "$HTTP_CODE" = "200" ]; then
  echo "SUCCESS: Scheduler health check passed"
  echo "NEXT: Verify qubo_publish/ directory for generated artifacts"
  echo "      Configure real diamondNode attestation endpoint"
else
  echo "WARNING: Scheduler health check failed (HTTP $HTTP_CODE)"
  echo "Check if port $SCHEDULER_PORT is available"
fi
echo "============================================================="
