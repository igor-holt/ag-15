# Dispatch Router QUBO Publication Plan

## Overview
This document describes the planned QUBO routing-table publication for the Hermes-Openclaw diamondNode trial.

**Status**: PLANNED (Not Live)
**Mode**: dry_run
**Execution**: No live publication until scheduler is deployed

## Publication Schedule
- **Frequency**: Per minute
- **Start Time**: TBD (requires live scheduler)
- **Duration**: Continuous during trial
- **Format**: JSON with schema validation

## Artifacts Generated
1. `dispatch_qubo_table.schema.json` - Schema definition
2. `dispatch_qubo_table.sample.json` - Sample data
3. Publication plan (this document)

## Hash Information
- **Schema Hash**: To be calculated
- **Sample Hash**: To be calculated
- **Live Artifact Hash**: N/A (no live artifacts)

## Scheduler Requirements
- Deploy QUBO scheduler service
- Configure per-minute cron or timer
- Validate each published artifact against schema
- Request diamondNode attestation for each artifact hash

## Current State
✅ Schema defined
✅ Sample data generated
❌ Scheduler not deployed
❌ No live publication
❌ No attestation requests
❌ No hash chain established

## Next Steps (Blocked)
1. Deploy QUBO scheduler infrastructure
2. Configure diamondNode attestation endpoint access
3. Execute first live publication
4. Validate hash chain continuity

## Attestation Note
 diamondNode attestation requires real artifact hashes. In dry-run mode, only schema and sample exist. Live publication will generate hashable artifacts suitable for attestation.

---
*Generated: 2026-05-28T22:42:03Z*  
*Operator: A2A_executor*  
*Mode: dry_run*
