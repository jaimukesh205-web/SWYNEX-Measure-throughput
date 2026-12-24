# SWYNEX Task 4 — Warehouse Throughput & Staffing Comparison Report

**Input Dataset:** `data\raw\practice-data.csv` (24 jobs across 5 stations, 75-min shift window)

## 1. Overall Staffing Scenario Comparison

| Metric | Scenario A (1 Server / Station) | Scenario B (2 Servers / Station) | Delta (B vs A) |
| :--- | :---: | :---: | :---: |
| Completed Jobs | 24 / 24 | 24 / 24 | 0 |
| Shift Throughput (jobs/hr) | 19.2 | 19.2 | 0 |
| Active Throughput (jobs/hr) | 20.87 | 20.87 | 0 |
| Overall Avg Wait (min) | 1.38 | 0.08 | -1.3 |
| Overall Max Wait (min) | 9 | 2 | -7 |
| Overall Makespan (min) | 69 | 69 | 0 |
| Server Utilization (%) | 36% | 18% | -18% |
| Constraint Violations | 0 | 0 | 0 |

## 2. Per-Station Comparison

| Station | Jobs (A/B) | Active JPH (A -> B) | Avg Wait (A -> B) | Max Wait (A -> B) | Util % (A -> B) |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Station 1 | 5/5 | 4.92 -> 4.92 | 0.6 -> 0 min | 3 -> 0 min | 40% -> 20% |
| Station 2 | 5/5 | 5.08 -> 5.66 | 2.2 -> 0.4 min | 9 -> 2 min | 37.33% -> 18.67% |
| Station 3 | 5/5 | 4.35 -> 4.35 | 0.6 -> 0 min | 3 -> 0 min | 34.67% -> 17.33% |
| Station 4 | 5/5 | 4.48 -> 4.55 | 2 -> 0 min | 6 -> 0 min | 34.67% -> 17.33% |
| Station 5 | 4/4 | 4.07 -> 4.07 | 1.5 -> 0 min | 6 -> 0 min | 33.33% -> 16.67% |

## 3. Engineering Takeaway

- **Waiting Time Impact:** Adding a second server per station eliminates queuing delay on the baseline workload (overall avg wait drops from **1.38 min** to **0.08 min**, max wait from **9 min** to **2 min**).
- **Throughput vs Utilization Trade-off:** Because arrivals in `practice-data.csv` are arrival-rate-bound (24 jobs over 60 min), shift throughput remains **19.2 jobs/hr** while per-server utilization halves from **36%** to **18%**. Under bursty contention (see validation `T03`), Scenario B prevents queue overflow and increases completed throughput.
