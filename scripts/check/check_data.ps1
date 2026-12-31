# check_data.ps1 - data validation entry (headless)
# ---------------------------------------------------------------------------
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check\check_data.ps1
#   ... -Godot <path-to-godot.exe> -Root <project-root>
# Exit codes:
#   0  no errors
#   10 at least one error
#   30 no SUMMARY line (crash / timeout)
#   40 environment error (godot / scene not found)
# Notes:
#   - ASCII only on purpose: Windows PowerShell 5.1 decodes non-BOM .ps1 as ANSI,
#     which would garble the default Godot path (it contains CJK characters).
#     So the default Godot path is read from scripts/test/run_gate.ps1 instead.
#   - The validator itself never modifies data; it only reports.
# ---------------------------------------------------------------------------
param(
	[string]$Godot = "",
	[string]$Root = ""
)

$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$here = $PSScriptRoot
if (-not $Root) {
	$Root = (Resolve-Path -LiteralPath (Join-Path $here '..\..')).Path
}

# --- 1. locate godot -------------------------------------------------------
if ([string]::IsNullOrEmpty($Godot)) { $Godot = $env:GODOT_BIN }
if ([string]::IsNullOrEmpty($Godot)) {
	# reuse the canonical default from run_gate.ps1 (keeps CJK paths out of this file)
	$gateScript = Join-Path $here '..\test\run_gate.ps1'
	if (Test-Path $gateScript) {
		$m = (Get-Content -LiteralPath $gateScript -Encoding UTF8) |
			Select-String -Pattern '\$Godot\s*=\s*"([^"]+\.exe)"' |
			Select-Object -Last 1
		if ($m) { $Godot = $m.Matches[0].Groups[1].Value }
	}
}
if ([string]::IsNullOrEmpty($Godot) -or -not (Test-Path $Godot)) {
	Write-Host "[data] ENV-ERROR godot-not-found: $Godot"
	Write-Host "[data] fix: pass -Godot <path> or set `$env:GODOT_BIN"
	exit 40
}

$sceneRel = "res://scripts/check/data_check.tscn"
$sceneFull = Join-Path $Root "scripts\check\data_check.tscn"
if (-not (Test-Path $sceneFull)) {
	Write-Host "[data] ENV-ERROR scene-not-found: $sceneFull"
	exit 40
}

# --- 2. run headless -------------------------------------------------------
# NOTE: do not use $args (PowerShell automatic variable).
# --log-file matters: without it Godot writes user://logs/ and can crash here
# when that dir is not writable (same reason run_gate.ps1 passes --log-file).
$runId = Get-Date -Format "yyyyMMdd-HHmmss"
$runDir = Join-Path ([System.IO.Path]::GetTempPath()) "card-datacheck\$runId"
New-Item -ItemType Directory -Force -Path $runDir | Out-Null
$logPath = Join-Path $runDir "godot.log"
$godotArgs = @(
	"--headless", "--fixed-fps", "60", "--quit-after", "1200",
	"--log-file", $logPath,
	"--path", $Root, $sceneRel, "--", "--data-check"
)
Write-Host "[data] cmd: $Godot $($godotArgs -join ' ')"
Write-Host "[data] log: $logPath"

$lines = New-Object System.Collections.Generic.List[string]
$ErrorActionPreference = "Continue"
try {
	& $Godot @godotArgs 2>&1 | ForEach-Object {
		$line = "$_"
		$lines.Add($line)
		Write-Host $line
	}
} finally {
	$ErrorActionPreference = "Stop"
}

# --- 3. verdict ------------------------------------------------------------
$summary = $lines | Select-String -Pattern '\[data\] SUMMARY errors=(\d+) warnings=(\d+)' | Select-Object -Last 1
if (-not $summary) {
	Write-Host "[data] VERDICT=NO-SUMMARY (exit 30) -- treat as crash/timeout, never as pass"
	exit 30
}
$errCount = [int]$summary.Matches[0].Groups[1].Value
$warnCount = [int]$summary.Matches[0].Groups[2].Value
if ($errCount -gt 0) {
	Write-Host ("[data] VERDICT=FAIL errors={0} warnings={1}" -f $errCount, $warnCount)
	exit 10
}
Write-Host ("[data] VERDICT=PASS errors=0 warnings={0}" -f $warnCount)
exit 0
