# 五笔候选权重一键开关
# 用法：候选词调序工具.cmd（菜单）；自检：powershell -File 工具脚本\check.ps1
#   powershell -File weight_tool.ps1 on|off|status|apply|restore|clean [-Schema wubi] [-Kind 1|2|3] [-Force] [-NoDeploy]
# 所有路径都在运行时现找：Rime 用户目录来自注册表，小狼毫安装目录来自进程/磁盘/卸载表，不写死盘符和用户名。
param(
  [Parameter(Position = 0)][string]$Action = 'menu',
  [string]$Schema = 'wubi',
  [string]$Kind = '',
  [switch]$Force,
  [switch]$NoDeploy
)

$ErrorActionPreference = 'Stop'

$ScriptDir = $PSScriptRoot
if (-not $ScriptDir) { $ScriptDir = (Get-Location).Path }
# 工具根目录 = 脚本目录上一层：放着 候选词调序工具.cmd、临时权重.txt、备份、README.md
$ToolDir = Split-Path -Parent $ScriptDir
if (-not $ToolDir) { $ToolDir = $ScriptDir }
$PayloadDir = Join-Path $ScriptDir 'payload'
$BackupDir = Join-Path $ToolDir '备份'
# 运行时数据：<用户目录>\<本文件夹名>\临时权重.txt；文件夹改名后重新开启会自动跟随
$DirName = Split-Path -Leaf $ToolDir
$WeightsName = '临时权重.txt'

$LUA_BEGIN = '-- >>> wubi_tool BEGIN'
$LUA_END = '-- <<< wubi_tool END'
$YAML_BEGIN = '# >>> wubi_tool BEGIN'
$YAML_END = '# <<< wubi_tool END'
$MODULES = @('weight_boost')
# pin_order 兼容清理（0.2.0 起移除）：清旧标记与旧文件
$LEGACY_MODULES = @('pin_order')

. (Join-Path $PSScriptRoot 'common.ps1')


function Get-SchemaProcessors([string]$path) {
  if (-not (Test-Path -LiteralPath $path)) { return @() }
  $out = @()
  $inEngine = $false
  $inProc = $false
  foreach ($l in [System.IO.File]::ReadAllLines($path)) {
    if (-not $inEngine) { if ($l -match '^engine:\s*$') { $inEngine = $true }; continue }
    if ($l -match '^  processors:\s*$') { $inProc = $true; continue }
    if ($inProc) {
      if ($l -match '^\s*$' -or $l -match '^\s*#') { continue }
      if ($l -match '^    -\s*(.+?)\s*$') { $out += $Matches[1]; continue }
      if ($l -match '^\S') { break }
      if ($l -match '^  \S') { $inProc = $false; continue }
    }
  }
  return $out
}

function Remove-MarkedBlocks {
  param([string[]]$Lines)
  $marks = @($LUA_BEGIN, $YAML_BEGIN)
  foreach ($m in ($MODULES + $LEGACY_MODULES)) { $marks += ("-- >>> $m BEGIN"); $marks += ("# >>> $m BEGIN") }
  $out = New-Object System.Collections.Generic.List[string]
  $skip = $false
  foreach ($line in $Lines) {
    $t = $line.Trim()
    if (-not $skip) {
      $isBegin = $false
      foreach ($mk in $marks) { if ($t.StartsWith($mk)) { $isBegin = $true; break } }
      if ($isBegin) { $skip = $true; continue }
      $out.Add($line)
    } elseif ($t -match '^(#|--)\s*<<<\s*\S+\s*END') {
      $skip = $false
    }
  }
  while ($out.Count -gt 0 -and $out[$out.Count - 1].Trim() -eq '') { $out.RemoveAt($out.Count - 1) }
  return $out.ToArray()
}

function Write-Lines([string]$file, [string[]]$lines) {
  $text = ($lines -join "`n")
  if (-not $text.EndsWith("`n")) { $text += "`n" }
  [System.IO.File]::WriteAllText($file, $text, (New-Object System.Text.UTF8Encoding($false)))
}

function Set-LuaBlock([string]$userDir) {
  $file = Join-Path $userDir 'rime.lua'
  $lines = @()
  if (Test-Path -LiteralPath $file) { $lines = [System.IO.File]::ReadAllLines($file) }
  $lines = Remove-MarkedBlocks $lines
  $block = @(
    ($LUA_BEGIN + '（本工具自动写入，勿手改）'),
    'local _ok_wb, _wb = pcall(require, "weight_boost")',
    'if _ok_wb then',
    '	weight_boost = _wb',
    '	weight_boost_filter = _wb.filter',
    '	weight_boost_processor = _wb.processor',
    'end',
    $LUA_END,
    ''
  )
  Write-Lines $file (@($lines) + $block)
}

function Remove-LuaBlock([string]$userDir) {
  $file = Join-Path $userDir 'rime.lua'
  if (-not (Test-Path -LiteralPath $file)) { return }
  $lines = Remove-MarkedBlocks ([System.IO.File]::ReadAllLines($file))
  Write-Lines $file $lines
}

function Set-YamlBlock([string]$userDir, [string]$schema) {
  $file = Join-Path $userDir ($schema + '.custom.yaml')
  $lines = @()
  if (Test-Path -LiteralPath $file) { $lines = [System.IO.File]::ReadAllLines($file) }
  $lines = Remove-MarkedBlocks $lines
  if (-not ($lines | Where-Object { $_ -match '^patch:\s*$' })) { $lines += 'patch:' }

  $procs = Get-SchemaProcessors (Join-Path $userDir ($schema + '.schema.yaml'))
  $procs = @($procs | Where-Object { $_ -notmatch 'weight_boost_processor' })
  if ($procs.Count -eq 0) {
    $procs = @('ascii_composer', 'recognizer', 'key_binder', 'speller', 'punctuator', 'selector', 'navigator', 'express_editor')
  }
  $idx = -1
  foreach ($name in @('selector', 'navigator', 'express_editor')) {
    for ($i = 0; $i -lt $procs.Count; $i++) {
      if ($procs[$i] -eq $name) { $idx = $i; break }
    }
    if ($idx -ge 0) { break }
  }
  if ($idx -lt 0) { $idx = $procs.Count }
  $merged = @()
  for ($i = 0; $i -lt $procs.Count; $i++) {
    if ($i -eq $idx) { $merged += 'lua_processor@weight_boost_processor' }
    $merged += $procs[$i]
  }
  if ($idx -ge $procs.Count) { $merged += 'lua_processor@weight_boost_processor' }

  $block = @()
  $block += $YAML_BEGIN + '（本工具自动写入，勿手改；关闭工具即整块删除）'
  $block += '  # 候选权重：Ctrl+Shift+1~9 抬权重并上屏，Ctrl+Shift+Backspace 清除；规则见 <用户目录>/候选词调序工具/README.md'
  $block += '  engine/filters/+:'
  $block += '    - lua_filter@weight_boost_filter'
  $block += '  engine/processors:'
  foreach ($p in $merged) { $block += ('    - ' + $p) }
  $block += $YAML_END
  $block += ''

  Write-Lines $file (@($lines) + $block)
}

function Remove-YamlBlock([string]$userDir, [string]$schema) {
  $file = Join-Path $userDir ($schema + '.custom.yaml')
  if (-not (Test-Path -LiteralPath $file)) { return }
  $lines = Remove-MarkedBlocks ([System.IO.File]::ReadAllLines($file))
  Write-Lines $file $lines
}

function ConvertTo-LuaByteString([string]$s) {
  $bytes = [System.Text.Encoding]::GetEncoding(936).GetBytes($s)
  $sb = New-Object System.Text.StringBuilder
  foreach ($b in $bytes) { [void]$sb.Append('\' + [int]$b) }
  return ('"' + $sb.ToString() + '"')
}

function Install-Payload([string]$userDir) {
  $dest = Join-Path $userDir 'lua'
  if (-not (Test-Path -LiteralPath $dest)) { New-Item -ItemType Directory -Path $dest | Out-Null }
  foreach ($m in $MODULES) {
    $src = Join-Path $PayloadDir ($m + '.lua')
    if (-not (Test-Path -LiteralPath $src)) { $src = Join-Path $dest ($m + '.lua') }
    if (-not (Test-Path -LiteralPath $src)) { throw ('缺少载荷 ' + $m + '.lua') }
    $text = [System.IO.File]::ReadAllText($src, [System.Text.Encoding]::UTF8)
    if ($text.Contains('__DIR__')) {
      # 中文目录名写成 GBK 字节转义，librime-lua 的 io.open 才打得开
      $text = $text.Replace('__DIR__', (ConvertTo-LuaByteString $DirName))
      $text = $text.Replace('__FILE__', (ConvertTo-LuaByteString $WeightsName))
      Write-Lines (Join-Path $dest ($m + '.lua')) ($text -split "`n")
    } else {
      Copy-Item -LiteralPath $src -Destination (Join-Path $dest ($m + '.lua')) -Force
    }
  }
}

function Backup-FeatureFiles([string]$userDir, [string]$schema) {
  $configDir = Join-Path $BackupDir '配置备份'
  if (-not (Test-Path -LiteralPath $configDir)) { New-Item -ItemType Directory -Path $configDir -Force | Out-Null }
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $dir = Join-Path $configDir $stamp
  New-Item -ItemType Directory -Path $dir -Force | Out-Null
  $files = @(
    (Join-Path $userDir 'rime.lua'),
    (Join-Path $userDir ($schema + '.custom.yaml')),
    (Join-Path $userDir 'lua\weight_boost.lua')
  )
  foreach ($f in $files) {
    if (Test-Path -LiteralPath $f) { Copy-Item -LiteralPath $f -Destination $dir -Force }
  }
  return $dir
}

function Invoke-RestoreDict([string]$userDir, [string]$schema) {
  $dict = Join-Path $userDir ($schema + '.dict.yaml')
  $bakDir = Join-Path $BackupDir '词库备份'
  $baks = @()
  if (Test-Path -LiteralPath $bakDir) {
    $baks = @(Get-ChildItem -LiteralPath $bakDir -Filter (($schema + '.dict.yaml.*.bak')) -ErrorAction SilentlyContinue)
  }
  if ($baks.Count -eq 0) {
    $baks = @(Get-ChildItem -LiteralPath $ToolDir -Filter (($schema + '.dict.yaml.*.bak')) -ErrorAction SilentlyContinue)
  }
  $baks = $baks | Sort-Object LastWriteTime -Descending
  if (-not $baks -or $baks.Count -eq 0) {
    Write-Host ('没找到词库备份（' + $bakDir + '\' + $schema + '.dict.yaml.*.bak）') -ForegroundColor Yellow
    return
  }
  $latest = $baks | Select-Object -First 1
  Copy-Item -LiteralPath $latest.FullName -Destination $dict -Force
  Write-Host ('已用备份还原词库：' + $latest.Name) -ForegroundColor Green
  Write-Host ('备份时间：' + $latest.LastWriteTime)
}

function Invoke-CleanBackup([string]$kind, [switch]$Force) {
  $map = @{
    '1' = '配置备份'; '2' = '词库备份'; '3' = '载荷备份'
    '配置备份' = '配置备份'; '词库备份' = '词库备份'; '载荷备份' = '载荷备份'
  }
  $name = $map[$kind]
  if (-not $name) {
    Write-Host '要清理哪一类备份？1 配置备份 / 2 词库备份 / 3 载荷备份' -ForegroundColor Yellow
    return
  }
  # 只动 备份\<这三类> 里面的东西，三个分类文件夹本身留着
  $dir = Join-Path $BackupDir $name
  if (-not (Test-Path -LiteralPath $dir)) {
    Write-Host ('没有这个备份文件夹：' + $dir) -ForegroundColor Yellow
    return
  }
  $items = @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)
  if ($items.Count -eq 0) {
    Write-Host ('「' + $name + '」已经是空的，不用清理') -ForegroundColor Yellow
    return
  }
  Write-Host ('「' + $name + '」里有 ' + $items.Count + ' 项：')
  foreach ($it in $items) {
    $tag = if ($it.PSIsContainer) { '\' } else { '' }
    Write-Host ('  ' + $it.Name + $tag)
  }
  Write-Host ('位置：' + $dir)
  if (-not $Force) {
    $ans = Read-Host '确认删除以上全部内容？分类文件夹会保留（y/N）'
    if ($ans -notmatch '^[yY]') { Write-Host '取消，什么都没删'; return }
  }
  $done = 0
  foreach ($it in $items) {
    try {
      Remove-Item -LiteralPath $it.FullName -Recurse -Force -ErrorAction Stop
      $done++
    } catch {
      Write-Host ('删不掉：' + $it.Name + ' —— ' + $_.Exception.Message) -ForegroundColor Yellow
    }
  }
  Write-Host ('已清理 ' + $done + ' 项，「' + $name + '」文件夹保留') -ForegroundColor Green
}

function Get-OnState([string]$userDir, [string]$schema) {
  $luaOk = Test-Path -LiteralPath (Join-Path $userDir 'lua\weight_boost.lua')
  $rimeFile = Join-Path $userDir 'rime.lua'
  $rimeOk = $false
  if (Test-Path -LiteralPath $rimeFile) {
    $rimeOk = [bool](Select-String -LiteralPath $rimeFile -SimpleMatch $LUA_BEGIN -Quiet)
  }
  $yamlFile = Join-Path $userDir ($schema + '.custom.yaml')
  $yamlOk = $false
  if (Test-Path -LiteralPath $yamlFile) {
    $yamlOk = [bool](Select-String -LiteralPath $yamlFile -SimpleMatch $YAML_BEGIN -Quiet)
  }
  return ($luaOk -and $rimeOk -and $yamlOk)
}

function Show-Status {
  $userDir = Get-RimeUserDir
  $weasel = Get-WeaselDir
  $on = Get-OnState $userDir $Schema
  Write-Host ''
  Write-Host '── 候选词调序工具 状态 ──'
  Write-Host ('工具目录 ：' + $ToolDir)
  Write-Host ('用户目录 ：' + $userDir)
  Write-Host ('小狼毫   ：' + $(if ($weasel) { $weasel } else { '没找到（只影响自动部署）' }))
  Write-Host ('方案     ：' + $Schema + '.schema.yaml')
  Write-Host ('开关状态 ：' + $(if ($on) { '已开启' } else { '已关闭' })) -ForegroundColor $(if ($on) { 'Green' } else { 'Yellow' })
  $srv = (Get-Process -Name 'WeaselServer' -ErrorAction SilentlyContinue) -ne $null
  Write-Host ('输入法进程：' + $(if ($srv) { '运行中' } else { '没在跑' }))
  $wfile = Join-Path $ToolDir $WeightsName
  if (Test-Path -LiteralPath $wfile) {
    $n = @([System.IO.File]::ReadAllLines($wfile) | Where-Object { $_.Trim() -ne '' -and -not $_.Trim().StartsWith('#') }).Count
    Write-Host ('权重表   ：' + $wfile + '（' + $n + ' 条）')
  } else {
    Write-Host ('权重表   ：还没有（先用 Ctrl+Shift+数字 改几个词）')
  }
  Write-Host ''
}

function Enable-Tool {
  $userDir = Get-RimeUserDir
  $weasel = Get-WeaselDir
  $bk = Backup-FeatureFiles $userDir $Schema
  Install-Payload $userDir
  Set-LuaBlock $userDir
  Set-YamlBlock $userDir $Schema
  Write-Host ('已装载荷 + 写配置块，原文件备份在：' + $bk) -ForegroundColor Green
  if ($NoDeploy) { Write-Host '按 -NoDeploy 跳过部署'; return }
  if (-not $weasel) { Write-Host '没找到小狼毫，请手动「重新部署」一次' -ForegroundColor Yellow; return }
  Write-Host '正在部署并重启输入法…'
  if (Invoke-Redeploy $weasel) { Write-Host '开启完成，去打个词试试' -ForegroundColor Green }
  else { Write-Host '部署完成但 WeaselServer 没起来，手动运行一次 WeaselServer.exe' -ForegroundColor Yellow }
}

function Disable-Tool {
  $userDir = Get-RimeUserDir
  $weasel = Get-WeaselDir
  $bk = Backup-FeatureFiles $userDir $Schema
  Remove-LuaBlock $userDir
  Remove-YamlBlock $userDir $Schema
  foreach ($m in $MODULES) {
    $f = Join-Path $userDir ('lua\' + $m + '.lua')
    if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force }
  }
  # pin_order 兼容清理（0.2.0 起移除）：删旧 lua、调序表先归档到 备份\载荷备份
  $legacyLua = Join-Path $userDir 'lua\pin_order.lua'
  if (Test-Path -LiteralPath $legacyLua) { Remove-Item -LiteralPath $legacyLua -Force }
  $legacyData = Join-Path $userDir 'pin_order.txt'
  if (Test-Path -LiteralPath $legacyData) {
    $legacyDir = Join-Path $BackupDir '载荷备份'
    if (-not (Test-Path -LiteralPath $legacyDir)) { New-Item -ItemType Directory -Path $legacyDir -Force | Out-Null }
    $keep = Join-Path $legacyDir ('pin_order.txt.' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.bak')
    Copy-Item -LiteralPath $legacyData -Destination $keep -Force
    Remove-Item -LiteralPath $legacyData -Force
  }
  Write-Host ('已删除配置块和 lua 载荷，原文件备份在：' + $bk) -ForegroundColor Green
  Write-Host '临时权重.txt 的数据保留，没动'
  if ($NoDeploy) { Write-Host '按 -NoDeploy 跳过部署'; return }
  if (-not $weasel) { Write-Host '没找到小狼毫，请手动「重新部署」一次' -ForegroundColor Yellow; return }
  Write-Host '正在部署并重启输入法…'
  if (Invoke-Redeploy $weasel) { Write-Host '关闭完成，候选顺序恢复词库原样' -ForegroundColor Green }
  else { Write-Host '部署完成但 WeaselServer 没起来，手动运行一次 WeaselServer.exe' -ForegroundColor Yellow }
}

switch ($Action.ToLower()) {
  'on' { Enable-Tool }
  'off' { Disable-Tool }
  'status' { Show-Status }
  'apply' {
    $ap = Join-Path $ScriptDir 'apply_weights.ps1'
    if (-not (Test-Path -LiteralPath $ap)) { Write-Host '缺少 apply_weights.ps1' -ForegroundColor Red; exit 1 }
    $userDir = Get-RimeUserDir
    $apArgs = @{}
    $dict = Join-Path $userDir ($Schema + '.dict.yaml')
    if (Test-Path -LiteralPath $dict) { $apArgs['DictPath'] = $dict }
    if ($NoDeploy) { $apArgs['NoDeploy'] = $true }
    & $ap @apArgs
  }
  'restore' { Invoke-RestoreDict (Get-RimeUserDir) $Schema }
  'clean' { Invoke-CleanBackup $Kind $Force }
  default {
    Show-Status
    Write-Host '可用操作：on（开启）/ off（关闭）/ status（查看开启状态）/ apply（权重写回词库）/ restore（还原词库）'
    Write-Host '          clean（清理备份，加 -Kind 1|2|3，或 -Force 跳过确认）'
  }
}
