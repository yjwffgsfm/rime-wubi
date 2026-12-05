# 共用运行时函数：由 weight_tool.ps1 与 apply_weights.ps1 点引用（. common.ps1）
# 只放「怎么找到 Rime / 怎么部署」这类两个入口都要用的东西，安装逻辑不放这里。

function Get-RimeUserDir {
  $p = (Get-ItemProperty 'HKCU:\Software\Rime\Weasel' -Name RimeUserDir -ErrorAction SilentlyContinue).RimeUserDir
  if ($p -and (Test-Path -LiteralPath $p)) { return $p }
  return (Join-Path $env:APPDATA 'Rime')
}

function Get-WeaselDir {
  $proc = Get-CimInstance Win32_Process -Filter "Name='WeaselServer.exe'" -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($proc -and $proc.ExecutablePath) {
    $d = Split-Path -Parent $proc.ExecutablePath
    if (Test-Path -LiteralPath (Join-Path $d 'WeaselDeployer.exe')) { return $d }
  }
  $roots = @()
  foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs'))) {
    if ($base) { $roots += (Join-Path $base 'Rime') }
  }
  foreach ($drv in [System.IO.DriveInfo]::GetDrives()) {
    if ($drv.DriveType -ne 'Fixed' -or -not $drv.IsReady) { continue }
    $roots += (Join-Path $drv.Name 'Program Files\Rime')
    $roots += (Join-Path $drv.Name 'Program Files (x86)\Rime')
    $roots += (Join-Path $drv.Name 'Rime')
  }
  foreach ($r in ($roots | Select-Object -Unique)) {
    if (-not (Test-Path -LiteralPath $r)) { continue }
    $hit = Get-ChildItem -LiteralPath $r -Filter 'WeaselDeployer.exe' -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($hit) { return (Split-Path -Parent $hit.FullName) }
  }
  $hives = @(
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
  )
  foreach ($h in $hives) {
    if (-not (Test-Path $h)) { continue }
    $hit = Get-ChildItem $h -ErrorAction SilentlyContinue |
      ForEach-Object { Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue } |
      Where-Object { $_.DisplayName -match '小狼毫|Weasel' -and $_.InstallLocation } |
      Select-Object -First 1
    if ($hit -and (Test-Path -LiteralPath (Join-Path $hit.InstallLocation 'WeaselDeployer.exe'))) {
      return $hit.InstallLocation
    }
  }
  return ''
}

function Invoke-Redeploy([string]$weasel) {
  if (-not $weasel) { return $false }
  $deployer = Join-Path $weasel 'WeaselDeployer.exe'
  if (-not (Test-Path -LiteralPath $deployer)) { return $false }
  Get-Process -Name 'WeaselDeployer' -ErrorAction SilentlyContinue | Stop-Process -Force
  Start-Sleep -Milliseconds 700
  # WeaselDeployer 直接 Start-Process 会弹「方案选单设定」而不部署，必须经 cmd 跑批处理
  $bat = Join-Path $env:TEMP ('wb_deploy_' + [guid]::NewGuid().ToString('N') + '.bat')
  $lines = @('@echo off', ('cd /d "' + $weasel + '"'), ('"' + $deployer + '" /deploy'))
  [System.IO.File]::WriteAllText($bat, ([string]::Join("`r`n", $lines) + "`r`n"), [System.Text.Encoding]::Default)
  try {
    $proc = Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', ('"' + $bat + '"') -PassThru -WindowStyle Hidden
    if (-not $proc.WaitForExit(90000)) { try { $proc.Kill() } catch { } }
  } finally {
    Remove-Item $bat -Force -ErrorAction SilentlyContinue
  }
  Get-Process -Name 'WeaselServer' -ErrorAction SilentlyContinue | Stop-Process -Force
  Start-Sleep -Milliseconds 900
  $exe = Join-Path $weasel 'WeaselServer.exe'
  if (Test-Path -LiteralPath $exe) {
    Start-Process -FilePath $exe -WorkingDirectory $weasel
    Start-Sleep -Milliseconds 1600
  }
  return ((Get-Process -Name 'WeaselServer' -ErrorAction SilentlyContinue) -ne $null)
}
