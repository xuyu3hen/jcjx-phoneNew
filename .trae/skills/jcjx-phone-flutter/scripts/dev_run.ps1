<#
.SYNOPSIS
  Flutter 手持机项目的自动运行与调试入口：起应用、抓日志、看状态、停应用。

.DESCRIPTION
  面向无 IDE 的自动化调试：清空 logcat → 冷启动应用 → 按进程 PID 抓 logcat 到 tmp/logs，
  再用 pull_logs.ps1 拉 AppLogSink 落盘日志。所有日志都落文件，AI 直接读文件定位。

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\dev_run.ps1 -Action devices
  列出设备与已安装的 jcjx 包版本

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\dev_run.ps1 -Action launch -Flavor env_dev
  清日志并冷启动，logcat 落 tmp\logs

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\dev_run.ps1 -Action logs -Tail 100
  拉落盘日志并打印最新文件最后 100 行

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\dev_run.ps1 -Action flutter -Flavor env_dev
  前台起交互式会话，支持 r 热重载 / R 热重启

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\dev_run.ps1 -Action launch -DryRun
  只打印将执行的命令，不动设备
#>
[CmdletBinding()]
param(
  [ValidateSet('devices', 'status', 'launch', 'stop', 'logs', 'flutter')]
  [string]$Action = 'status',

  [ValidateSet('env_dev', 'env_test', 'env_release')]
  [string]$Flavor = 'env_dev',

  # 指定包名，默认按 flavor 自动识别（含 .debug 调试包）
  [string]$Package,

  [string]$Serial,

  # logs 动作打印的行数
  [int]$Tail = 60,

  [switch]$DryRun
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

$packages = @{
  env_dev     = 'com.jcjx_phone_dev'
  env_test    = 'com.jcjx_phone_test'
  env_release = 'com.jcjx_phone_release'
}
$entries = @{
  env_dev     = 'lib/main_env_dev.dart'
  env_test    = 'lib/main_env_test.dart'
  env_release = 'lib/main_env_release.dart'
}

# ---------- 定位项目根 ----------
$projectRoot = $null
$probe = $PSScriptRoot
for ($i = 0; $i -lt 8 -and $probe; $i++) {
  if (Test-Path (Join-Path $probe 'pubspec.yaml')) { $projectRoot = $probe; break }
  $probe = Split-Path $probe -Parent
}
if (-not $projectRoot) { $projectRoot = (Get-Location).Path }

$logDir = Join-Path $projectRoot 'tmp\logs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

# ---------- adb ----------
function Get-AdbPath {
  $cmd = Get-Command adb -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $sdkAdb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
  if (Test-Path $sdkAdb) { return $sdkAdb }
  throw '未找到 adb：请安装 Android SDK platform-tools，或把 adb 加入 PATH。'
}
$adb = Get-AdbPath

# ---------- 设备 ----------
function Get-DeviceList {
  $list = @()
  foreach ($line in (& $adb devices)) {
    if ($line -match '^(\S+)\s+device(\s|$)') { $list += $Matches[1] }
  }
  return $list
}

function Resolve-Serial([switch]$AllowMissing) {
  if ($Serial) { return $Serial }
  $list = @(Get-DeviceList)
  if ($list.Count -eq 0) {
    if ($AllowMissing -and $DryRun) { return '<device>' }
    throw '没有已连接的设备：请用 USB 连接手持机并开启 USB 调试。'
  }
  if ($list.Count -eq 1) { return $list[0] }
  throw "检测到多台设备（$($list -join ', ')），请用 -Serial 指定。"
}

function Invoke-Adb([string]$device, [string[]]$arguments) {
  if ($DryRun) {
    Write-Host "  adb -s $device $($arguments -join ' ')" -ForegroundColor DarkGray
    return ''
  }
  return (& $adb -s $device @arguments)
}

# ---------- 解析实际安装的包名 ----------
function Resolve-Package([string]$device) {
  if ($Package) { return $Package }
  $base = $packages[$Flavor]
  if ($DryRun) { return $base }

  $installed = Invoke-Adb $device @('shell', 'pm', 'list', 'packages')
  foreach ($candidate in @("$base.debug", $base)) {
    if ($installed -match [regex]::Escape("package:$candidate")) { return $candidate }
  }
  return $base
}

# ---------- 动作 ----------
function Show-Devices {
  $list = @(Get-DeviceList)
  if ($list.Count -eq 0) {
    Write-Host '没有已连接的设备' -ForegroundColor Yellow
    return
  }
  foreach ($device in $list) {
    Write-Host "设备：$device" -ForegroundColor Cyan
    $installed = Invoke-Adb $device @('shell', 'pm', 'list', 'packages')
    $found = $installed | Select-String -Pattern 'jcjx' | ForEach-Object { ($_ -split ':')[-1].Trim() }
    if (-not $found) {
      Write-Host '  未安装 jcjx 相关包'
      continue
    }
    foreach ($pkg in $found) {
      $dump = Invoke-Adb $device @('shell', 'dumpsys', 'package', $pkg)
      $version = ($dump | Select-String 'versionName=' | Select-Object -First 1)
      $verText = if ($version) { ($version.ToString() -split '\s+') | Where-Object { $_ -like 'versionName=*' } | Select-Object -First 1 } else { '' }
      Write-Host "  $pkg  $verText"
    }
  }
}

function Show-Status([string]$device) {
  $pkg = Resolve-Package $device
  Write-Host "包名：$pkg" -ForegroundColor Cyan
  $pidValue = Invoke-Adb $device @('shell', 'pidof', $pkg)
  if ($pidValue) {
    Write-Host "进程：运行中 (pid=$($pidValue.ToString().Trim()))" -ForegroundColor Green
  } else {
    Write-Host '进程：未运行' -ForegroundColor Yellow
  }
  $focus = Invoke-Adb $device @('shell', 'dumpsys', 'window') | Select-String 'mCurrentFocus' | Select-Object -First 1
  if ($focus) { Write-Host "前台：$($focus.ToString().Trim())" }

  $pidFile = Join-Path $logDir "logcat_$Flavor.pid"
  if (Test-Path $pidFile) {
    $logPid = (Get-Content $pidFile | Select-Object -First 1)
    $alive = Get-Process -Id $logPid -ErrorAction SilentlyContinue
    if ($alive) { Write-Host "logcat 抓取：运行中 (pid=$logPid)" } else { Write-Host 'logcat 抓取：已停止' }
  }
}

function Start-Launch([string]$device) {
  $pkg = Resolve-Package $device
  $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
  $logFile = Join-Path $logDir "logcat_${Flavor}_$stamp.log"
  $pidFile = Join-Path $logDir "logcat_$Flavor.pid"

  Write-Host "启动 $pkg（$Flavor）" -ForegroundColor Cyan
  Invoke-Adb $device @('logcat', '-c') | Out-Null
  Invoke-Adb $device @('shell', 'monkey', '-p', $pkg, '-c', 'android.intent.category.LAUNCHER', '1') | Out-Null

  if ($DryRun) {
    Write-Host "  将把 logcat 写入：$logFile" -ForegroundColor DarkGray
    return
  }

  Start-Sleep -Seconds 3
  $appPid = (& $adb -s $device shell pidof $pkg)
  $appPid = if ($appPid) { $appPid.ToString().Trim() } else { '' }

  if ($appPid) {
    Write-Host "应用已启动 (pid=$appPid)，按进程抓 logcat" -ForegroundColor Green
    $proc = Start-Process -FilePath $adb `
      -ArgumentList @('-s', $device, 'logcat', '-v', 'time', "--pid=$appPid") `
      -RedirectStandardOutput $logFile -WindowStyle Hidden -PassThru
  } else {
    Write-Host '[WARN] 未取到进程号，退化为按 tag 抓取（flutter / AndroidRuntime）' -ForegroundColor Yellow
    $proc = Start-Process -FilePath $adb `
      -ArgumentList @('-s', $device, 'logcat', '-v', 'time', '-s', 'flutter:I', 'AndroidRuntime:E') `
      -RedirectStandardOutput $logFile -WindowStyle Hidden -PassThru
  }

  Set-Content -Path $pidFile -Value $proc.Id -Encoding UTF8
  Write-Host "logcat 已在后台写入：$logFile" -ForegroundColor Green
  Write-Host '复现问题后执行 -Action logs 读取日志；结束调试务必执行 -Action stop' -ForegroundColor Cyan
}

function Stop-Run([string]$device) {
  $pkg = Resolve-Package $device
  $pidFile = Join-Path $logDir "logcat_$Flavor.pid"

  if (Test-Path $pidFile) {
    $logPid = Get-Content $pidFile | Select-Object -First 1
    if ($logPid) {
      if ($DryRun) {
        Write-Host "  将结束 logcat 进程 $logPid" -ForegroundColor DarkGray
      } else {
        Stop-Process -Id $logPid -Force -ErrorAction SilentlyContinue
        Write-Host "已结束 logcat 进程 $logPid" -ForegroundColor Green
      }
    }
    if (-not $DryRun) { Remove-Item $pidFile -Force -ErrorAction SilentlyContinue }
  } else {
    Write-Host '未发现 logcat 抓取进程' -ForegroundColor DarkGray
  }

  Invoke-Adb $device @('shell', 'am', 'force-stop', $pkg) | Out-Null
  if ($DryRun) {
    Write-Host "  将强停 $pkg" -ForegroundColor DarkGray
  } else {
    Write-Host "已强停 $pkg" -ForegroundColor Green
  }
}

function Show-Logs([string]$device) {
  $pullScript = Join-Path $projectRoot 'tools\pull_logs.ps1'
  if ((Test-Path $pullScript) -and -not $DryRun) {
    Write-Host '拉取 AppLogSink 落盘日志...' -ForegroundColor Cyan
    try {
      & $pullScript -Serial $device | Out-Null
    } catch {
      Write-Host "[WARN] pull_logs 执行失败：$($_.Exception.Message)" -ForegroundColor Yellow
    }
  } elseif ($DryRun) {
    Write-Host "  将执行：pwsh tools\pull_logs.ps1 -Serial $device" -ForegroundColor DarkGray
  }

  $latest = Get-ChildItem $logDir -Recurse -File -Filter *.log -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if (-not $latest) {
    Write-Host "tmp\logs 下暂无日志文件" -ForegroundColor Yellow
    return
  }

  Write-Host ''
  Write-Host "最新日志：$($latest.FullName)" -ForegroundColor Cyan
  Write-Host "----- 最后 $Tail 行 -----" -ForegroundColor DarkGray
  Get-Content $latest.FullName -Tail $Tail
}

function Start-Flutter([string]$device) {
  $entry = $entries[$Flavor]
  $flutterArgs = @('run', '-t', $entry, '--flavor', $Flavor, '-d', $device)
  if ($DryRun) {
    Write-Host "  flutter $($flutterArgs -join ' ')" -ForegroundColor DarkGray
    return
  }
  Write-Host '前台交互式会话：r 热重载 / R 热重启 / q 退出' -ForegroundColor Cyan
  & flutter @flutterArgs
}

# ---------- 执行 ----------
$device = Resolve-Serial -AllowMissing
if ($Action -ne 'devices') {
  Write-Host "设备：$device" -ForegroundColor Cyan
}

switch ($Action) {
  'devices' { Show-Devices }
  'status' { Show-Status $device }
  'launch' { Start-Launch $device }
  'stop' { Stop-Run $device }
  'logs' { Show-Logs $device }
  'flutter' { Start-Flutter $device }
}
