# Hermes-Openclaw diamondNode A2A Execution Scripts

## Overview

This directory contains 6 execution scripts to resolve the 11 blockers identified in the single-pass A2A execution. Each script is designed to run in your actual environment and generate real evidence artifacts.

**Important**: These scripts require:
- Your infrastructure access
- Real credentials and API keys
- Hardware (GPU, model files)
- Proper configuration

## Scripts

### 01. DiamondNode Attestation Configuration
- **Script**: `01_configure_diamondnode_attest.sh` + `01_verify_diamondnode_attest.sh`
- **Blockers**: `BLOCKED_diamondnode_attest_not_available`
- **Purpose**: Configure and verify diamondNode attestation endpoint
- **Output**: `diamondnode_config.json`, `diamondnode_verify_report.json`
- **Requires**: Your diamondNode API credentials

### 02. Yennefer eta_thermo Service Deployment
- **Script**: `02_deploy_eta_thermo.sh`
- **Blockers**: `BLOCKED_eta_thermo_endpoint_not_verified`
- **Purpose**: Deploy eta_thermo service with correct contract
- **Output**: `eta_thermo_deploy_report.json`
- **Requires**: Python, port 8080 (configurable)
- **Contract**: Must return `denominator: "k_B T ln 2"` and `interpretation: "heuristic"`

### 03. QUBO Scheduler Deployment
- **Script**: `03_deploy_qubo_scheduler.sh`
- **Blockers**: `BLOCKED_qubo_scheduler_or_attest_missing`
- **Purpose**: Deploy Dispatch Router QUBO scheduler
- **Output**: `qubo_scheduler_deploy_report.json`, `qubo_publish/` directory
- **Requires**: dispatch_qubo_table.schema.json, dispatch_qubo_table.sample.json
- **Configurable**: Publish interval, ports, diamondNode endpoint

### 04. Hermes Model Benchmark
- **Script**: `04_run_benchmark.sh`
- **Blockers**: `BLOCKED_no_benchmark_log`, `BLOCKED_no_latency_log`
- **Purpose**: Execute decode speed and latency benchmarks
- **Output**: `benchmark_report_*.json`, `benchmark_raw_*.log`
- **Requires**: 
  - llama.cpp installed (`llama-cli` command)
  - Hermes-3-Llama-3.1-8B Q3_K_M model
  - CUDA drivers for GPU acceleration
- **Gates**: G1_decode_tok_s (>= 6 tok/s), G2_first_token_latency (p95 <= 1.5s)
- **Configurable**: GPU layers, context size, threads, benchmark runs

### 05. Network-Out Resilience Drill
- **Script**: `05_network_out_drill.sh`
- **Blockers**: `BLOCKED_no_network_out_transcript`, `BLOCKED_real_credentials_missing`
- **Purpose**: Simulate 10-minute network outage and test recovery
- **Output**: `network_out_drill_report_*.json`, `network_out_drill_transcript_*.log`
- **Requires**: 
  - Inbound channel credentials (Telegram/Slack)
  - Local Hermes fallback service
  - diamondNode attestation endpoint (optional)
- **Gates**: G4_network_out (survive drill end-to-end)
- **Configurable**: Drill duration, inbound channel, reconnect attempts

### 06. ashard-runner Dry-Run Validation
- **Script**: `06_validate_ashard_dryrun.sh`
- **Blockers**: `BLOCKED_dry_run_missing`, `BLOCKED_ashard_runner_patch_incomplete`
- **Purpose**: Validate --dry-run flag functionality
- **Output**: `ashard_dryrun_validation_report_*.json`
- **Requires**: 
  - ashard-runner script
  - Config file (hermes_local_fallback.config.json)
  - podman or docker
- **Gates**: G5_ashard_dry_run
- **Configurable**: Paths to ashard-runner and config files

## Execution Order

Run scripts in numerical order:

```bash
# 1. Configure diamondNode
./scripts/01_configure_diamondnode_attest.sh
./scripts/01_verify_diamondnode_attest.sh

# 2. Deploy eta_thermo service
./scripts/02_deploy_eta_thermo.sh

# 3. Deploy QUBO scheduler
./scripts/03_deploy_qubo_scheduler.sh

# 4. Run benchmarks (takes several minutes)
./scripts/04_run_benchmark.sh

# 5. Run network-out drill (takes 10+ minutes)
./scripts/05_network_out_drill.sh

# 6. Validate ashard-runner
./scripts/06_validate_ashard_dryrun.sh
```

## Configuration

All scripts use environment variables for configuration. Edit the `CONFIGURATION` section at the top of each script or set environment variables before running:

```bash
# Example: Configure all scripts via environment
export MODEL_PATH="/path/to/hermes-3-llama-3.1-8b-q3_k_m.gguf"
export ASHARD_RUNNER_PATH="./conductor-build-adapter/packages/ashard-runner/ashard-runner.sh"
export TELEGRAM_BOT_TOKEN="your_bot_token"
export DRILL_DURATION=600  # 10 minutes
```

## Evidence Files

Each script generates JSON report files and log transcripts. These serve as evidence for the acceptance gates:

| Gate | Script | Evidence Files |
|------|--------|----------------|
| G1_decode_tok_s | 04_run_benchmark.sh | benchmark_report_*.json |
| G2_first_token_latency | 04_run_benchmark.sh | benchmark_report_*.json |
| G3_oom_rate | (Manual - collect from runtime) | (TBD) |
| G4_network_out | 05_network_out_drill.sh | network_out_drill_report_*.json |
| G5_ashard_dry_run | 06_validate_ashard_dryrun.sh | ashard_dryrun_validation_report_*.json |
| G6_qubo_publication | 03_deploy_qubo_scheduler.sh | qubo_scheduler_deploy_report.json |
| G7_eta_thermo | 02_deploy_eta_thermo.sh | eta_thermo_deploy_report.json |

## Blocker Mapping

| Blocker | Script | Resolution |
|---------|--------|------------|
| BLOCKED_diamondnode_attest_not_available | 01_* | Configure and verify endpoint |
| BLOCKED_eta_thermo_endpoint_not_verified | 02_* | Deploy service with correct contract |
| BLOCKED_qubo_scheduler_or_attest_missing | 03_* | Deploy scheduler, generate artifacts |
| BLOCKED_no_benchmark_log | 04_* | Run decode speed benchmark |
| BLOCKED_no_latency_log | 04_* | Run latency benchmark |
| BLOCKED_insufficient_sample_size | (Manual) | Collect 1000+ turns of data |
| BLOCKED_no_network_out_transcript | 05_* | Generate drill transcript |
| BLOCKED_dry_run_missing | 06_* | Validate --dry-run functionality |
| BLOCKED_ashard_runner_patch_incomplete | 06_* | Validate dry-run implementation |
| BLOCKED_gpu_validation_pending | (Manual) | Test GPU layer support |
| BLOCKED_real_credentials_missing | 05_* | Provide real channel credentials |

## Important Notes

1. **No Fabrication**: These scripts generate REAL evidence. Do not modify reports to show false results.

2. **envelope_version**: All generated reports use `envelope_version: 0.3.0`.

3. **Proof Status**: Remains `Pending` until diamondNode signs a real `task.completed` capsule.

4. **Edit Before Running**: Each script has a CONFIGURATION section at the top. Edit paths, credentials, and settings for your environment.

5. **Dependencies**: Scripts 02-06 may depend on outputs from earlier scripts or other infrastructure.

6. **Cleanup**: Some scripts create temporary files and test containers. Check the logs for cleanup instructions.

## Verification

After running all scripts, verify:

```bash
# Check all evidence files exist
ls -la *.json | grep -E "(report|_report_|validation)"

# Check SHA-256 hashes
hashdeep -v -r *.json

# Upload to Notion
# (Manual step - see notion_handoff.md)
```

## Next Steps After All Scripts Complete

1. Copy all `*_report_*.json` files to the main directory
2. Update `artifact_hashes.json` with new file hashes
3. Update `acceptance_gates.json` with evidence file references
4. Generate updated `capsules.jsonl` with real evidence
5. Upload to Notion page
6. If all gates pass and diamondNode attestation succeeds, Proof Status can transition to Proving/Attested
