# ============================================================================
# install.ps1 - idempotent installer for the repo pre-push hook (P0-3)
# ----------------------------------------------------------------------------
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\hooks\install.ps1
#   ... -Force    # replace a different existing local core.hooksPath
#
# Effect: sets repo-local git config core.hooksPath=scripts/hooks.
# Safe to run repeatedly (second run makes no change).
# It refuses to overwrite a different hooksPath unless -Force is given.
# Emergency bypass after installation: CARD_SKIP_PRE_PUSH=1 git push
# Uninstall: git config --unset core.hooksPath  (restore any previous value)
#
# ASCII only: Windows PowerShell 5.1 decodes a non-BOM .ps1 as ANSI.
# ============================================================================
param(
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

$here = $PSScriptRoot
if (-not $here) { $here = Split-Path -Parent $MyInvocation.MyCommand.Path }
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $here '..\..')).Path
$hook = Join-Path $here 'pre-push'
$want = 'scripts/hooks'

if (-not (Test-Path -LiteralPath $hook -PathType Leaf)) {
    Write-Host ("[hooks] ERROR pre-push not found: " + $hook)
    exit 1
}
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host '[hooks] ERROR git not found on PATH'
    exit 1
}

$raw = & git -C $repoRoot config --local --get core.hooksPath 2>$null
$current = ''
if ($null -ne $raw) { $current = ("$raw").Trim() }

if ($current -ne '' -and $current -ne $want -and -not $Force) {
    Write-Host ("[hooks] REFUSED: local core.hooksPath is already '" + $current + "' (not '" + $want + "').")
    Write-Host '[hooks] Re-run with -Force to replace it, or merge the hooks manually.'
    exit 1
}

if ($current -eq $want) {
    Write-Host ("[hooks] already installed: core.hooksPath=" + $want + " (no change).")
} else {
    & git -C $repoRoot config --local core.hooksPath $want
    if ($LASTEXITCODE -ne 0) {
        Write-Host '[hooks] ERROR git config failed'
        exit 1
    }
}

$after = ("$(& git -C $repoRoot config --local --get core.hooksPath)").Trim()
if ($after -ne $want) {
    Write-Host ("[hooks] ERROR verification failed: core.hooksPath='" + $after + "'")
    exit 1
}
Write-Host ("[hooks] OK: core.hooksPath=" + $after + " (repo-local config).")
Write-Host '[hooks] pre-push runs scripts/check/run_all.ps1 (full checks by default).'
Write-Host '[hooks] emergency bypass: CARD_SKIP_PRE_PUSH=1 git push'
exit 0
