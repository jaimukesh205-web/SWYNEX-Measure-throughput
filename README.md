# SWYNEX — Measure Throughput (Warehouse Simulation)

**Internship Track:** Robotics & Automation Internship (Simulated Project)  
**Task:** Task 4 — Measure throughput  

## 1. Overview & Workflow (Original-to-Output)

This repository implements a parameterized **Discrete-Event Throughput & Staffing Analyzer** in Windows PowerShell (`5.1+`), comparing warehouse throughput, waiting time, and server utilization across two staffing scenarios (**Scenario A: 1 server/station** vs **Scenario B: 2 servers/station**). Supplied inputs are preserved untouched in `data/raw/`, synthetic test inputs are isolated in `data/synthetic/`, and all reproducible deliverables are generated in `output/`.

```text
data/raw/practice-data.csv    ──┐
data/raw/data-dictionary.csv  ├──► src/measure_throughput.ps1 ──► output/scenario-a-1server-kpis.csv
data/raw/mock-input.json      │                               ──► output/scenario-b-2server-kpis.csv
data/synthetic/*.csv          ┴──► src/run_validation.ps1     ──► output/throughput-comparison.csv
                                                              ──► output/throughput-report.md
                                                              ──► output/validation-results.csv
                                                              ──► output/validation-log.txt
```

## 2. Staffing Scenarios & Operational Constraints

Both scenarios run the same priority (`high > medium > low`) + FIFO (`arrival_min`, `job_id`) discrete-event scheduler across `Station 1`–`Station 5`:
- **Scenario A (Baseline Staffing):** `1` server per station (`5` total servers)
- **Scenario B (Expanded Staffing):** `2` servers per station (`10` total servers)
- **Shared Constraints:** Max queue length = `2`, Max wait time = `10` min, Max process time = `15` min, Shift window = `75` min (`1–60` min arrivals + `15` min drain buffer)

## 3. Inputs & Synthetic Test Datasets

- **Supplied Inputs (`data/raw/`):**
  - `practice-data.csv`: 24 synthetic jobs across `Station 1`–`Station 5`
  - `data-dictionary.csv`, `mock-input.json`, `validation-template.csv`
- **Synthetic Validation Inputs (`data/synthetic/`):**
  - `test-t02-missing-empty.csv`: Missing `arrival_min` (`JOB-SYN-001`) and empty `priority` (`JOB-SYN-002`)
  - `test-t03-peak-contention.csv`: 4-job arrival burst at `Station 2` (`t = 10..13` min) demonstrating how Scenario A hits `QUEUE_OVERFLOW` (`3/4` completed, `2.4` jobs/hr) while Scenario B absorbs the burst (`4/4` completed, `3.2` jobs/hr, `0` violations)
  - `test-t04-constraint-violation.csv`: `process_min = 18 > 15` (`JOB-SYN-401`)

## 4. Assumptions & Limitations

1. **Arrival-Rate-Bound Baseline:** In `practice-data.csv`, all 24 jobs arrive within `t = 1..60` min, so shift throughput (`19.2` jobs/hr) is bounded by arrival volume unless a burst causes queue overflow.
2. **Homogeneous Servers:** Within Scenario B, both servers at a station operate at identical speed (`process_min` per `data-dictionary.csv`) with zero handoff overhead.
3. **Fail-Fast Validation:** Missing or invalid fields halt execution (`exit 2`) with no silent imputation.

## 5. Reproducibility (How to Run)

Requirements: Windows PowerShell `5.1+` (no external dependencies).

```powershell
# Run full validation suite (T01-T04) and generate Scenario A vs B comparison report
powershell -NoProfile -ExecutionPolicy Bypass -File .\src\run_validation.ps1

# Or run the throughput comparison directly
powershell -NoProfile -ExecutionPolicy Bypass -File .\src\measure_throughput.ps1 -InputCsv data\raw\practice-data.csv -OutputDir output -CompareScenarios
```

## 6. Observed Results & Validation Evidence

### Baseline Comparison (`data/raw/practice-data.csv`)
Full report: [`output/throughput-report.md`](output/throughput-report.md)

| Metric | Scenario A (1 Server / Station) | Scenario B (2 Servers / Station) | Delta (B vs A) |
| :--- | :---: | :---: | :---: |
| Completed Jobs | `24 / 24` | `24 / 24` | `0` |
| Shift Throughput (jobs/hr) | `19.2` | `19.2` | `0` |
| Overall Avg Wait (min) | `1.38` | `0.08` | `-1.30` |
| Overall Max Wait (min) | `9` | `2` | `-7` |
| Server Utilization (%) | `36%` | `18%` | `-18%` |

### Validation Cases (`output/validation-results.csv`)

| Test ID | Test Case | Expected | Observed | Result | Evidence |
| :--- | :--- | :--- | :--- | :---: | :--- |
| `T01` | Normal input staffing comparison | Exit `0`; `24/24` completed, `0` violations, lower avg wait in B | Exit `0`; Scenario A avg wait `1.38` min vs Scenario B `0.08` min | **PASS** | `output/throughput-report.md`, `output/throughput-comparison.csv` |
| `T02` | Missing or empty input | Exit `2` with `INPUT_VALIDATION_ERROR` | Exit `2`; detected missing `arrival_min` and empty `priority` | **PASS** | `output/validation-log.txt` |
| `T03` | Peak contention burst (1 vs 2 servers) | Scenario A `QUEUE_OVERFLOW` (`3/4`); Scenario B `4/4` (`0` violations) | Scenario A: `Exit 3` (`3/4`, `2.4` jph); Scenario B: `Exit 0` (`4/4`, `3.2` jph, `0` violations) | **PASS** | `output/validation-log.txt` |
| `T04` | Constraint violation (`process_min > 15`) | Exit `3` with `MAX_PROCESS_EXCEEDED` | Exit `3`; rejected `JOB-SYN-401` (`process_min=18 > 15`) | **PASS** | `output/validation-log.txt` |
