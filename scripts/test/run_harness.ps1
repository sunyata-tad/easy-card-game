# ============================================================================
# run_harness.ps1 - start the project with `-- --harness` and wait for the socket.
# ----------------------------------------------------------------------------
# Why: scripts/test/test_driver.gd only listens on 9876 when the user args after
# `--` contain `--harness`. Normal play / editor F5 never passes it.
#
# Usage (Windows PowerShell 5.1 or PowerShell 7):
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\test\run_harness.ps1
#   ... -Port 9876 -TimeoutSec 60
#   ... -Headless -Resolution "1600x900"
#   ... -Stop       # stop only the process this script recorded for that port
#   ... -StopAll    # stop every pidfile this script wrote (each is re-validated)
#   ... -KeepAlive  # do not return; hold the game until it exits or -Stop
#
# In DSH: run this as a background job with -KeepAlive. When the launching
# command finishes, DSH tears down its process tree, so a plain one-shot start
# loses the game a moment later.
#
# Exit codes:
#   0  ready / port was already listening (not ours, left alone) / stopped
#   21 process started but exited before the port opened (see log paths)
#   22 timeout, port never opened (our own pid is cleaned up)
#   23 environment error: no Godot console exe found
#   24 refusal: pidfile target failed validation (not our process / no --harness)
#
# Process discipline (AGENTS.md): never kill by process name or taskkill
# wildcard. Only Stop-Process -Id on a PID this script recorded and verified.
#
# This file is intentionally ASCII-only. Windows PowerShell 5.1 decodes a
# .ps1 without BOM as ANSI, and non-ASCII comment bytes can swallow newlines
# and break parsing (run_gate.ps1 works around that with a BOM + warning).
# Keeping this file ASCII makes it locale- and encoding-independent.
# ============================================================================
param(
	[string]$Godot = "",
	[int]$Port = 9876,
	[int]$TimeoutSec = 60,
	[switch]$Headless,
	[switch]$Stop,
	[switch]$StopAll,
	[switch]$KeepAlive,
	[string]$Resolution = "",
	[string]$LogFile = "",
	[string]$UserArgs = ""
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$pidFile = Join-Path ([System.IO.Path]::GetTempPath()) ("card-harness-{0}.pid" -f $Port)

function Test-PortOpen([int]$p, [int]$timeoutMs = 300) {
	$client = New-Object System.Net.Sockets.TcpClient
	try {
		$iar = $client.BeginConnect("127.0.0.1", $p, $null, $null)
		if (-not $iar.AsyncWaitHandle.WaitOne($timeoutMs, $false)) { return $false }
		$client.EndConnect($iar)
		return $true
	} catch {
		return $false
	} finally {
		$client.Close()
	}
}

# Resolve the Godot console exe without hardcoding a localized path:
# -Godot, then $env:GODOT_BIN, then "Godot*\*_console.exe" two levels above
# the project root (this machine: D:\<dev root>\Godot_v4.7.1-...\..._console.exe).
function Resolve-Godot([string]$given) {
	if (-not [string]::IsNullOrEmpty($given)) { return $given }
	if ($env:GODOT_BIN) { return $env:GODOT_BIN }
	$devRoot = Split-Path -Parent (Split-Path -Parent $repoRoot)
	if (Test-Path -LiteralPath $devRoot) {
		$found = Get-ChildItem -LiteralPath $devRoot -Filter "Godot*" -Directory -ErrorAction SilentlyContinue |
			ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Filter "*_console.exe" -File -ErrorAction SilentlyContinue } |
			Sort-Object LastWriteTime -Descending | Select-Object -First 1
		if ($found) { return $found.FullName }
	}
	return ""
}

# Stop a process only after proving it is the one this script started:
# same exe path and same process start time as recorded (PID reuse guard).
# Command line is checked too when WMI is readable; low-integrity shells get
# access denied, so a missing command line is a warning, not a refusal.
function Stop-OwnedProcess([string]$file) {
	if (-not (Test-Path -LiteralPath $file)) {
		Write-Host ("[harness] no pidfile: {0} (nothing started by this script)" -f $file)
		return 0
	}
	# -Encoding UTF8: the recorded exe path is UTF-8 and may contain non-ASCII;
	# PowerShell 5.1 otherwise decodes the file as ANSI and the comparison fails.
	$lines = @(Get-Content -LiteralPath $file -Encoding UTF8)
	$ownPid = 0
	if ($lines.Count -lt 1 -or -not [int]::TryParse([string]$lines[0], [ref]$ownPid)) {
		Write-Host ("[harness] REFUSE: unreadable pidfile {0}" -f $file) -ForegroundColor Yellow
		return 24
	}
	$ownExe = ""
	if ($lines.Count -ge 2) { $ownExe = [string]$lines[1] }
	$ownStartTicks = ""
	if ($lines.Count -ge 4) { $ownStartTicks = [string]$lines[3] }
	$proc = Get-Process -Id $ownPid -ErrorAction SilentlyContinue
	if (-not $proc) {
		Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
		Write-Host ("[harness] pid {0} already gone" -f $ownPid)
		return 0
	}
	$exePath = $null
	try { $exePath = $proc.Path } catch { $exePath = $null }
	if ([string]::IsNullOrEmpty($exePath) -or [string]::IsNullOrEmpty($ownExe) -or ($exePath -ne $ownExe)) {
		Write-Host ("[harness] REFUSE: pid {0} exe '{1}' != recorded '{2}'" -f $ownPid, $exePath, $ownExe) -ForegroundColor Yellow
		return 24
	}
	$procStartTicks = ""
	try { $procStartTicks = [string]$proc.StartTime.ToUniversalTime().Ticks } catch { $procStartTicks = "" }
	if ([string]::IsNullOrEmpty($procStartTicks) -or ($procStartTicks -ne $ownStartTicks)) {
		Write-Host ("[harness] REFUSE: pid {0} start time '{1}' != recorded '{2}' (pid reuse?)" -f $ownPid, $procStartTicks, $ownStartTicks) -ForegroundColor Yellow
		return 24
	}
	$cmdline = ""
	try {
		$cim = Get-CimInstance Win32_Process -Filter ("ProcessId = {0}" -f $ownPid) -ErrorAction Stop
		if ($cim) { $cmdline = [string]$cim.CommandLine }
	} catch {
		$cmdline = ""
	}
	if ($cmdline -and ($cmdline -notmatch '--harness')) {
		Write-Host ("[harness] REFUSE: pid {0} command line has no --harness; not stopping it" -f $ownPid) -ForegroundColor Yellow
		return 24
	}
	if (-not $cmdline) {
		Write-Host ("[harness] note: command line unreadable (access denied); pid+exe+start-time matched")
	}
	Stop-Process -Id $ownPid -Force
	Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
	Write-Host ("[harness] stopped pid={0} port={1}" -f $ownPid, $Port)
	return 0
}

if ($Stop) { exit (Stop-OwnedProcess $pidFile) }

if ($StopAll) {
	$rc = 0
	Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -Filter "card-harness-*.pid" -ErrorAction SilentlyContinue | ForEach-Object {
		$r = Stop-OwnedProcess $_.FullName
		if ($r -ne 0) { $rc = $r }
	}
	if ($rc -eq 0) { Write-Host "[harness] all owned pids stopped" }
	exit $rc
}

# --- 1. locate the exe ------------------------------------------------------
$Godot = Resolve-Godot $Godot
if ([string]::IsNullOrEmpty($Godot)) {
	Write-Host "[harness] ENV-ERROR godot-not-found: no -Godot, no `$env:GODOT_BIN, no 'Godot*\*_console.exe' beside the project" -ForegroundColor Red
	Write-Host "[harness] fix: pass -Godot <path> or set `$env:GODOT_BIN"
	exit 23
}
if (-not (Test-Path -LiteralPath $Godot)) {
	Write-Host ("[harness] ENV-ERROR godot-not-found: {0}" -f $Godot) -ForegroundColor Red
	Write-Host "[harness] fix: pass -Godot <path> or set `$env:GODOT_BIN"
	exit 23
}

# --- 2. port already listening: assume an existing harness, leave it alone ---
if (Test-PortOpen $Port 500) {
	Write-Host ("[harness] ready port={0} (already listening; not started by this script)" -f $Port)
	Write-Host "[harness] hint: ping with test_scene/game_test_tool.py before the first play batch"
	exit 0
}

# --- 3. build args ----------------------------------------------------------
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
if ([string]::IsNullOrEmpty($LogFile)) {
	$LogFile = Join-Path ([System.IO.Path]::GetTempPath()) ("card-harness-{0}-{1}.log" -f $Port, $stamp)
}
$stdoutFile = "$LogFile.stdout.txt"
$stderrFile = "$LogFile.stderr.txt"

$argList = New-Object System.Collections.Generic.List[string]
$argList.Add("--path")
$argList.Add(('"{0}"' -f $repoRoot))
if ($Headless) { $argList.Add("--headless") }
if (-not [string]::IsNullOrEmpty($Resolution)) {
	$argList.Add("--resolution")
	$argList.Add($Resolution)
}
$argList.Add("--log-file")
$argList.Add(('"{0}"' -f $LogFile))
$argList.Add("--")
$argList.Add("--harness")
$argList.Add(('"--log-path={0}"' -f $LogFile))
if (-not [string]::IsNullOrEmpty($UserArgs)) {
	foreach ($a in $UserArgs.Split(" ", [System.StringSplitOptions]::RemoveEmptyEntries)) { $argList.Add($a) }
}
$argStr = $argList -join " "

# --- 4. start (the driver reads the port from the environment) --------------
$prevPort = $env:TEST_DRIVER_PORT
$env:TEST_DRIVER_PORT = "$Port"
try {
	$proc = Start-Process -FilePath $Godot -ArgumentList $argStr -PassThru `
		-RedirectStandardOutput $stdoutFile -RedirectStandardError $stderrFile
} finally {
	if ($null -eq $prevPort) { Remove-Item Env:TEST_DRIVER_PORT -ErrorAction SilentlyContinue } else { $env:TEST_DRIVER_PORT = $prevPort }
}

Write-Host ("[harness] starting pid={0} port={1}" -f $proc.Id, $Port)
Write-Host ("[harness] cmd: {0} {1}" -f $Godot, $argStr)
Write-Host ("[harness] log: {0}" -f $LogFile)

# --- 5. poll the port -------------------------------------------------------
$deadline = (Get-Date).AddSeconds($TimeoutSec)
$ready = $false
while ((Get-Date) -lt $deadline) {
	if ($proc.HasExited) {
		Write-Host ("[harness] FAIL: process exited early (exit={0})" -f $proc.ExitCode) -ForegroundColor Red
		Write-Host ("[harness] stdout: {0}" -f $stdoutFile)
		Write-Host ("[harness] log: {0}" -f $LogFile)
		exit 21
	}
	if (Test-PortOpen $Port 200) { $ready = $true; break }
	Start-Sleep -Milliseconds 250
}

if (-not $ready) {
	Write-Host ("[harness] TIMEOUT: port {0} not listening after {1}s; cleaning up own pid {2}" -f $Port, $TimeoutSec, $proc.Id) -ForegroundColor Red
	if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
	exit 22
}

# --- 6. record ownership and report ----------------------------------------
$startTicks = ""
try { $startTicks = [string]$proc.StartTime.ToUniversalTime().Ticks } catch { $startTicks = "" }
if ([string]::IsNullOrEmpty($startTicks)) {
	Write-Host "[harness] WARN: cannot read process start time; -Stop will refuse this pidfile" -ForegroundColor Yellow
}
$pidText = @("$($proc.Id)", $Godot, $repoRoot, $startTicks) -join "`r`n"
[System.IO.File]::WriteAllText($pidFile, $pidText, (New-Object System.Text.UTF8Encoding($false)))

Write-Host ("[harness] ready pid={0} port={1} timeout={2}s" -f $proc.Id, $Port, $TimeoutSec)
Write-Host ("[harness] log: {0}" -f $LogFile)
Write-Host ("[harness] stop later: powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\test\run_harness.ps1 -Port {0} -Stop" -f $Port)

if ($KeepAlive) {
	Write-Host ("[harness] keep-alive: holding pid={0} until it exits or -Stop" -f $proc.Id)
	while (-not $proc.HasExited) { Start-Sleep -Seconds 1 }
	Write-Host ("[harness] process exited (exit={0})" -f $proc.ExitCode)
	Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
}

exit 0
