# check_norms.ps1 — 项目规范自检（dev-only）
#
# 一条命令检查：
#   1. 必读三件套存在（AGENTS.md / doc/coding-principles.md / doc/glossary.md），且 AGENTS.md 链接到另两个
#   2. AGENTS.md / doc/README.md / doc/glossary.md 里的相对 md 链接都能解析
#   3. AGENTS.md 与 .dsh/skills/**/SKILL.md 里反引号写的项目路径存在
#   4. 必读文档的「最后更新 / 最后验证」超过 30 天时警告
#   5. doc/godot-mcp.md 存在时，AGENTS.md 必须链接它（新功能要进常加载层）
#
# 用法（项目根任意目录）：
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check\check_norms.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check\check_norms.ps1 -Root D:\path\to\card
#
# 退出码：0 = 无 FAIL；10 = 有 FAIL。WARN 不改变退出码。
#
# 入库说明：本脚本随仓库进 git（2026-12-01 从 tools/check/ 迁入），但它依赖本机 AGENTS.md 与 .dsh/，
# 干净克隆里跑不了，属 dev 备份；换项目可整文件带走。
# 素材例外：assets/、art_assets/ 会被清理/重建（2026-12-01 工作区就有批量删除），
# 所以来自这两处的反引号路径只 WARN 不 FAIL；其它项目路径（doc/ scripts/ .dsh/ tools/ ...）缺了就是 FAIL。

[CmdletBinding()]
param(
    [string]$Root = ''
)

$ErrorActionPreference = 'Stop'

if (-not $Root) {
    $here = $PSScriptRoot
    if (-not $here) { $here = Split-Path -Parent $MyInvocation.MyCommand.Path }
    $Root = (Resolve-Path -LiteralPath (Join-Path $here '..\..')).Path
}
$Root = (Resolve-Path -LiteralPath $Root).Path

$script:passCount = 0
$script:failCount = 0
$script:warnCount = 0

function Add-Pass([string]$msg) {
    $script:passCount++
    Write-Host ('[check] PASS  ' + $msg)
}
function Add-Fail([string]$file, [int]$line, [string]$msg, [string]$fix) {
    $script:failCount++
    if ($line -gt 0) { Write-Host ('[check] FAIL  ' + $file + ':' + $line + ' — ' + $msg) }
    else { Write-Host ('[check] FAIL  ' + $file + ' — ' + $msg) }
    Write-Host ('[check]       fix: ' + $fix)
}
function Add-Warn([string]$msg) {
    $script:warnCount++
    Write-Host ('[check] WARN  ' + $msg)
}
function Join-Root([string]$rel) { return (Join-Path $Root $rel) }
function Find-Line([string[]]$lines, [string]$needle) {
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Contains($needle)) { return ($i + 1) }
    }
    return 1
}

Write-Host ('[check] 规范自检 root=' + $Root)
Write-Host ''

# ---------------------------------------------------------------- 1. 必读三件套
$required = @(
    @{ Rel = 'AGENTS.md';               Why = '必读①：项目红线' },
    @{ Rel = 'doc/coding-principles.md'; Why = '必读②：编码刹车' },
    @{ Rel = 'doc/glossary.md';          Why = '必读③：术语表' }
)
$exists = @{}
foreach ($r in $required) {
    $full = Join-Root $r.Rel
    $exists[$r.Rel] = Test-Path -LiteralPath $full
    if ($exists[$r.Rel]) {
        Add-Pass ('必读存在 ' + $r.Rel)
    }
    else {
        Add-Fail $r.Rel 1 ('必读文档不存在（' + $r.Why + '）') ('新建 ' + $r.Rel + '；若确实不要，先从 AGENTS.md「必读（3 个）」里删掉并说明理由')
    }
}

# ---------------------------------------------------------------- 2. AGENTS.md 必读链接
if ($exists['AGENTS.md']) {
    $agentsFull = Join-Root 'AGENTS.md'
    $agentsText = Get-Content -LiteralPath $agentsFull -Raw -Encoding UTF8
    $agentsLines = @(Get-Content -LiteralPath $agentsFull -Encoding UTF8)
    $readFirstLine = Find-Line $agentsLines '## 必读'
    foreach ($t in @('doc/coding-principles.md', 'doc/glossary.md')) {
        $pattern = '\]\(\s*<?(?:\./)?' + [regex]::Escape($t) + '(?:#[^)>]*)?>?\s*\)'
        if ($agentsText -match $pattern) {
            Add-Pass ('AGENTS.md 链接到 ' + $t)
        }
        else {
            Add-Fail 'AGENTS.md' $readFirstLine ('「必读（3 个）」没有指向 ' + $t + ' 的相对链接') ('在「必读（3 个）」里加一行：[' + $t + '](' + $t + ') —— 一句为什么必读')
        }
    }
}

# ---------------------------------------------------------------- 2.5 编辑器 MCP 文档入口
$mcpDoc = Join-Root 'doc/godot-mcp.md'
if ((Test-Path -LiteralPath $mcpDoc) -and $exists['AGENTS.md']) {
    $mcpPattern = '\]\(\s*<?(?:\./)?doc/godot-mcp\.md(?:#[^)>]*)?>?\s*\)'
    if ($agentsText -match $mcpPattern) {
        Add-Pass 'AGENTS.md 链接到 doc/godot-mcp.md'
    }
    else {
        $mcpLine = Find-Line $agentsLines 'gdmcp'
        Add-Fail 'AGENTS.md' $mcpLine ('doc/godot-mcp.md 存在，但 AGENTS.md 没有链接它（新功能没进常加载层）') ('在「编辑器操作（gdmcp，可选）」里加一行：[doc/godot-mcp.md](doc/godot-mcp.md) —— 什么时候该走 gdmcp')
    }
}
Write-Host ''

# ---------------------------------------------------------------- 3. 相对链接可解析
$linkFiles = @('AGENTS.md', 'doc/README.md', 'doc/glossary.md')
$linkPattern = '!?\[[^\]]*\]\(\s*(<[^>]*>|[^)\s]+)(?:\s+"[^"]*")?\s*\)'
foreach ($rel in $linkFiles) {
    $full = Join-Root $rel
    if (-not (Test-Path -LiteralPath $full)) { continue }
    $dir = [System.IO.Path]::GetDirectoryName($full)
    $lines = @(Get-Content -LiteralPath $full -Encoding UTF8)
    $ok = 0
    $bad = 0
    for ($i = 0; $i -lt $lines.Count; $i++) {
        foreach ($m in ([regex]$linkPattern).Matches($lines[$i])) {
            $raw = $m.Groups[1].Value.Trim()
            if ($raw.StartsWith('<') -and $raw.EndsWith('>')) { $raw = $raw.Substring(1, $raw.Length - 2) }
            if ($raw -match '^(?i)(https?:|mailto:|#)') { continue }
            if ($raw -match '^[A-Za-z][A-Za-z0-9+.\-]*:') { continue }
            $pathPart = ($raw -split '#')[0]
            if ([string]::IsNullOrWhiteSpace($pathPart)) { continue }
            $target = Join-Path $dir $pathPart
            if (Test-Path -LiteralPath $target) { $ok++ }
            else {
                $bad++
                Add-Fail $rel ($i + 1) ('相对链接解析不到：' + $raw) ('改成实际存在的相对路径（注意大小写），或删掉该链接')
            }
        }
    }
    if ($bad -eq 0) { Add-Pass ($rel + ' 的相对链接全部可解析（' + $ok + ' 条）') }
}
Write-Host ''

# ---------------------------------------------------------------- 4. 反引号项目路径
$pathFiles = @()
$agentsFull = Join-Root 'AGENTS.md'
if (Test-Path -LiteralPath $agentsFull) { $pathFiles += $agentsFull }
$skillsDir = Join-Root '.dsh/skills'
if (Test-Path -LiteralPath $skillsDir) {
    $pathFiles += @(Get-ChildItem -LiteralPath $skillsDir -Recurse -Filter 'SKILL.md' -File | ForEach-Object { $_.FullName })
}
$knownPrefix = @('doc/', 'scripts/', 'scenes/', 'ui/', 'data/', 'assets/', 'art_assets/', 'tools/', '.dsh/', 'test_scene/', '.codeartsdoer/', '.gdmcp/', 'addons/')
$assetPrefix = @('assets/', 'art_assets/')
$totalChecked = 0
foreach ($full in $pathFiles) {
    $rel = $full.Substring($Root.Length).TrimStart('\', '/') -replace '\\', '/'
    $lines = @(Get-Content -LiteralPath $full -Encoding UTF8)
    $ok = 0
    for ($i = 0; $i -lt $lines.Count; $i++) {
        foreach ($m in ([regex]'`([^`\r\n]+)`').Matches($lines[$i])) {
            $tok = $m.Groups[1].Value.Trim()
            if ($tok -match '\s') { $tok = ($tok -split '\s+')[0] }
            if ($tok -eq '') { continue }
            if ($tok -match '[<>*?|"%\\]|://|\.\.\.|[\[\]{}]') { continue }
            if ($tok.StartsWith('..') -or $tok -match '^[A-Za-z]:' -or $tok.StartsWith('/')) { continue }
            $tok = $tok -replace ':\d+(-\d+)?$', ''
            if ($tok -notmatch '/') { continue }
            $known = $false
            foreach ($p in $knownPrefix) { if ($tok.StartsWith($p)) { $known = $true; break } }
            if (-not $known) { continue }
            if (-not ($tok.EndsWith('/') -or $tok -match '\.[A-Za-z0-9]{1,6}$')) { continue }
            $totalChecked++
            $checkPath = Join-Path $Root ($tok.TrimEnd('/'))
            if (Test-Path -LiteralPath $checkPath) {
                $ok++
            }
            else {
                $isAsset = $false
                foreach ($p in $assetPrefix) { if ($tok.StartsWith($p)) { $isAsset = $true; break } }
                if ($isAsset) {
                    Add-Warn ($rel + ':' + ($i + 1) + ' 反引号路径当前不存在：' + $tok + '（assets/、art_assets/ 会被清理/重建，只警告）')
                }
                else {
                    Add-Fail $rel ($i + 1) ('反引号里的项目路径不存在：' + $tok) ('改成实际路径，或把这段从反引号里拿掉（它不是路径）')
                }
            }
        }
    }
    if ($ok -gt 0) { Add-Pass ($rel + ' 反引号项目路径存在（' + $ok + ' 条）') }
}
if ($totalChecked -eq 0) { Add-Warn '没有扫到任何反引号项目路径（检查器的过滤规则可能太窄）' }
Write-Host ''

# ---------------------------------------------------------------- 5. 必读文档日期
$today = Get-Date
$datePattern = '(最后更新|最后验证)[：:]\s*(\d{4}-\d{2}-\d{2})'
foreach ($rel in @('AGENTS.md', 'doc/coding-principles.md', 'doc/glossary.md')) {
    $full = Join-Root $rel
    if (-not (Test-Path -LiteralPath $full)) { continue }
    $text = Get-Content -LiteralPath $full -Raw -Encoding UTF8
    $m = [regex]::Match($text, $datePattern)
    if (-not $m.Success) {
        Add-Warn ($rel + ' 没有「最后更新 / 最后验证：YYYY-MM-DD」，无法判断是否过期')
        continue
    }
    $stated = $m.Groups[2].Value
    $days = [int](($today.Date - [datetime]::ParseExact($stated, 'yyyy-MM-dd', $null).Date).TotalDays)
    if ($days -gt 30) {
        Add-Warn ($rel + ' 最后更新 ' + $stated + '，已 ' + $days + ' 天（>30 天），该核对了')
    }
    else {
        Add-Pass ($rel + ' 日期新鲜（' + $stated + '，' + $days + ' 天前）')
    }
}

# ---------------------------------------------------------------- SUMMARY
Write-Host ''
Write-Host ('[check] SUMMARY pass=' + $script:passCount + ' fail=' + $script:failCount)
if ($script:warnCount -gt 0) { Write-Host ('[check] WARN total=' + $script:warnCount + '（不影响退出码）') }

if ($script:failCount -eq 0) { exit 0 } else { exit 10 }
