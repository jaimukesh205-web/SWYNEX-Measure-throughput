param(
    [string]$OutputDir = "output"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$simScript = Join-Path $scriptDir "measure_throughput.ps1"
$scratchDir = Join-Path $OutputDir "_validation_tmp"

if (-not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
}

$results = New-Object System.Collections.ArrayList
$logLines = New-Object System.Collections.ArrayList
[void]$logLines.Add("SWYNEX Task 4: Throughput & Staffing Validation Log")
[void]$logLines.Add("Timestamp: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
[void]$logLines.Add("===================================================")

function Invoke-SimCase {
    param([string]$ArgsString)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "powershell.exe"
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$simScript`" $ArgsString"
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true

    $proc = [System.Diagnostics.Process]::Start($psi)
    $stdout = $proc.StandardOutput.ReadToEnd()
    $stderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()

    return [PSCustomObject]@{
        ExitCode = $proc.ExitCode
        StdOut   = $stdout.Trim()
        StdErr   = $stderr.Trim()
    }
}

# T01: Normal input staffing comparison (practice-data.csv)
$t01Run = Invoke-SimCase -ArgsString "-InputCsv `"data\raw\practice-data.csv`" -OutputDir `"$OutputDir`" -CompareScenarios"
$t01Comp = @(Import-Csv -LiteralPath (Join-Path $OutputDir "throughput-comparison.csv"))
$t01Pass = ($t01Run.ExitCode -eq 0) -and ($t01Comp.Count -eq 5)

$t01Expected = "Exit 0; 24/24 jobs completed in both scenarios, 0 violations, Scenario B reduces avg waiting time"
$t01Observed = "Exit $($t01Run.ExitCode); $($t01Run.StdOut)"
$t01Evidence = "output/throughput-report.md, output/throughput-comparison.csv, output/scenario-a-1server-kpis.csv, output/scenario-b-2server-kpis.csv"

[void]$results.Add([PSCustomObject]@{
    test_id   = "T01"
    test_case = "Normal input staffing comparison (practice-data.csv)"
    expected  = $t01Expected
    observed  = $t01Observed
    pass_fail = if ($t01Pass) { "PASS" } else { "FAIL" }
    evidence  = $t01Evidence
})
[void]$logLines.Add("[T01] $(if ($t01Pass) { 'PASS' } else { 'FAIL' }) | $t01Observed")

# T02: Missing or empty input
$t02Dir = Join-Path $scratchDir "t02"
New-Item -ItemType Directory -Force -Path $t02Dir | Out-Null
$t02Run = Invoke-SimCase -ArgsString "-InputCsv `"data\synthetic\test-t02-missing-empty.csv`" -OutputDir `"$t02Dir`" -CompareScenarios"
$t02Pass = ($t02Run.ExitCode -eq 2) -and ($t02Run.StdErr -match "INPUT_VALIDATION_ERROR")

$t02Expected = "Exit 2 with INPUT_VALIDATION_ERROR; fail-fast without silent imputation"
$t02Observed = "Exit $($t02Run.ExitCode); $($t02Run.StdErr -replace "`r?`n", ' ')"
$t02Evidence = "data/synthetic/test-t02-missing-empty.csv -> output/validation-log.txt"

[void]$results.Add([PSCustomObject]@{
    test_id   = "T02"
    test_case = "Missing or empty input"
    expected  = $t02Expected
    observed  = $t02Observed
    pass_fail = if ($t02Pass) { "PASS" } else { "FAIL" }
    evidence  = $t02Evidence
})
[void]$logLines.Add("[T02] $(if ($t02Pass) { 'PASS' } else { 'FAIL' }) | $t02Observed")

# T03: Peak contention burst (1 server vs 2 servers)
$t03aDir = Join-Path $scratchDir "t03a"
$t03bDir = Join-Path $scratchDir "t03b"
New-Item -ItemType Directory -Force -Path $t03aDir, $t03bDir | Out-Null
$t03aRun = Invoke-SimCase -ArgsString "-InputCsv `"data\synthetic\test-t03-peak-contention.csv`" -OutputDir `"$t03aDir`" -ServersPerStation 1"
$t03bRun = Invoke-SimCase -ArgsString "-InputCsv `"data\synthetic\test-t03-peak-contention.csv`" -OutputDir `"$t03bDir`" -ServersPerStation 2"

$t03Pass = ($t03aRun.ExitCode -eq 3) -and ($t03aRun.StdErr -match "QUEUE_OVERFLOW") -and ($t03bRun.ExitCode -eq 0) -and ($t03bRun.StdOut -match "completed=4/4")

$t03Expected = "Scenario A (1 server) hits QUEUE_OVERFLOW (Exit 3, 3/4 completed); Scenario B (2 servers) completes 4/4 with 0 violations (Exit 0)"
$t03Observed = "Scenario A: Exit $($t03aRun.ExitCode) ($($t03aRun.StdOut)); Scenario B: Exit $($t03bRun.ExitCode) ($($t03bRun.StdOut))"
$t03Evidence = "data/synthetic/test-t03-peak-contention.csv -> output/validation-log.txt"

[void]$results.Add([PSCustomObject]@{
    test_id   = "T03"
    test_case = "Peak contention burst (1 vs 2 servers)"
    expected  = $t03Expected
    observed  = $t03Observed
    pass_fail = if ($t03Pass) { "PASS" } else { "FAIL" }
    evidence  = $t03Evidence
})
[void]$logLines.Add("[T03] $(if ($t03Pass) { 'PASS' } else { 'FAIL' }) | $t03Observed")

# T04: Constraint violation (process_min > 15)
$t04Dir = Join-Path $scratchDir "t04"
New-Item -ItemType Directory -Force -Path $t04Dir | Out-Null
$t04Run = Invoke-SimCase -ArgsString "-InputCsv `"data\synthetic\test-t04-constraint-violation.csv`" -OutputDir `"$t04Dir`" -CompareScenarios"
$t04Pass = ($t04Run.ExitCode -eq 3) -and ($t04Run.StdErr -match "MAX_PROCESS_EXCEEDED")

$t04Expected = "Exit 3 with MAX_PROCESS_EXCEEDED for JOB-SYN-401 (process_min=18 > 15)"
$t04Observed = "Exit $($t04Run.ExitCode); $($t04Run.StdErr -replace "`r?`n", ' ')"
$t04Evidence = "data/synthetic/test-t04-constraint-violation.csv -> output/validation-log.txt"

[void]$results.Add([PSCustomObject]@{
    test_id   = "T04"
    test_case = "Constraint violation (max process time)"
    expected  = $t04Expected
    observed  = $t04Observed
    pass_fail = if ($t04Pass) { "PASS" } else { "FAIL" }
    evidence  = $t04Evidence
})
[void]$logLines.Add("[T04] $(if ($t04Pass) { 'PASS' } else { 'FAIL' }) | $t04Observed")

if (Test-Path -LiteralPath $scratchDir) {
    Remove-Item -LiteralPath $scratchDir -Recurse -Force
}

$results | Export-Csv -LiteralPath (Join-Path $OutputDir "validation-results.csv") -NoTypeInformation -Encoding UTF8
$logLines | Set-Content -LiteralPath (Join-Path $OutputDir "validation-log.txt") -Encoding UTF8

$allPassed = (@($results | Where-Object { $_.pass_fail -ne "PASS" }).Count -eq 0)
Write-Output "Validation finished: $($results.Count) cases, AllPassed=$allPassed"
$results | Format-Table test_id, pass_fail, observed -AutoSize

if (-not $allPassed) {
    exit 1
}
exit 0
