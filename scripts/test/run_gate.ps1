# ============================================================================
# run_gate.ps1 —— 一条命令跑完战斗验收基线（T-20261124-harness-baseline）
# ----------------------------------------------------------------------------
# 用法（PowerShell 7 或 Windows PowerShell 5.1 均可）：
#   pwsh       -NoProfile -File .\scripts\test\run_gate.ps1
#   powershell -NoProfile -File .\scripts\test\run_gate.ps1
#   ... -Seed 20261124 -Golden compare -Case all -OutDir <证据目录>
#
# 退出码契约（设计卡 §3）：
#   0  全 PASS（[gate] SUMMARY result=PASS）
#   10 有 FAIL 用例
#   20 harness 自错（组装/数据/驱动失败）
#   30 没拿到 SUMMARY（崩溃 / --quit-after 超时 / 被硬错中断）
#   40 环境错（找不到 godot / 场景 / 项目没导入）
# 注意：真值只认 [gate] SUMMARY —— Godot 里脚本硬错常常仍退 0，进程码只做诊断。
#
# 本文件必须保持 UTF-8 with BOM：Windows PowerShell 5.1 对无 BOM 的 .ps1 按 ANSI 解码，
# 里面的中文（Godot 路径 D:\游戏开发\...）会变乱码并导致 -not (Test-Path $Godot)。
# 编辑本文件时注意别把 BOM 弄丢。
# ============================================================================
param(
	[string]$Seed = "20261124",
	[string]$Godot = "",
	[ValidateSet("compare", "write", "off")]
	[string]$Golden = "compare",
	[ValidateSet("all", "battle_baseline", "battle_requests", "error_probe")]
	[string]$Case = "all",
	[string]$OutDir = ""
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

# --- 1. 找 godot 可执行文件 ------------------------------------------------
if ([string]::IsNullOrEmpty($Godot)) {
	if ($env:GODOT_BIN) { $Godot = $env:GODOT_BIN }
}
if ([string]::IsNullOrEmpty($Godot)) {
	$Godot = "D:\游戏开发\Godot_v4.7.1-stable_mono_win64\Godot_v4.7.1-stable_mono_win64_console.exe"
}
if (-not (Test-Path $Godot)) {
	Write-Host "[gate] ENV-ERROR godot-not-found: $Godot" -ForegroundColor Red
	Write-Host "[gate] fix: pass -Godot <path> or set `$env:GODOT_BIN"
	exit 40
}

# --- 2. 输出目录（默认写临时目录；-OutDir 可指到证据目录） -----------------
if ([string]::IsNullOrEmpty($OutDir)) {
	$OutDir = Join-Path ([System.IO.Path]::GetTempPath()) "card-harness"
}
$runId = Get-Date -Format "yyyyMMdd-HHmmss"
$runDir = Join-Path $OutDir $runId
New-Item -ItemType Directory -Force -Path $runDir | Out-Null
$logPath = Join-Path $runDir "godot.log"
$outPath = Join-Path $runDir "gate-output.txt"

# --- 3. 组装命令 -----------------------------------------------------------
$scenePath = "res://scripts/test/gate_battle.tscn"
$sceneFull = Join-Path $repoRoot "scripts\test\gate_battle.tscn"
if (-not (Test-Path $sceneFull)) {
	Write-Host "[gate] ENV-ERROR scene-not-found: $sceneFull" -ForegroundColor Red
	exit 40
}

$godotArgs = @(
	"--headless",
	"--fixed-fps", "60",
	"--quit-after", "3600",
	"--log-file", $logPath,
	"--path", $repoRoot,
	$scenePath,
	"--",
	"--harness",
	"--seed=$Seed",
	"--case=$Case",
	"--golden=$Golden",
	"--log-path=$logPath"
)

Write-Host "[gate] cmd: $Godot $($godotArgs -join ' ')"
Write-Host "[gate] out: $runDir"

# --- 4. 跑 -----------------------------------------------------------------
# Windows PowerShell 5.1 会把原生命令的 stderr 变成 ErrorRecord，
# 配合 $ErrorActionPreference="Stop" 会直接把脚本打断 —— 这里临时降级为 Continue。
$lines = New-Object System.Collections.Generic.List[string]
$ErrorActionPreference = "Continue"
try {
	& $Godot @godotArgs 2>&1 | ForEach-Object {
		$line = "$_"
		$lines.Add($line)
		Write-Host $line
	}
	$processExit = $LASTEXITCODE
} finally {
	$ErrorActionPreference = "Stop"
}
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($outPath, ($lines -join "`r`n"), $utf8NoBom)

# --- 5. 解析 SUMMARY（唯一真值） -------------------------------------------
$summary = $null
foreach ($line in $lines) {
	if ($line -match '\[gate\] SUMMARY\s+pass=(\d+)\s+fail=(\d+)\s+result=(\w+)\s+seed=(\d+)') {
		$summary = @{
			pass = [int]$Matches[1]
			fail = [int]$Matches[2]
			result = $Matches[3]
			seed = [int]$Matches[4]
		}
	}
}

Write-Host ""
Write-Host "[gate] process-exit=$processExit"
Write-Host "[gate] output=$outPath"
Write-Host "[gate] log=$logPath"
if ($null -eq $summary) {
	Write-Host "[gate] VERDICT=NO-SUMMARY (exit 30) -- no [gate] SUMMARY line; treat as crash/timeout, never as pass" -ForegroundColor Red
	exit 30
}
Write-Host ("[gate] VERDICT={0} pass={1} fail={2} seed={3}" -f $summary.result, $summary.pass, $summary.fail, $summary.seed)
switch ($summary.result) {
	"PASS" { exit 0 }
	"FAIL" { exit 10 }
	default { exit 20 }
}
