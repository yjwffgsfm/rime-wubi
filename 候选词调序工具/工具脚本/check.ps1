# 工程护栏自检：编码 / 行尾 / lua 配平 / 冒烟
# 用法：powershell -File 工具脚本\check.ps1 ；退出码 0 表示全绿
$ErrorActionPreference = 'Stop'

$ScriptDir = $PSScriptRoot
$Root = Split-Path -Parent $ScriptDir
$Fail = 0

function Check([string]$Name, [bool]$Ok, [string]$Detail) {
  if ($Ok) {
    Write-Host ('PASS  ' + $Name) -ForegroundColor Green
  } else {
    Write-Host ('FAIL  ' + $Name + '  ' + $Detail) -ForegroundColor Red
    $script:Fail++
  }
}

function Warn([string]$Name, [string]$Detail) {
  Write-Host ('WARN  ' + $Name + '  ' + $Detail) -ForegroundColor Yellow
}

# 1) .ps1 必须带 UTF-8 BOM（无 BOM 时中文注释会按 ANSI 解码并吃掉换行）
foreach ($f in Get-ChildItem -LiteralPath $ScriptDir -Filter '*.ps1') {
  $b = [System.IO.File]::ReadAllBytes($f.FullName)
  $ok = ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
  Check ('BOM  ' + $f.Name) $ok '缺少 UTF-8 BOM'
}

# 2) .cmd 必须是 GBK 且 CRLF
foreach ($f in Get-ChildItem -LiteralPath $Root -Filter '*.cmd') {
  $b = [System.IO.File]::ReadAllBytes($f.FullName)
  $isUtf8Bom = ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
  $gbkOk = $true
  try { [void][System.Text.Encoding]::GetEncoding(936).GetString($b) } catch { $gbkOk = $false }
  $crlf = ([regex]::Matches([System.Text.Encoding]::GetEncoding(936).GetString($b), "`r`n")).Count
  $lf = ([regex]::Matches([System.Text.Encoding]::GetEncoding(936).GetString($b), "`n")).Count
  Check ('GBK  ' + $f.Name) ($gbkOk -and -not $isUtf8Bom) '带 BOM 或不是 GBK'
  Check ('CRLF ' + $f.Name) ($crlf -eq $lf) '存在裸 LF'
}

# 3) .cmd 的 goto / call 目标必须存在
foreach ($f in Get-ChildItem -LiteralPath $Root -Filter '*.cmd') {
  $text = [System.Text.Encoding]::GetEncoding(936).GetString([System.IO.File]::ReadAllBytes($f.FullName))
  $labels = @([regex]::Matches($text, '(?m)^\s*:([A-Za-z0-9_]+)') | ForEach-Object { $_.Groups[1].Value.ToLower() })
  $targets = @()
  $targets += @([regex]::Matches($text, '(?im)^\s*goto\s+([A-Za-z0-9_]+)') | ForEach-Object { $_.Groups[1].Value.ToLower() })
  $targets += @([regex]::Matches($text, '(?im)^\s*call\s+:([A-Za-z0-9_]+)') | ForEach-Object { $_.Groups[1].Value.ToLower() })
  $missing = @($targets | Where-Object { $labels -notcontains $_ } | Select-Object -Unique)
  Check ('LABEL ' + $f.Name) ($missing.Count -eq 0) ('未定义标签: ' + ($missing -join ','))
}

# 3) lua 块配平（function/if/for/while/repeat/do 与 end/until）
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $ScriptDir 'payload') -Filter '*.lua') {
  $code = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
  $code = [regex]::Replace($code, '(?s)--\[(=*)\[.*?\]\1\]', '')
  $code = [regex]::Replace($code, '--[^\n]*', '')
  $code = [regex]::Replace($code, '"(?:\\.|[^"\\])*"', '""')
  $code = [regex]::Replace($code, "'(?:\\.|[^'\\])*'", "''")
  # Lua 里每个 for/while 必定带一个 do，所以开块数 = function + if + repeat + do
  $fn = ([regex]::Matches($code, '\bfunction\b')).Count
  $if = ([regex]::Matches($code, '\bif\b')).Count
  $rp = ([regex]::Matches($code, '\brepeat\b')).Count
  $do = ([regex]::Matches($code, '\bdo\b')).Count
  $end = ([regex]::Matches($code, '\bend\b')).Count
  $un = ([regex]::Matches($code, '\buntil\b')).Count
  $balance = ($fn + $if + $rp + $do) - ($end + $un)
  Check ('LUA  ' + $f.Name) ($balance -eq 0) ('块不平衡 ' + $balance)
}

# 4) 叙述词回潮检查（只提示，不判失败；命中后人工复核）
$blacklist = @('旧版', '曾经', '后来', '以前', '原先', '待删', 'HACK', 'FIXME', 'XXX')
$scan = @()
$scan += Get-ChildItem -LiteralPath $ScriptDir -Filter '*.ps1' -File
$scan += Get-ChildItem -LiteralPath (Join-Path $ScriptDir 'payload') -Filter '*.lua' -File
$scan += Get-ChildItem -LiteralPath $Root -Filter 'README.md' -File
$scan += Get-ChildItem -LiteralPath $Root -Filter '*.cmd' -File
foreach ($f in $scan) {
  if ($f.Name -eq 'check.ps1') { continue }
  $text = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
  foreach ($w in $blacklist) {
    if ($text.Contains($w)) { Warn ($f.Name + ' 含叙述词') $w }
  }
}

# 5) 冒烟：status 能跑出状态标题
$out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $ScriptDir 'weight_tool.ps1') status 2>&1 | Out-String
Check 'SMOKE status' ($out -match '开关状态') 'status 没输出预期内容'

if ($Fail -eq 0) {
  Write-Host ''
  Write-Host '全部通过' -ForegroundColor Green
} else {
  Write-Host ''
  Write-Host ('失败 ' + $Fail + ' 项') -ForegroundColor Red
}
exit $Fail
