# ============================================================================
# run_all.ps1 - unified local checks entry (P0-3)
# ----------------------------------------------------------------------------
# Runs, in order:
#   1. check_norms.ps1
#   2. check_data.ps1
#   3. run_gate.ps1 -Case all -Golden compare
#   4. run_gate.ps1 -Case error_probe -Golden off
#   5. action_consistency.tscn (headless; same command as verification.md 1.3,
#      plus --log-file into this run directory so no user:// log is written)
#
# Usage (Windows PowerShell 5.1 or PowerShell 7):
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check\run_all.ps1
#   ... -Godot <godot_console.exe> -OutDir <dir> -Seed 20261124
#
# Godot resolution: -Godot, then $env:GODOT_BIN, then the default path in
# scripts/test/run_gate.ps1 (read as UTF-8; this file itself stays ASCII).
#
# Exit codes:
#   0  all five checks exited 0 and reported a real PASS SUMMARY
#   1  at least one check failed / exited non-zero / had no valid SUMMARY
#   40 environment error (Godot not found, helper missing, out dir unusable)
#
# Logs: each step's stdout+stderr is written to <run_dir>\NN-*.log.
# -OutDir is a root directory; a fresh run-<timestamp>-<id> subdirectory is
# always created under it, so old runs/evidence are never overwritten.
# Default root: %TEMP%\card-run-all.
# run_gate's own gate-output.txt/godot.log go to <run_dir>\run_gate_compare\...
# and <run_dir>\error_probe\...
#
# ASCII only on purpose: Windows PowerShell 5.1 decodes a non-BOM .ps1 as ANSI.
# Keep this file ASCII and read UTF-8 files with -Encoding UTF8.
# ============================================================================
param(
    [string]$Godot = "",
    [string]$OutDir = "",
    [int]$Seed = 20261124
)

$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

function Fail-Env([string]$message) {
    Write-Host ("[run_all] ENV-ERROR " + $message)
    exit 40
}

$here = $PSScriptRoot
if (-not $here) { $here = Split-Path -Parent $MyInvocation.MyCommand.Path }
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $here '..\..')).Path
$psExe = 'powershell.exe'

$checkNorms = Join-Path $here 'check_norms.ps1'
$checkData = Join-Path $here 'check_data.ps1'
$gateScript = Join-Path $repoRoot 'scripts\test\run_gate.ps1'
$consistencyScene = 'res://scripts/test/action_consistency.tscn'
$consistencyFile = Join-Path $repoRoot 'scripts\test\action_consistency.tscn'

foreach ($required in @($checkNorms, $checkData, $gateScript, $consistencyFile)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) {
        Fail-Env ("helper-not-found: " + $required)
    }
}

# --- 1. locate Godot ---------------------------------------------------------
if ([string]::IsNullOrEmpty($Godot)) { $Godot = $env:GODOT_BIN }
if ([string]::IsNullOrEmpty($Godot)) {
    $defaultLine = Get-Content -LiteralPath $gateScript -Encoding UTF8 |
        Select-String -Pattern '\$Godot\s*=\s*"([^"]+\.exe)"' |
        Select-Object -Last 1
    if ($defaultLine) { $Godot = $defaultLine.Matches[0].Groups[1].Value }
}
if ([string]::IsNullOrEmpty($Godot)) {
    Fail-Env "godot-not-found: pass -Godot, set GODOT_BIN, or restore the default in run_gate.ps1"
}
if (-not (Test-Path -LiteralPath $Godot -PathType Leaf)) {
    Fail-Env ("godot-not-found: " + $Godot + "  (pass -Godot <path> or set GODOT_BIN)")
}
$Godot = (Resolve-Path -LiteralPath $Godot).Path

# --- 2. fresh run directory --------------------------------------------------
if ([string]::IsNullOrEmpty($OutDir)) {
    $outRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'card-run-all'
} else {
    $outRoot = $OutDir
}
try {
    if (Test-Path -LiteralPath $outRoot -PathType Leaf) {
        throw "out-root-is-a-file: $outRoot"
    }
    New-Item -ItemType Directory -Force -Path $outRoot -ErrorAction Stop | Out-Null
    $runId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + ([guid]::NewGuid().ToString('N').Substring(0, 8))
    $runDir = Join-Path $outRoot ('run-' + $runId)
    New-Item -ItemType Directory -Path $runDir -ErrorAction Stop | Out-Null
    $runDir = (Resolve-Path -LiteralPath $runDir).Path
} catch {
    Fail-Env ("outdir-unusable: " + $_.Exception.Message)
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-LogFile([string]$Path, [string[]]$Lines) {
    $text = ($Lines -join "`r`n") + "`r`n"
    [System.IO.File]::WriteAllText($Path, $text, $utf8NoBom)
}

function Invoke-Captured([string]$Exe, [string[]]$Arguments) {
    $lines = New-Object System.Collections.Generic.List[string]
    $exitCode = -1
    $ErrorActionPreference = 'Continue'
    try {
        & $Exe @Arguments 2>&1 | ForEach-Object {
            $line = "$_"
            $lines.Add($line)
            Write-Host $line
        }
        $exitCode = $LASTEXITCODE
    } catch {
        $lines.Add("[run_all] launch-error: " + $_.Exception.Message)
        $exitCode = -1
    } finally {
        $ErrorActionPreference = 'Stop'
    }
    return @{ ExitCode = $exitCode; Lines = $lines.ToArray() }
}

$results = New-Object System.Collections.Generic.List[object]

function Add-StepResult([string]$Step, [bool]$Ok, [int]$ExitCode, [double]$Seconds, [string]$Detail, [string]$LogFile) {
    $verdict = 'FAIL'
    if ($Ok) { $verdict = 'PASS' }
    $result = [pscustomobject]@{
        Step = $Step
        Verdict = $verdict
        Exit = $ExitCode
        Seconds = [math]::Round($Seconds, 1)
        Detail = $Detail
        Log = $LogFile
    }
    $results.Add($result) | Out-Null
    Write-Host ("[run_all] " + $Step + " => " + $verdict + "  exit=" + $ExitCode + "  " + $result.Seconds + "s  " + $Detail)
}

function Save-StepLog([string]$LogName, [string[]]$Lines) {
    try {
        Write-LogFile -Path (Join-Path $runDir $LogName) -Lines $Lines
    } catch {
        Fail-Env ("cannot-write-log: " + $LogName + ": " + $_.Exception.Message)
    }
}

function Invoke-GateStep {
    param(
        [string]$Step,
        [string]$Label,
        [string]$Golden,
        [string]$Case,
        [string]$LogName,
        [string]$OutSubdir
    )
    Write-Host ''
    Write-Host ("[run_all] " + $Label + " " + $Step)
    $stepOut = Join-Path $runDir $OutSubdir
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $r = Invoke-Captured -Exe $psExe -Arguments @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $gateScript,
        '-Godot', $Godot, '-Seed', "$Seed", '-Golden', $Golden, '-Case', $Case, '-OutDir', $stepOut
    )
    $sw.Stop()
    Save-StepLog $LogName $r.Lines
    $summary = $null
    foreach ($line in $r.Lines) {
        if ($line -match '\[gate\] SUMMARY\s+pass=(\d+)\s+fail=(\d+)\s+result=(\w+)\s+seed=(\d+)') {
            $summary = @{ pass = [int]$Matches[1]; fail = [int]$Matches[2]; result = $Matches[3]; seed = [int]$Matches[4] }
        }
    }
    if ($null -eq $summary) {
        Add-StepResult $Step $false $r.ExitCode $sw.Elapsed.TotalSeconds ("exit=" + $r.ExitCode + " no [gate] SUMMARY; log=" + $LogName) $LogName
        return
    }
    $detail = "$($summary.result) pass=$($summary.pass) fail=$($summary.fail) seed=$($summary.seed)"
    if ($r.ExitCode -ne 0) { $detail = "exit=$($r.ExitCode) " + $detail }
    $ok = ($r.ExitCode -eq 0 -and $summary.result -eq 'PASS' -and $summary.fail -eq 0 -and $summary.pass -gt 0 -and $summary.seed -eq $Seed)
    Add-StepResult $Step $ok $r.ExitCode $sw.Elapsed.TotalSeconds $detail $LogName
}

Write-Host '============================================================'
Write-Host '[run_all] unified checks - P0-3'
Write-Host ("[run_all] repo=" + $repoRoot)
Write-Host ("[run_all] godot=" + $Godot)
Write-Host ("[run_all] seed=" + $Seed)
Write-Host ("[run_all] run_dir=" + $runDir)
Write-Host '============================================================'

# --- 3. [1/5] norms ----------------------------------------------------------
Write-Host ''
Write-Host '[run_all] [1/5] check_norms'
$logName = '01-check_norms.log'
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$r = Invoke-Captured -Exe $psExe -Arguments @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $checkNorms, '-Root', $repoRoot)
$sw.Stop()
Save-StepLog $logName $r.Lines
$summary = $null
foreach ($line in $r.Lines) {
    if ($line -match '\[check\] SUMMARY pass=(\d+) fail=(\d+)') {
        $summary = @{ pass = [int]$Matches[1]; fail = [int]$Matches[2] }
    }
}
if ($null -eq $summary) {
    Add-StepResult 'check_norms' $false $r.ExitCode $sw.Elapsed.TotalSeconds ("exit=" + $r.ExitCode + " no [check] SUMMARY; log=" + $logName) $logName
} else {
    $detail = "pass=$($summary.pass) fail=$($summary.fail)"
    if ($r.ExitCode -ne 0) { $detail = "exit=$($r.ExitCode) " + $detail }
    $ok = ($r.ExitCode -eq 0 -and $summary.fail -eq 0 -and $summary.pass -gt 0)
    Add-StepResult 'check_norms' $ok $r.ExitCode $sw.Elapsed.TotalSeconds $detail $logName
}

# --- 4. [2/5] data -----------------------------------------------------------
Write-Host ''
Write-Host '[run_all] [2/5] check_data'
$logName = '02-check_data.log'
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$r = Invoke-Captured -Exe $psExe -Arguments @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $checkData, '-Godot', $Godot, '-Root', $repoRoot)
$sw.Stop()
Save-StepLog $logName $r.Lines
# check_data writes its own godot.log under %TEMP%; copy it into this run dir.
foreach ($line in $r.Lines) {
    if ($line -match '^\[data\] log: (.+)$') {
        $dataGodotLog = $Matches[1].Trim()
        if (Test-Path -LiteralPath $dataGodotLog -PathType Leaf) {
            try {
                Copy-Item -LiteralPath $dataGodotLog -Destination (Join-Path $runDir '02-check_data.godot.log') -Force -ErrorAction Stop
            } catch {
                Write-Host ("[run_all] WARN could not copy check_data godot log: " + $_.Exception.Message)
            }
        }
    }
}
$summary = $null
foreach ($line in $r.Lines) {
    if ($line -match '\[data\] SUMMARY errors=(\d+) warnings=(\d+)') {
        $summary = @{ errors = [int]$Matches[1]; warnings = [int]$Matches[2] }
    }
}
if ($null -eq $summary) {
    Add-StepResult 'check_data' $false $r.ExitCode $sw.Elapsed.TotalSeconds ("exit=" + $r.ExitCode + " no [data] SUMMARY; log=" + $logName) $logName
} else {
    $detail = "errors=$($summary.errors) warnings=$($summary.warnings)"
    if ($r.ExitCode -ne 0) { $detail = "exit=$($r.ExitCode) " + $detail }
    $ok = ($r.ExitCode -eq 0 -and $summary.errors -eq 0)
    Add-StepResult 'check_data' $ok $r.ExitCode $sw.Elapsed.TotalSeconds $detail $logName
}

# --- 5. [3/5] + [4/5] gate compare / error probe ----------------------------
Invoke-GateStep -Step 'gate_compare' -Label '[3/5]' -Golden 'compare' -Case 'all' -LogName '03-run_gate_compare.log' -OutSubdir 'run_gate_compare'
Invoke-GateStep -Step 'error_probe' -Label '[4/5]' -Golden 'off' -Case 'error_probe' -LogName '04-error_probe.log' -OutSubdir 'error_probe'

# --- 6. [5/5] consistency ----------------------------------------------------
Write-Host ''
Write-Host '[run_all] [5/5] action_consistency'
$logName = '05-action_consistency.log'
$godotLogName = '05-action_consistency.godot.log'
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$r = Invoke-Captured -Exe $Godot -Arguments @(
    '--headless', '--fixed-fps', '60', '--quit-after', '7200',
    '--log-file', (Join-Path $runDir $godotLogName),
    '--path', $repoRoot, $consistencyScene,
    '--', '--harness', ("--seed=" + $Seed)
)
$sw.Stop()
Save-StepLog $logName $r.Lines
$summary = $null
foreach ($line in $r.Lines) {
    if ($line -match '\[consistency\] SUMMARY\s+result=(PASS|FAIL)\s+seed=(\d+)') {
        $summary = @{ result = $Matches[1]; seed = [int]$Matches[2] }
    }
}
if ($null -eq $summary) {
    Add-StepResult 'action_consistency' $false $r.ExitCode $sw.Elapsed.TotalSeconds ("exit=" + $r.ExitCode + " no [consistency] SUMMARY; log=" + $logName) $logName
} else {
    $detail = "$($summary.result) seed=$($summary.seed)"
    if ($r.ExitCode -ne 0) { $detail = "exit=$($r.ExitCode) " + $detail }
    $ok = ($r.ExitCode -eq 0 -and $summary.result -eq 'PASS' -and $summary.seed -eq $Seed)
    Add-StepResult 'action_consistency' $ok $r.ExitCode $sw.Elapsed.TotalSeconds $detail $logName
}

# --- 7. summary --------------------------------------------------------------
Write-Host ''
Write-Host '==================== run_all SUMMARY ===================='
$passed = 0
foreach ($item in $results) {
    if ($item.Verdict -eq 'PASS') { $passed++ }
    Write-Host ("[run_all] {0,-20} {1}  exit={2}  {3,5}s  {4}" -f $item.Step, $item.Verdict, $item.Exit, $item.Seconds, $item.Detail)
}
$total = $results.Count
$failed = $total - $passed
$verdict = 'FAIL'
$exitCode = 1
if ($failed -eq 0 -and $total -eq 5) {
    $verdict = 'PASS'
    $exitCode = 0
}
Write-Host ("[run_all] VERDICT={0} passed={1} failed={2} total={3} exit={4}" -f $verdict, $passed, $failed, $total, $exitCode)
Write-Host ("[run_all] run_dir=" + $runDir)

$summaryLines = New-Object System.Collections.Generic.List[string]
$summaryLines.Add("run_all verdict=$verdict exit=$exitCode passed=$passed failed=$failed total=$total")
$summaryLines.Add("run_dir=$runDir")
$summaryLines.Add("godot=$Godot")
$summaryLines.Add("seed=$Seed")
foreach ($item in $results) {
    $summaryLines.Add(("step={0} verdict={1} exit={2} seconds={3} detail={4} log={5}" -f $item.Step, $item.Verdict, $item.Exit, $item.Seconds, $item.Detail, $item.Log))
}
try {
    Write-LogFile -Path (Join-Path $runDir 'summary.txt') -Lines $summaryLines.ToArray()
    $summaryObj = [pscustomobject]@{
        Tool = 'scripts/check/run_all.ps1'
        GeneratedAt = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
        Verdict = $verdict
        ExitCode = $exitCode
        Passed = $passed
        Failed = $failed
        Total = $total
        Seed = $Seed
        Godot = $Godot
        RunDir = $runDir
        Steps = $results.ToArray()
    }
    $json = $summaryObj | ConvertTo-Json -Depth 6
    [System.IO.File]::WriteAllText((Join-Path $runDir 'summary.json'), $json + "`r`n", $utf8NoBom)
} catch {
    Write-Host ("[run_all] ENV-ERROR cannot-write-summary: " + $_.Exception.Message)
    exit 40
}
exit $exitCode
