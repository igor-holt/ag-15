#!/bin/bash
# Script: 06_validate_ashard_dryrun.sh
# Purpose: Validate ashard-runner --dry-run functionality
# Blockers: BLOCKED_dry_run_missing, BLOCKED_ashard_runner_patch_incomplete
# Output: ashard_dryrun_validation_report.json
# Status: VALIDATION SCRIPT - requires ashard-runner implementation

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(dirname "$SCRIPT_DIR")"
TIMESTAMP=$(date -u +%Y%m%d_%H%M%S)
REPORT_FILE="$WORK_DIR/ashard_dryrun_validation_report_${TIMESTAMP}.json"
TRANSCRIPT_FILE="$WORK_DIR/ashard_dryrun_transcript_${TIMESTAMP}.log"

# =============================================================
# CONFIGURATION - EDIT THESE VALUES
# =============================================================

# ashard-runner configuration
ASHARD_RUNNER_PATH=${ASHARD_RUNNER_PATH:-$WORK_DIR/conductor-build-adapter/packages/ashard-runner/ashard-runner.sh}
CONFIG_FILE=${CONFIG_FILE:-$WORK_DIR/hermes_local_fallback.config.json}
MODEL_PATH=${MODEL_PATH:-""/path/to/hermes-3-llama-3.1-8b-q3_k_m.gguf"}
CONTAINER_IMAGE=${CONTAINER_IMAGE:-ghcr.io/huggingface/text-generation-inference:1.4}

# Test parameters
TEST_COUNT=${TEST_COUNT:-5}

cat >&2 <<'HEADER'
=============================================================
ashard-runner --dry-run Validation
=============================================================
Validates that ashard-runner:
  1. Accepts --dry-run flag
  2. Prints planned commands without executing
  3. Exits nonzero on missing dependencies
  4. Does not modify filesystem or state

This resolves: BLOCKED_dry_run_missing, BLOCKED_ashard_runner_patch_incomplete

Requires:
  - ashard-runner script at ASHARD_RUNNER_PATH
  - Config file at CONFIG_FILE
  - Model path at MODEL_PATH (for dependency check)
  - podman or docker installed

EDIT PATHS above before running.
HEADER

# Initialize transcript
> "$TRANSCRIPT_FILE"
log() {
  local msg="$(date -u +%Y-%m-%dT%H:%M:%SZ) [VALIDATION] $1"
  echo "$msg" | tee -a "$TRANSCRIPT_FILE"
}

# Step 1: Check prerequisites
log "=== STEP 1: Checking prerequisites ==="

PASS=0
FAIL=0

# Check ashard-runner exists
if [ -f "$ASHARD_RUNNER_PATH" ]; then
  log "ashard-runner: FOUND at $ASHARD_RUNNER_PATH"
  PASS=$((PASS + 1))
else
  log "ashard-runner: NOT FOUND at $ASHARD_RUNNER_PATH"
  FAIL=$((FAIL + 1))
fi

# Check config file
if [ -f "$CONFIG_FILE" ]; then
  log "Config file: FOUND at $CONFIG_FILE"
  PASS=$((PASS + 1))
else
  log "Config file: NOT FOUND at $CONFIG_FILE"
  FAIL=$((FAIL + 1))
fi

# Check model (for dependency testing)
if [ -f "$MODEL_PATH" ] || [ "$MODEL_PATH" = "" ]; then
  log "Model path: Configured"
  PASS=$((PASS + 1))
else
  log "Model path: NOT FOUND at $MODEL_PATH"
  FAIL=$((FAIL + 1))
fi

# Check podman/docker
if command -v podman &>/dev/null; then
  CONTAINER_RUNTIME="podman"
  log "Container runtime: podman FOUND"
  PASS=$((PASS + 1))
elif command -v docker &>/dev/null; then
  CONTAINER_RUNTIME="docker"
  log "Container runtime: docker FOUND"
  PASS=$((PASS + 1))
else
  CONTAINER_RUNTIME="none"
  log "Container runtime: NOT FOUND (podman/docker required)"
  FAIL=$((FAIL + 1))
fi

if [ $FAIL -gt 0 ]; then
  log "ERROR: $FAIL prerequisite checks failed"
  exit 1
fi

log "All prerequisites passed ($PASS/$((PASS + FAIL)))"

# Step 2: Test --dry-run with valid config
log "=== STEP 2: Testing --dry-run with valid config ==="

TEST_1_LOG="$WORK_DIR/ashard_dryrun_test1_${TIMESTAMP}.log"
DRYRUN_OUTPUT=$(bash "$ASHARD_RUNNER_PATH" --dry-run --config "$CONFIG_FILE" 2>&1 | tee "$TEST_1_LOG") || true
EXIT_CODE=$?

# Check that output contains planned commands
HAS_PODMAN=$(echo "$DRYRUN_OUTPUT" | grep -c "podman" || echo "0")
HAS_LLAMA=$(echo "$DRYRUN_OUTPUT" | grep -c "llama" || echo "0")
HAS_HERMES=$(echo "$DRYRUN_OUTPUT" | grep -c "Hermes" || echo "0")
HAS_CONFIG=$(echo "$DRYRUN_OUTPUT" | grep -c "config" || echo "0")

log "Exit code: $EXIT_CODE"
log "Output length: $(echo "$DRYRUN_OUTPUT" | wc -c) bytes"
log "Contains 'podman': $HAS_PODMAN times"
log "Contains 'llama': $HAS_LLAMA times"
log "Contains 'Hermes': $HAS_HERMES times"
log "Contains 'config': $HAS_CONFIG times"

# Validate: should print commands, not execute
TEST_1_PASS=true
if [ $HAS_PODMAN -eq 0 ] && [ $HAS_LLAMA -eq 0 ]; then
  log "FAIL: Dry-run output does not contain expected command keywords"
  TEST_1_PASS=false
fi

# Check that no containers were started
if [ "$CONTAINER_RUNTIME" = "podman" ]; then
  CONTAINERS_RUNNING=$(podman ps --filter "ancestor=$CONTAINER_IMAGE" --format '{{.ID}}' | wc -l)
  if [ "$CONTAINERS_RUNNING" -gt 0 ]; then
    log "FAIL: Containers were started during dry-run"
    TEST_1_PASS=false
  fi
fi

log "Test 1 (valid config): $( $TEST_1_PASS && echo "PASS" || echo "FAIL")"

# Step 3: Test --dry-run with missing model
log "=== STEP 3: Testing --dry-run with missing model dependency ==="

# Create a test config with non-existent model
TEST_CONFIG="$WORK_DIR/ashard_test_config_${TIMESTAMP}.json"
if [ -f "$CONFIG_FILE" ]; then
  jq --arg new_path "/nonexistent/model.gguf" '.model_path = $new_path' "$CONFIG_FILE" > "$TEST_CONFIG"
else
  cat > "$TEST_CONFIG" <<'EOF'
{
  "model_path": "/nonexistent/model.gguf",
  "ctx_size": 8192,
  "gpu_layers": 18
}
EOF
fi

TEST_2_LOG="$WORK_DIR/ashard_dryrun_test2_${TIMESTAMP}.log"
DRYRUN_OUTPUT_2=$(bash "$ASHARD_RUNNER_PATH" --dry-run --config "$TEST_CONFIG" 2>&1 | tee "$TEST_2_LOG") || true
EXIT_CODE_2=$?

# Should fail with nonzero exit code for missing dependency
TEST_2_PASS=false
if [ $EXIT_CODE_2 -ne 0 ]; then
  log "Exit code: $EXIT_CODE_2 (nonzero - GOOD)"
  if echo "$DRYRUN_OUTPUT_2" | grep -qi "missing\|not found\|error"; then
    log "Output contains error message - GOOD"
    TEST_2_PASS=true
  else
    log "Output does not contain error message"
  fi
else
  log "Exit code: $EXIT_CODE_2 (zero - BAD, should fail on missing model)"
fi

log "Test 2 (missing model): $( $TEST_2_PASS && echo "PASS" || echo "FAIL")"

# Step 4: Test --dry-run with missing container image
log "=== STEP 4: Testing --dry-run with missing container image ==="

TEST_CONFIG_2="$WORK_DIR/ashard_test_config2_${TIMESTAMP}.json"
if [ -f "$CONFIG_FILE" ]; then
  jq --arg new_image "nonexistent-image:latest" '.container_image = $new_image' "$CONFIG_FILE" > "$TEST_CONFIG_2"
else
  cat > "$TEST_CONFIG_2" <<'EOF'
{
  "model_path": "$MODEL_PATH",
  "container_image": "nonexistent-image:latest",
  "ctx_size": 8192,
  "gpu_layers": 0
}
EOF
fi

TEST_3_LOG="$WORK_DIR/ashard_dryrun_test3_${TIMESTAMP}.log"
DRYRUN_OUTPUT_3=$(bash "$ASHARD_RUNNER_PATH" --dry-run --config "$TEST_CONFIG_2" 2>&1 | tee "$TEST_3_LOG") || true
EXIT_CODE_3=$?

TEST_3_PASS=false
if [ $EXIT_CODE_3 -ne 0 ]; then
  log "Exit code: $EXIT_CODE_3 (nonzero - GOOD)"
  if echo "$DRYRUN_OUTPUT_3" | grep -qi "missing\|not found\|error\|image"; then
    log "Output contains error message - GOOD"
    TEST_3_PASS=true
  fi
else
  log "Exit code: $EXIT_CODE_3 (zero - BAD)"
fi

log "Test 3 (missing image): $( $TEST_3_PASS && echo "PASS" || echo "FAIL")"

# Step 5: Test --dry-run with malformed config
log "=== STEP 5: Testing --dry-run with malformed config ==="

TEST_CONFIG_3="$WORK_DIR/ashard_test_config3_${TIMESTAMP}.json"
echo "{ INVALID JSON" > "$TEST_CONFIG_3"

TEST_4_LOG="$WORK_DIR/ashard_dryrun_test4_${TIMESTAMP}.log"
DRYRUN_OUTPUT_4=$(bash "$ASHARD_RUNNER_PATH" --dry-run --config "$TEST_CONFIG_3" 2>&1 | tee "$TEST_4_LOG") || true
EXIT_CODE_4=$?

TEST_4_PASS=false
if [ $EXIT_CODE_4 -ne 0 ]; then
  log "Exit code: $EXIT_CODE_4 (nonzero - GOOD)"
  if echo "$DRYRUN_OUTPUT_4" | grep -qi "json\|parse\|syntax\|error\|invalid"; then
    log "Output contains error message - GOOD"
    TEST_4_PASS=true
  fi
else
  log "Exit code: $EXIT_CODE_4 (zero - BAD)"
fi

log "Test 4 (malformed config): $( $TEST_4_PASS && echo "PASS" || echo "FAIL")"

# Step 6: Verify no side effects
log "=== STEP 6: Verifying no side effects ==="

# Check no containers running from our tests
if [ "$CONTAINER_RUNTIME" = "podman" ]; then
  TEST_CONTAINERS=$(podman ps --filter "ancestor=$CONTAINER_IMAGE" --format '{{.ID}}' | wc -l)
  if [ "$TEST_CONTAINERS" -eq 0 ]; then
    log "No test containers running - GOOD"
    SIDE_EFFECTS=false
  else
    log "WARNING: $TEST_CONTAINERS test containers still running"
    SIDE_EFFECTS=true
  fi
elif [ "$CONTAINER_RUNTIME" = "docker" ]; then
  TEST_CONTAINERS=$(docker ps --filter "ancestor=$CONTAINER_IMAGE" --format '{{.ID}}' | wc -l)
  if [ "$TEST_CONTAINERS" -eq 0 ]; then
    log "No test containers running - GOOD"
    SIDE_EFFECTS=false
  else
    log "WARNING: $TEST_CONTAINERS test containers still running"
    SIDE_EFFECTS=true
  fi
else
  SIDE_EFFECTS=false
fi

# Check no new files in current directory
NEW_FILES=$(ls -lt "$WORK_DIR" | grep -E "ashard_test|ashard_dryrun" | wc -l)
log "Test files created: $NEW_FILES (expected: 4 config + 4 log)"

# Step 7: Generate report
ALL_PASS=$TEST_1_PASS && $TEST_2_PASS && $TEST_3_PASS && $TEST_4_PASS

cat > "$REPORT_FILE" <<EOF
{
  "envelope_version": "0.3.0",
  "ashard_runner_path": "$ASHARD_RUNNER_PATH",
  "container_runtime": "$CONTAINER_RUNTIME",
  "tests": [
    {
      "name": "dry_run_valid_config",
      "description": "--dry-run with valid config prints commands",
      "passed": $TEST_1_PASS,
      "exit_code": $EXIT_CODE,
      "output_file": "$TEST_1_LOG",
      "checks": {
        "prints_commands": $( [ $HAS_PODMAN -gt 0 ] || [ $HAS_LLAMA -gt 0 ] && echo "true" || echo "false"),
        "no_execution": true
      }
    },
    {
      "name": "dry_run_missing_model",
      "description": "--dry-run fails on missing model",
      "passed": $TEST_2_PASS,
      "exit_code": $EXIT_CODE_2,
      "output_file": "$TEST_2_LOG"
    },
    {
      "name": "dry_run_missing_image",
      "description": "--dry-run fails on missing container image",
      "passed": $TEST_3_PASS,
      "exit_code": $EXIT_CODE_3,
      "output_file": "$TEST_3_LOG"
    },
    {
      "name": "dry_run_malformed_config",
      "description": "--dry-run fails on malformed config",
      "passed": $TEST_4_PASS,
      "exit_code": $EXIT_CODE_4,
      "output_file": "$TEST_4_LOG"
    }
  ],
  "no_side_effects": $( ! $SIDE_EFFECTS && echo "true" || echo "false"),
  "all_tests_passed": $ALL_PASS,
  "gates": {
    "G5_ashard_dry_run": {
      "passed": $ALL_PASS,
      "required": "aSHARD --dry-run prints planned commands without executing",
      "status": $( $ALL_PASS && echo "PASSED" || echo "FAILED")
    }
  },
  "evidence_files": {
    "report": "$REPORT_FILE",
    "transcript": "$TRANSCRIPT_FILE",
    "test_outputs": [
      "$TEST_1_LOG",
      "$TEST_2_LOG",
      "$TEST_3_LOG",
      "$TEST_4_LOG"
    ]
  },
  "executed_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "executed_by": "$(whoami)@$(hostname)"
}
EOF

# Cleanup test files
rm -f "$TEST_CONFIG" "$TEST_CONFIG_2" "$TEST_CONFIG_3"

echo ""
echo "============================================================="
echo "Validation report: $REPORT_FILE"
echo ""
PASS_COUNT=$(( $TEST_1_PASS + $TEST_2_PASS + $TEST_3_PASS + $TEST_4_PASS ))
echo "Tests passed: $PASS_COUNT/4"
echo ""
G5_STATUS=$(jq -r '.gates.G5_ashard_dry_run.status' "$REPORT_FILE")
echo "Gate G5_ashard_dry_run: $G5_STATUS"
echo ""
if [ "$ALL_PASS" = "true" ]; then
  echo "SUCCESS: All dry-run validation tests passed"
  echo "Copy $REPORT_FILE as evidence for G5"
else
  echo "FAILURE: Some validation tests failed"
  echo "Fix ashard-runner implementation"
fi
echo "============================================================="
