# Audit stale entries under the Windows "Uninstall" registry keys.
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File audit-uninstall-entries.ps1 [-Apply] [-LogPath <path>]
# Default (no -Apply): report only, writes a UTF8 log.
# With -Apply: removes entries tagged STALE* (HKLM needs elevation -> run via Start-Process -Verb RunAs).
#
# Judging rules are documented in references/windows-uninstall-entry-residue-audit.md

param(
  [switch]$Apply,
  [string]$LogPath = ""
)

if (-not $LogPath) { $LogPath = Join-Path $env:TEMP "uninstall-audit.txt" }

$roots = @(
  "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
  "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall",
  "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"
)

# Test-Path honors wildcards and throws on illegal chars (e.g. embedded quotes) -> wrap.
function Test-Exists($path) {
  if (-not $path) { return $false }
  try { return (Test-Path -LiteralPath $path -ErrorAction Stop) } catch { return $false }
}

# A directory that exists but is empty counts as absent (leftover game/app shells).
function Is-EmptyDir($path) {
  if (-not (Test-Exists $path)) { return $true }
  $c = @(Get-ChildItem -LiteralPath $path -Force -ErrorAction SilentlyContinue)
  return ($c.Count -eq 0)
}

try { $msi = New-Object -ComObject WindowsInstaller.Installer } catch { $msi = $null }

$lines = @()
$stale = @()

foreach($root in $roots){
  foreach($k in (Get-ChildItem $root -ErrorAction SilentlyContinue)){
    $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
    if(-not $p -or -not $p.DisplayName){ continue }
    if($p.SystemComponent -eq 1){ continue }

    $name = [string]$p.DisplayName
    $un = ([string]$p.UninstallString).Trim()
    $loc = ([string]$p.InstallLocation).Trim().Trim([char]34)
    $tag = ""

    if($un -match "msiexec" -or $p.WindowsInstaller -eq 1){
      $g = [regex]::Match($un, "\{[0-9A-Fa-f-]{36}\}")
      if($g.Success -and $msi){
        try { $st = $msi.ProductState($g.Value) } catch { $st = -1 }
        if($st -eq 5){ $tag = "KEEP-MSI" } else { $tag = "STALE-MSI(" + $st + ")" }
      } else { $tag = "KEEP-MSI" }
    }
    elseif($un -match "Package Cache"){ $tag = "KEEP-PKGCACHE" }
    elseif($loc -ne "" -and (Test-Exists $loc)){ $tag = "KEEP-LOC" }
    elseif($loc -ne "" -and $un -match "InstallShield Installation Information"){ $tag = "STALE-INSTALLSHIELD" }
    elseif($un -eq ""){ $tag = "KEEP-NOUNINST" }
    else {
      $cands = New-Object System.Collections.ArrayList
      if($un -match '^"([^"]+)"'){ [void]$cands.Add($matches[1]) }
      [void]$cands.Add($un)
      $ei = $un.IndexOf(".exe", [StringComparison]::OrdinalIgnoreCase)
      if($ei -gt 0){ [void]$cands.Add($un.Substring(0, $ei + 4).Trim().Trim([char]34)) }

      $hit = $false
      foreach($c in $cands){
        $t = ([string]$c).Trim().Trim([char]34)
        if($t -ne "" -and (Test-Exists $t)){ $hit = $true; break }
      }

      if($hit){ $tag = "KEEP-EXE" }
      else {
        $exePath = $un
        if($exePath -match '^"([^"]+)"'){ $exePath = $matches[1] }
        else {
          $ei = $exePath.IndexOf(".exe", [StringComparison]::OrdinalIgnoreCase)
          if($ei -gt 0){ $exePath = $exePath.Substring(0, $ei + 4) } else { $exePath = ($exePath -split " ")[0] }
        }
        $dir = $null
        try { $dir = Split-Path -LiteralPath $exePath -Parent -ErrorAction Stop } catch { $dir = $null }
        $grand = $null
        if($dir){ try { $grand = Split-Path -LiteralPath $dir -Parent -ErrorAction Stop } catch { $grand = $null } }

        $keep = $false
        foreach($d in @($dir, $grand)){ if($d -and -not (Is-EmptyDir $d)){ $keep = $true; break } }
        if($keep){ $tag = "KEEP-PARENT" } else { $tag = "STALE" }
      }
    }

    $lines += ("{0} | {1} | {2} | un={3} | loc={4}" -f $tag, $name, $k.PSPath, $un, $loc)
    if($tag -like "STALE*"){ $stale += $k.PSPath }
  }
}

$lines += ""
$lines += ("STALE_COUNT=" + $stale.Count)

if($Apply){
  foreach($s in $stale){
    try {
      Remove-Item -LiteralPath $s -Recurse -Force -ErrorAction Stop
      $lines += ("REMOVED: " + $s)
    } catch {
      $lines += ("FAILED: " + $s + " :: " + $_.Exception.Message)
    }
  }
}

$lines | Out-File -FilePath $LogPath -Encoding UTF8