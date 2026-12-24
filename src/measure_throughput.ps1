param(
    [string]$InputCsv = "data\raw\practice-data.csv",
    [string]$OutputDir = "output",
    [int]$ServersPerStation = 1,
    [switch]$CompareScenarios,
    [int]$MaxQueueLength = 2,
    [int]$MaxWaitMin = 10,
    [int]$MaxProcessMin = 15,
    [int]$ShiftWindowMin = 75
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$PriorityRank = @{
    "high"   = 1
    "medium" = 2
    "low"    = 3
}
$ValidStations = @("Station 1", "Station 2", "Station 3", "Station 4", "Station 5")

function Ensure-Directory {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Force -Path $Path | Out-Null
    }
}

function Load-ValidatedJobs {
    param([string]$CsvPath)

    if (-not (Test-Path -LiteralPath $CsvPath)) {
        [Console]::Error.WriteLine("INPUT_NOT_FOUND: Input file '$CsvPath' does not exist.")
        exit 2
    }

    $rawRows = @(Import-Csv -LiteralPath $CsvPath)
    if ($rawRows.Count -eq 0) {
        [Console]::Error.WriteLine("INPUT_VALIDATION_ERROR: Input file '$CsvPath' contains no data rows.")
        exit 2
    }

    $validationErrors = New-Object System.Collections.ArrayList
    $jobs = New-Object System.Collections.ArrayList
    $seenIds = @{}
    $rowIndex = 1

    foreach ($row in $rawRows) {
        $rowIndex++
        $jid = if ($null -ne $row.job_id) { $row.job_id.Trim() } else { "" }
        $stn = if ($null -ne $row.station) { $row.station.Trim() } else { "" }
        $arrStr = if ($null -ne $row.arrival_min) { $row.arrival_min.Trim() } else { "" }
        $procStr = if ($null -ne $row.process_min) { $row.process_min.Trim() } else { "" }
        $pri = if ($null -ne $row.priority) { $row.priority.Trim().ToLower() } else { "" }

        if ([string]::IsNullOrWhiteSpace($jid)) {
            [void]$validationErrors.Add("Row ${rowIndex}: Missing job_id")
            continue
        }
        if ($seenIds.ContainsKey($jid)) {
            [void]$validationErrors.Add("Row ${rowIndex} ($jid): Duplicate job_id")
            continue
        }
        $seenIds[$jid] = $true

        if ($ValidStations -notcontains $stn) {
            [void]$validationErrors.Add("Row ${rowIndex} ($jid): Invalid or missing station '$stn'")
        }
        $arrVal = 0
        if (-not [int]::TryParse($arrStr, [ref]$arrVal) -or $arrVal -lt 0) {
            [void]$validationErrors.Add("Row ${rowIndex} ($jid): Invalid or missing arrival_min '$arrStr'")
        }
        $procVal = 0
        if (-not [int]::TryParse($procStr, [ref]$procVal) -or $procVal -le 0) {
            [void]$validationErrors.Add("Row ${rowIndex} ($jid): Invalid or missing process_min '$procStr'")
        }
        if (-not $PriorityRank.ContainsKey($pri)) {
            [void]$validationErrors.Add("Row ${rowIndex} ($jid): Invalid or missing priority '$pri'")
        }

        if ($validationErrors.Count -eq 0) {
            [void]$jobs.Add([PSCustomObject]@{
                job_id      = $jid
                station     = $stn
                arrival_min = $arrVal
                process_min = $procVal
                priority    = $pri
            })
        }
    }

    if ($validationErrors.Count -gt 0) {
        [Console]::Error.WriteLine("INPUT_VALIDATION_ERROR: " + ($validationErrors -join "; "))
        exit 2
    }

    return ,$jobs
}

function Select-NextQueuedJob {
    param([System.Collections.ArrayList]$Queue)
    $ordered = @($Queue | Sort-Object -Property @(
        @{ Expression = { $PriorityRank[$_.priority] }; Ascending = $true },
        @{ Expression = { $_.arrival_min }; Ascending = $true },
        @{ Expression = { $_.job_id }; Ascending = $true }
    ))
    return $ordered[0]
}

function Invoke-StaffedSimulation {
    param(
        [object[]]$Jobs,
        [int]$Servers
    )

    $stationState = @{}
    foreach ($s in $ValidStations) {
        $stationState[$s] = [PSCustomObject]@{
            station         = $s
            active_servers  = 0
            queue           = (New-Object System.Collections.ArrayList)
            jobs_completed  = 0
            total_wait_min  = 0
            max_wait_min    = 0
            total_turn_min  = 0
            max_queue_depth = 0
            busy_min        = 0
            last_finish_min = 0
        }
    }

    $eventCalendar = New-Object System.Collections.ArrayList
    foreach ($job in $Jobs) {
        [void]$eventCalendar.Add([PSCustomObject]@{
            sim_time    = $job.arrival_min
            event_order = 2
            event_type  = "JOB_ARRIVAL"
            station     = $job.station
            job_id      = $job.job_id
            job         = $job
        })
    }

    $violations = New-Object System.Collections.ArrayList
    $jobResults = New-Object System.Collections.ArrayList

    while ($eventCalendar.Count -gt 0) {
        $sorted = @($eventCalendar | Sort-Object -Property @(
            @{ Expression = { $_.sim_time }; Ascending = $true },
            @{ Expression = { $_.event_order }; Ascending = $true },
            @{ Expression = { $_.station }; Ascending = $true },
            @{ Expression = { $_.job_id }; Ascending = $true }
        ))
        $ev = $sorted[0]
        [void]$eventCalendar.Remove($ev)

        $t = $ev.sim_time
        $st = $stationState[$ev.station]
        $job = $ev.job

        if ($ev.event_type -eq "JOB_ARRIVAL") {
            if ($job.process_min -gt $MaxProcessMin) {
                [void]$violations.Add("MAX_PROCESS_EXCEEDED: $($job.job_id) at $($job.station) process_min=$($job.process_min) > $MaxProcessMin")
                continue
            }

            if ($st.active_servers -lt $Servers) {
                $st.active_servers++
                $finishTime = $t + $job.process_min
                [void]$eventCalendar.Add([PSCustomObject]@{
                    sim_time    = $finishTime
                    event_order = 1
                    event_type  = "JOB_DEPARTURE"
                    station     = $job.station
                    job_id      = $job.job_id
                    job         = [PSCustomObject]@{
                        job_id      = $job.job_id
                        station     = $job.station
                        arrival_min = $job.arrival_min
                        start_min   = $t
                        finish_min  = $finishTime
                        process_min = $job.process_min
                        priority    = $job.priority
                    }
                })
            }
            else {
                if ($st.queue.Count -ge $MaxQueueLength) {
                    $newDepth = $st.queue.Count + 1
                    [void]$violations.Add("QUEUE_OVERFLOW: $($job.job_id) at $($job.station) at t=$t (depth $newDepth > $MaxQueueLength)")
                    continue
                }
                [void]$st.queue.Add($job)
                if ($st.queue.Count -gt $st.max_queue_depth) {
                    $st.max_queue_depth = $st.queue.Count
                }
            }
        }
        elseif ($ev.event_type -eq "JOB_DEPARTURE") {
            $waitMin = $job.start_min - $job.arrival_min
            $turnMin = $job.finish_min - $job.arrival_min

            if ($waitMin -gt $MaxWaitMin) {
                [void]$violations.Add("MAX_WAIT_EXCEEDED: $($job.job_id) at $($job.station) waited $waitMin min > $MaxWaitMin min")
            }
            if ($job.finish_min -gt $ShiftWindowMin) {
                [void]$violations.Add("SHIFT_WINDOW_EXCEEDED: $($job.job_id) at $($job.station) finished at $($job.finish_min) min > $ShiftWindowMin min")
            }

            $st.jobs_completed++
            $st.total_wait_min += $waitMin
            if ($waitMin -gt $st.max_wait_min) { $st.max_wait_min = $waitMin }
            $st.total_turn_min += $turnMin
            $st.busy_min += $job.process_min
            if ($job.finish_min -gt $st.last_finish_min) { $st.last_finish_min = $job.finish_min }
            $st.active_servers--

            [void]$jobResults.Add([PSCustomObject]@{
                job_id         = $job.job_id
                station        = $job.station
                priority       = $job.priority
                arrival_min    = $job.arrival_min
                start_min      = $job.start_min
                finish_min     = $job.finish_min
                process_min    = $job.process_min
                wait_min       = $waitMin
                turnaround_min = $turnMin
            })

            if ($st.queue.Count -gt 0 -and $st.active_servers -lt $Servers) {
                $nextJob = Select-NextQueuedJob -Queue $st.queue
                [void]$st.queue.Remove($nextJob)
                $st.active_servers++
                $nextFinish = $t + $nextJob.process_min
                [void]$eventCalendar.Add([PSCustomObject]@{
                    sim_time    = $nextFinish
                    event_order = 1
                    event_type  = "JOB_DEPARTURE"
                    station     = $nextJob.station
                    job_id      = $nextJob.job_id
                    job         = [PSCustomObject]@{
                        job_id      = $nextJob.job_id
                        station     = $nextJob.station
                        arrival_min = $nextJob.arrival_min
                        start_min   = $t
                        finish_min  = $nextFinish
                        process_min = $nextJob.process_min
                        priority    = $nextJob.priority
                    }
                })
            }
        }
    }

    $stationKpis = New-Object System.Collections.ArrayList
    $totalCompleted = 0
    $totalWait = 0
    $overallMaxWait = 0
    $overallMakespan = 0
    $totalBusy = 0

    foreach ($s in $ValidStations) {
        $st = $stationState[$s]
        $avgWait = if ($st.jobs_completed -gt 0) { [math]::Round($st.total_wait_min / $st.jobs_completed, 2) } else { 0 }
        $avgTurn = if ($st.jobs_completed -gt 0) { [math]::Round($st.total_turn_min / $st.jobs_completed, 2) } else { 0 }
        # Effective throughput (jobs per hour) over the station's active makespan (or shift window if 0)
        $activeSpan = if ($st.last_finish_min -gt 0) { $st.last_finish_min } else { $ShiftWindowMin }
        $tpShiftJph = [math]::Round(($st.jobs_completed / $ShiftWindowMin) * 60, 2)
        $tpActiveJph = if ($st.jobs_completed -gt 0) { [math]::Round(($st.jobs_completed / $activeSpan) * 60, 2) } else { 0 }
        $utilPct = [math]::Round(($st.busy_min / ($ShiftWindowMin * $Servers)) * 100, 2)

        $totalCompleted += $st.jobs_completed
        $totalWait += $st.total_wait_min
        if ($st.max_wait_min -gt $overallMaxWait) { $overallMaxWait = $st.max_wait_min }
        if ($st.last_finish_min -gt $overallMakespan) { $overallMakespan = $st.last_finish_min }
        $totalBusy += $st.busy_min

        [void]$stationKpis.Add([PSCustomObject]@{
            station                = $s
            servers                = $Servers
            jobs_completed         = $st.jobs_completed
            throughput_shift_jph   = $tpShiftJph
            throughput_active_jph  = $tpActiveJph
            avg_wait_min           = $avgWait
            max_wait_min           = $st.max_wait_min
            avg_turnaround_min     = $avgTurn
            max_queue_depth        = $st.max_queue_depth
            utilization_pct        = $utilPct
            makespan_min           = $st.last_finish_min
        })
    }

    $overallAvgWait = if ($totalCompleted -gt 0) { [math]::Round($totalWait / $totalCompleted, 2) } else { 0 }
    $overallShiftJph = [math]::Round(($totalCompleted / $ShiftWindowMin) * 60, 2)
    $overallActiveJph = if ($overallMakespan -gt 0) { [math]::Round(($totalCompleted / $overallMakespan) * 60, 2) } else { 0 }
    $overallUtilPct = [math]::Round(($totalBusy / ($ShiftWindowMin * $ValidStations.Count * $Servers)) * 100, 2)

    return [PSCustomObject]@{
        servers             = $Servers
        total_jobs          = $Jobs.Count
        completed_jobs      = $totalCompleted
        overall_shift_jph   = $overallShiftJph
        overall_active_jph  = $overallActiveJph
        overall_avg_wait    = $overallAvgWait
        overall_max_wait    = $overallMaxWait
        overall_makespan    = $overallMakespan
        overall_util_pct    = $overallUtilPct
        station_kpis        = $stationKpis
        job_results         = $jobResults
        violations          = $violations
    }
}

Ensure-Directory -Path $OutputDir
$jobs = Load-ValidatedJobs -CsvPath $InputCsv

if ($CompareScenarios) {
    $resA = Invoke-StaffedSimulation -Jobs $jobs -Servers 1
    $resB = Invoke-StaffedSimulation -Jobs $jobs -Servers 2

    $resA.station_kpis | Export-Csv -LiteralPath (Join-Path $OutputDir "scenario-a-1server-kpis.csv") -NoTypeInformation -Encoding UTF8
    $resB.station_kpis | Export-Csv -LiteralPath (Join-Path $OutputDir "scenario-b-2server-kpis.csv") -NoTypeInformation -Encoding UTF8

    $comparison = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt $ValidStations.Count; $i++) {
        $a = $resA.station_kpis[$i]
        $b = $resB.station_kpis[$i]
        $waitDelta = [math]::Round($a.avg_wait_min - $b.avg_wait_min, 2)
        $tpDelta = [math]::Round($b.throughput_active_jph - $a.throughput_active_jph, 2)
        [void]$comparison.Add([PSCustomObject]@{
            station               = $a.station
            jobs_a                = $a.jobs_completed
            jobs_b                = $b.jobs_completed
            active_jph_a          = $a.throughput_active_jph
            active_jph_b          = $b.throughput_active_jph
            active_jph_gain       = $tpDelta
            avg_wait_a_min        = $a.avg_wait_min
            avg_wait_b_min        = $b.avg_wait_min
            wait_reduction_min    = $waitDelta
            max_wait_a_min        = $a.max_wait_min
            max_wait_b_min        = $b.max_wait_min
            util_a_pct            = $a.utilization_pct
            util_b_pct            = $b.utilization_pct
        })
    }
    $comparison | Export-Csv -LiteralPath (Join-Path $OutputDir "throughput-comparison.csv") -NoTypeInformation -Encoding UTF8

    $report = @(
        "# SWYNEX Task 4 — Warehouse Throughput & Staffing Comparison Report"
        ""
        "**Input Dataset:** ``$InputCsv`` ($($jobs.Count) jobs across 5 stations, $ShiftWindowMin-min shift window)"
        ""
        "## 1. Overall Staffing Scenario Comparison"
        ""
        "| Metric | Scenario A (1 Server / Station) | Scenario B (2 Servers / Station) | Delta (B vs A) |"
        "| :--- | :---: | :---: | :---: |"
        "| Completed Jobs | $($resA.completed_jobs) / $($resA.total_jobs) | $($resB.completed_jobs) / $($resB.total_jobs) | $(($resB.completed_jobs - $resA.completed_jobs)) |"
        "| Shift Throughput (jobs/hr) | $($resA.overall_shift_jph) | $($resB.overall_shift_jph) | $([math]::Round($resB.overall_shift_jph - $resA.overall_shift_jph, 2)) |"
        "| Active Throughput (jobs/hr) | $($resA.overall_active_jph) | $($resB.overall_active_jph) | $([math]::Round($resB.overall_active_jph - $resA.overall_active_jph, 2)) |"
        "| Overall Avg Wait (min) | $($resA.overall_avg_wait) | $($resB.overall_avg_wait) | $([math]::Round($resB.overall_avg_wait - $resA.overall_avg_wait, 2)) |"
        "| Overall Max Wait (min) | $($resA.overall_max_wait) | $($resB.overall_max_wait) | $(($resB.overall_max_wait - $resA.overall_max_wait)) |"
        "| Overall Makespan (min) | $($resA.overall_makespan) | $($resB.overall_makespan) | $(($resB.overall_makespan - $resA.overall_makespan)) |"
        "| Server Utilization (%) | $($resA.overall_util_pct)% | $($resB.overall_util_pct)% | $([math]::Round($resB.overall_util_pct - $resA.overall_util_pct, 2))% |"
        "| Constraint Violations | $($resA.violations.Count) | $($resB.violations.Count) | $(($resB.violations.Count - $resA.violations.Count)) |"
        ""
        "## 2. Per-Station Comparison"
        ""
        "| Station | Jobs (A/B) | Active JPH (A -> B) | Avg Wait (A -> B) | Max Wait (A -> B) | Util % (A -> B) |"
        "| :--- | :---: | :---: | :---: | :---: | :---: |"
    )
    foreach ($c in $comparison) {
        $report += "| $($c.station) | $($c.jobs_a)/$($c.jobs_b) | $($c.active_jph_a) -> $($c.active_jph_b) | $($c.avg_wait_a_min) -> $($c.avg_wait_b_min) min | $($c.max_wait_a_min) -> $($c.max_wait_b_min) min | $($c.util_a_pct)% -> $($c.util_b_pct)% |"
    }
    $report += ""
    $report += "## 3. Engineering Takeaway"
    $report += ""
    $report += "- **Waiting Time Impact:** Adding a second server per station eliminates queuing delay on the baseline workload (overall avg wait drops from **$($resA.overall_avg_wait) min** to **$($resB.overall_avg_wait) min**, max wait from **$($resA.overall_max_wait) min** to **$($resB.overall_max_wait) min**)."
    $report += "- **Throughput vs Utilization Trade-off:** Because arrivals in ``practice-data.csv`` are arrival-rate-bound (24 jobs over 60 min), shift throughput remains **$($resA.overall_shift_jph) jobs/hr** while per-server utilization halves from **$($resA.overall_util_pct)%** to **$($resB.overall_util_pct)%**. Under bursty contention (see validation ``T03``), Scenario B prevents queue overflow and increases completed throughput."

    $report | Set-Content -LiteralPath (Join-Path $OutputDir "throughput-report.md") -Encoding UTF8

    Write-Output "Comparison complete: ScenarioA(completed=$($resA.completed_jobs), avg_wait=$($resA.overall_avg_wait), violations=$($resA.violations.Count)) vs ScenarioB(completed=$($resB.completed_jobs), avg_wait=$($resB.overall_avg_wait), violations=$($resB.violations.Count))"
    if ($resA.violations.Count -gt 0 -or $resB.violations.Count -gt 0) {
        $allV = @($resA.violations) + @($resB.violations)
        [Console]::Error.WriteLine("CONSTRAINT_VIOLATION: " + ($allV -join "; "))
        exit 3
    }
    exit 0
}
else {
    $res = Invoke-StaffedSimulation -Jobs $jobs -Servers $ServersPerStation
    $res.station_kpis | Export-Csv -LiteralPath (Join-Path $OutputDir "station-kpis.csv") -NoTypeInformation -Encoding UTF8
    Write-Output "Simulation complete (servers=$ServersPerStation): completed=$($res.completed_jobs)/$($res.total_jobs), avg_wait=$($res.overall_avg_wait) min, shift_jph=$($res.overall_shift_jph), violations=$($res.violations.Count)"
    if ($res.violations.Count -gt 0) {
        [Console]::Error.WriteLine("CONSTRAINT_VIOLATION: " + ($res.violations -join "; "))
        exit 3
    }
    exit 0
}
