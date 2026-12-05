# 把工具目录里的「临时权重.txt」写回词库 wubi.dict.yaml（第三列权重），并重新部署
# 用法：菜单 4；或 powershell -File 工具脚本\apply_weights.ps1 [-NoDeploy]
param(
  [switch]$NoDeploy,
  [string]$UserDir = '',
  [string]$DictPath = ''
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'common.ps1')

if (-not $UserDir) { $UserDir = Get-RimeUserDir }
if (-not $DictPath) { $DictPath = Join-Path $UserDir 'wubi.dict.yaml' }
# 数据在脚本上一层的工具目录：临时权重.txt；备份写 <工具目录>\备份\词库备份
$root = Split-Path -Parent $PSScriptRoot
if (-not $root -or -not (Test-Path -LiteralPath $root)) { $root = $PSScriptRoot }
$weightsFile = Join-Path $root '临时权重.txt'
$bakDir = Join-Path $root '备份\词库备份'
if (-not (Test-Path -LiteralPath $bakDir)) { New-Item -ItemType Directory -Path $bakDir -Force | Out-Null }

Write-Host ('权重表：' + $weightsFile)
Write-Host ('词　库：' + $DictPath)

if (-not (Test-Path -LiteralPath $DictPath)) {
  Write-Host '找不到词库文件，什么也没做' -ForegroundColor Red
  exit 1
}
if (-not (Test-Path -LiteralPath $weightsFile)) {
  Write-Host '还没有「临时权重.txt」（先用 Ctrl+Shift+数字 改几个词的权重）' -ForegroundColor Yellow
  exit 0
}

$want = @{}
foreach ($line in [System.IO.File]::ReadAllLines($weightsFile)) {
  $t = $line.Trim()
  if ($t -eq '' -or $t.StartsWith('#')) { continue }
  $parts = $t -split "`t"
  if ($parts.Count -ge 3 -and $parts[2] -match '^\d+$') {
    $want[$parts[0] + '|' + $parts[1]] = [int]$parts[2]
  }
}
if ($want.Count -eq 0) {
  Write-Host '权重表是空的，没什么可写回' -ForegroundColor Yellow
  exit 0
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$bak = Join-Path $bakDir ('wubi.dict.yaml.' + $stamp + '.bak')
Copy-Item -LiteralPath $DictPath -Destination $bak -Force
Write-Host ('备份：' + $bak)

$lines = [System.IO.File]::ReadAllLines($DictPath)
$changed = 0
$hit = @{}
for ($i = 0; $i -lt $lines.Length; $i++) {
  $line = $lines[$i]
  if ($line.Length -eq 0 -or $line.StartsWith('#')) { continue }
  if ($line -notmatch "`t") { continue }
  $f = $line -split "`t"
  if ($f.Count -ge 3 -and $f[2] -match '^\d+$') {
    $key = $f[1] + '|' + $f[0]
    if ($want.ContainsKey($key)) {
      $hit[$key] = $true
      if ([int]$f[2] -ne $want[$key]) {
        $f[2] = [string]$want[$key]
        $lines[$i] = ($f -join "`t")
        $changed++
      }
    }
  }
}

[System.IO.File]::WriteAllLines($DictPath, $lines, (New-Object System.Text.UTF8Encoding($false)))
Write-Host ('写入完成，改了 ' + $changed + ' 条词条的权重')

$miss = @()
foreach ($k in $want.Keys) {
  if (-not $hit.ContainsKey($k)) { $miss += $k }
}
if ($miss.Count -gt 0) {
  Write-Host ('有 ' + $miss.Count + ' 条在词库里找不到（可能是自造词，权重以运行时的为准）：') -ForegroundColor Yellow
  foreach ($m in $miss) { Write-Host ('  ' + ($m -replace '\|', '  ')) }
}

if ($NoDeploy) {
  Write-Host '已按 -NoDeploy 跳过部署'
  exit 0
}

$weasel = Get-WeaselDir
if (-not $weasel) {
  Write-Host '没找到小狼毫安装目录，请手动「重新部署」一次让小狼毫重新编译词库' -ForegroundColor Yellow
  exit 0
}
Write-Host ('小狼毫：' + $weasel)
Write-Host ''
Write-Host '正在重新部署并重启输入法…'
if (Invoke-Redeploy $weasel) {
  Write-Host '搞定，新权重已经进词库，去打个词看看' -ForegroundColor Green
} else {
  Write-Host '部署完了，但 WeaselServer 没起来，手动运行一下 WeaselServer.exe' -ForegroundColor Yellow
}
