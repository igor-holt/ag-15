#!/bin/bash
# Script: 04_run_benchmark.sh
# Purpose: Execute Hermes-3-Llama-3.1-8B Q3_K_M benchmarks
# Blockers: BLOCKED_no_benchmark_log, BLOCKED_no_latency_log
# Output: benchmark_report_*.json with real measurements
# Status: BENCHMARK SCRIPT - requires model files and GPU

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(dirname "$SCRIPT_DIR")"

# =============================================================
# CONFIGURATION - EDIT THESE VALUES
# =============================================================

# Model path - REQUIRED
MODEL_PATH=${MODEL_PATH:-""/path/to/hermes-3-llama-3.1-8b-q3_k_m.gguf"}

# Hardware config
CTX_SIZE=${CTX_SIZE:-8192}
GPU_LAYERS=${GPU_LAYERS:-18}
THREADS=${THREADS:-$(nproc)}

# Benchmark parameters
PROMPT_FILE=${PROMPT_FILE:-$SCRIPT_DIR/benchmark_prompts.txt}
WARMUP_RUNS=${WARMUP_RUNS:-3}
BENCHMARK_RUNS=${BENCHMARK_RUNS:-10}
MAX_TOKENS=${MAX_TOKENS:-128}

cat >&2 <<'HEADER'
=============================================================
Hermes-3-Llama-3.1-8B Q3_K_M Benchmark
=============================================================
Runs decode speed and first-token latency benchmarks.

Gates addressed:
  G1_decode_tok_s: tok/s >= 6
  G2_first_token_latency: p95 first-token <= 1.5s at 512-token prompt

Requires:
  - llama.cpp installed
  - Hermes-3-Llama-3.1-8B Q3_K_M model at MODEL_PATH
  - CUDA drivers (for GPU layers)
  - benchmark_prompts.txt with test prompts

This resolves: BLOCKED_no_benchmark_log, BLOCKED_no_latency_log

EDIT MODEL_PATH and other settings before running.
HEADER

# Verify model exists
if [ ! -f "$MODEL_PATH" ]; then
  echo "ERROR: Model not found at $MODEL_PATH"
  echo "Set MODEL_PATH environment variable"
  echo "Download: Hermes-3-Llama-3.1-8B Q3_K_M from official sources"
  exit 1
fi

# Create prompts file if it doesn't exist
if [ ! -f "$PROMPT_FILE" ]; then
  cat > "$PROMPT_FILE" <<'EOF'
Write a comprehensive summary of the industrial revolution and its impact on modern society.
Explain the theory of general relativity in simple terms.
Analyze the causes and consequences of World War II.
Describe the process of photosynthesis in detail.
Compare and contrast the political systems of democracy and authoritarianism.
EOF
  echo "Created default prompts file: $PROMPT_FILE"
fi

MODEL_HASH=$(sha256sum "$MODEL_PATH" | awk '{print $1}')
MODEL_BASENAME=$(basename "$MODEL_PATH")
TIMESTAMP=$(date -u +%Y%m%d_%H%M%S)
REPORT_FILE="$WORK_DIR/benchmark_report_${TIMESTAMP}.json"
RAW_LOG="$WORK_DIR/benchmark_raw_${TIMESTAMP}.log"

# Detect GPU
HAS_CUDA=false
if command -v nvidia-smi &>/dev/null; then
  GPU_MODEL=$(nvidia-smi --query-gpu=gpu_name --format=csv,noheader 2>/dev/null | head -1)
  GPU_MEM=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,units=MB 2>/dev/null | head -1)
  HAS_CUDA=true
  echo "Detected GPU: $GPU_MODEL ($GPU_MEM MB)"
else
  GPU_MODEL="none"
  GPU_MEM="0"
  echo "No CUDA GPU detected - will use CPU only"
  GPU_LAYERS=0
fi

# Check llama.cpp
if ! command -v llama-bench &>/dev/null && ! command -v llama-cli &>/dev/null; then
  echo "WARNING: llama.cpp not found in PATH"
  echo "Install: https://github.com/ggerganov/llama.cpp"
  exit 1
fi

# Check if we can use GPU layers
TEST_GPU_LAYERS=$GPU_LAYERS
if [ "$HAS_CUDA" = "true" ]; then
  echo "Testing GPU with $TEST_GPU_LAYERS layers..."
  # Try a quick load test
  timeout 30 llama-cli \
    --model "$MODEL_PATH" \
    --n-gpu-layers $TEST_GPU_LAYERS \
    --ctx-size 512 \
    --threads 1 \
    --prompt "Test" \
    --tokens 1 \
    --log-disabled 2>&1 | head -5 || {
    echo "WARNING: GPU layers $TEST_GPU_LAYERS may be too high for your GPU"
    echo "Trying with lower layers..."
    for layers in $(seq $((TEST_GPU_LAYERS-1)) -1 1); do
      timeout 10 llama-cli --model "$MODEL_PATH" --n-gpu-layers $layers --ctx-size 512 --threads 1 --prompt "Test" --tokens 1 --log-disabled 2>&1 | head -1 && {
        TEST_GPU_LAYERS=$layers
        echo "Adjusted GPU layers to: $TEST_GPU_LAYERS"
        break
      } || true
    done
  }
  
  if [ "$TEST_GPU_LAYERS" -eq 0 ]; then
    echo "GPU acceleration not usable - falling back to CPU"
  fi
fi

ACTUAL_GPU_LAYERS=$TEST_GPU_LAYERS
ACTUAL_CTX=$CTX_SIZE

if [ "$ACTUAL_GPU_LAYERS" -gt 0 ]; then
  LLAMA_CMD="llama-cli --model \"$MODEL_PATH\" --n-gpu-layers $ACTUAL_GPU_LAYERS --ctx-size $ACTUAL_CTX --threads $THREADS"
  ACCEL="GPU ($GPU_MODEL, $ACTUAL_GPU_LAYERS layers)"
else
  LLAMA_CMD="llama-cli --model \"$MODEL_PATH\" --ctx-size $ACTUAL_CTX --threads $THREADS"
  ACCEL="CPU only"
fi

echo ""
echo "Running benchmarks with: $ACCEL"
echo "Model: $MODEL_BASENAME"
echo "Context: $ACTUAL_CTX"
echo "Threads: $THREADS"
echo ""

# Warmup runs
echo "Running $WARMUP_RUNS warmup runs..."
for i in $(seq 1 $WARMUP_RUNS); do
  echo -n "."
  $LLAMA_CMD --prompt "Test" --tokens 8 --log-disabled 2>&1 | grep -v "llama_print_timings" || true
done
echo " Warmup complete"

# Benchmark function
run_benchmark() {
  local prompt="$1"
  local tokens=$2
  local output_file="$3"
  
  echo "Running benchmark: ${prompt:0:50}... (tokens=$tokens)"
  
  # Use llama-cli with timing output
  $LLAMA_CMD \
    --prompt "$prompt" \
    --tokens $tokens \
    --log-disabled \
    2>&1 | tee -a "$output_file" | grep -E "(prompt|token|total|load)" || true
}

echo ""
echo "Running $BENCHMARK_RUNS benchmark runs..."
echo "Logging to: $RAW_LOG"

# Initialize raw log
> "$RAW_LOG"

# Run benchmarks with different prompt lengths
PROMPT_512=$(head -c 512 "$PROMPT_FILE" | tr -d '\n')
PROMPT_1024=$(head -c 1024 "$PROMPT_FILE" | tr -d '\n')

for i in $(seq 1 $BENCHMARK_RUNS); do
  echo "--- Run $i/$BENCHMARK_RUNS ---" >> "$RAW_LOG"
  run_benchmark "$PROMPT_512" $MAX_TOKENS "$RAW_LOG"
done

# Calculate tok/s from log
# Look for "prompt eval time" and "tokens generated" lines
TOTAL_TOKENS=0
TOTAL_PROMPT_TIME=0
TOTAL_GEN_TIME=0
FIRST_TOKEN_TIMES=()

while IFS= read -r line; do
  if echo "$line" | grep -q "prompt eval time"; then
    time_ms=$(echo "$line" | grep -oP '\d+\.\d+(?=ms)' || echo "0")
    tokens=$(echo "$line" | grep -oP '\d+(?= tokens)' || echo "0")
    TOTAL_PROMPT_TIME=$(echo "$TOTAL_PROMPT_TIME + $time_ms" | bc -l)
    TOTAL_TOKENS=$(echo "$TOTAL_TOKENS + $tokens" | bc -l)
  fi
  
  if echo "$line" | grep -q "generated.* tokens"; then
    time_ms=$(echo "$line" | grep -oP '\d+\.\d+(?=ms)' | head -1 || echo "0")
    tokens=$(echo "$line" | grep -oP '\d+(?= tokens)' | head -1 || echo "0")
    if [ "$tokens" -gt 0 ]; then
      TOTAL_GEN_TIME=$(echo "$TOTAL_GEN_TIME + $time_ms" | bc -l)
    fi
    
    # Extract first token time (first number after "tokens")
    if echo "$line" | grep -q "first token"; then
      first_time=$(echo "$line" | grep -oP '\d+\.\d+(?=ms, first token)' || echo "0")
      FIRST_TOKEN_TIMES+=("$first_time")
    fi
  fi
done < "$RAW_LOG"

# Calculate averages
if [ "$TOTAL_TOKENS" -gt 0 ] && [ "$TOTAL_GEN_TIME" != "0" ]; then
  AVG_TOKS_PER_SEC=$(echo "scale=2; ($TOTAL_TOKENS * 1000) / $TOTAL_GEN_TIME" | bc -l)
else
  AVG_TOKS_PER_SEC=0
fi

# Calculate p95 first token latency
if [ ${#FIRST_TOKEN_TIMES[@]} -gt 0 ]; then
  SORTED_TIMES=($(printf '%s\n' "${FIRST_TOKEN_TIMES[@]}" | sort -n))
  IDX=$(( ${#SORTED_TIMES[@]} * 95 / 100 ))
  P95_FIRST_TOKEN=$(printf '%s\n' "${SORTED_TIMES[@]}" | sed -n "${IDX}p")
  AVG_FIRST_TOKEN=$(printf '%s\n' "${SORTED_TIMES[@]}" | awk '{sum+=$1; count++} END {print sum/count}')
else
  P95_FIRST_TOKEN=0
  AVG_FIRST_TOKEN=0
fi

# Determine if GPU was actually used
if [ "$ACTUAL_GPU_LAYERS" -gt 0 ]; then
  RAN_ON_GPU=true
else
  RAN_ON_GPU=false
fi

# Generate report
cat > "$REPORT_FILE" <<EOF
{
  "envelope_version": "0.3.0",
  "model": {
    "path": "$MODEL_PATH",
    "basename": "$MODEL_BASENAME",
    "sha256": "$MODEL_HASH"
  },
  "hardware": {
    "gpu_detected": $HAS_CUDA,
    "gpu_model": "$GPU_MODEL",
    "gpu_memory_mb": $GPU_MEM,
    "gpu_layers_used": $ACTUAL_GPU_LAYERS,
    "ctx_size": $ACTUAL_CTX,
    "threads": $THREADS,
    "ran_on_gpu": $RAN_ON_GPU
  },
  "benchmark": {
    "runs": $BENCHMARK_RUNS,
    "warmup_runs": $WARMUP_RUNS,
    "max_tokens": $MAX_TOKENS,
    "prompt_length": 512,
    "total_tokens_generated": $TOTAL_TOKENS
  },
  "results": {
    "tok_s_avg": $AVG_TOKS_PER_SEC,
    "first_token_latency_p95_ms": $P95_FIRST_TOKEN,
    "first_token_latency_avg_ms": $AVG_FIRST_TOKEN
  },
  "gates": {
    "G1_decode_tok_s": {
      "passed": $AVG_TOKS_PER_SEC >= 6 ? true : false,
      "required": ">= 6 tok/s",
      "actual": $AVG_TOKS_PER_SEC,
      "status": $AVG_TOKS_PER_SEC >= 6 ? "PASSED" : "FAILED"
    },
    "G2_first_token_latency": {
      "passed": $(echo "$P95_FIRST_TOKEN <= 1500" | bc -l) ? true : false,
      "required": "p95 <= 1.5s (1500ms)",
      "actual_ms": $P95_FIRST_TOKEN,
      "actual_s": $(echo "scale=3; $P95_FIRST_TOKEN / 1000" | bc -l),
      "status": $(echo "$P95_FIRST_TOKEN <= 1500" | bc -l) ? "PASSED" : "FAILED"
    }
  },
  "evidence_files": {
    "raw_log": "$RAW_LOG",
    "report": "$REPORT_FILE"
  },
  "benchmark_command": "$LLAMA_CMD --prompt <prompt> --tokens $MAX_TOKENS",
  "executed_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "executed_by": "$(whoami)@$(hostname)"
}
EOF

echo ""
echo "============================================================="
echo "Benchmark report: $REPORT_FILE"
echo ""
echo "Results Summary:"
echo "  Decode speed: ${AVG_TOKS_PER_SEC} tok/s"
echo "  p95 First token latency: ${P95_FIRST_TOKEN}ms"
echo ""
echo "Gate Status:"
G1_STATUS=$(jq -r '.gates.G1_decode_tok_s.status' "$REPORT_FILE")
G2_STATUS=$(jq -r '.gates.G2_first_token_latency.status' "$REPORT_FILE")
echo "  G1_decode_tok_s: $G1_STATUS (${AVG_TOKS_PER_SEC} tok/s)"
echo "  G2_first_token_latency: $G2_STATUS (${P95_FIRST_TOKEN}ms p95)"
echo ""
G1_PASSED=$(jq -r '.gates.G1_decode_tok_s.passed' "$REPORT_FILE")
G2_PASSED=$(jq -r '.gates.G2_first_token_latency.passed' "$REPORT_FILE")

if [ "$G1_PASSED" = "true" ] && [ "$G2_PASSED" = "true" ]; then
  echo "SUCCESS: All benchmark gates passed"
  echo "Copy $REPORT_FILE as evidence for G1 and G2"
else
  echo "FAILURE: Some benchmark gates not passed"
  echo "Check hardware configuration and model performance"
fi
echo "============================================================="
