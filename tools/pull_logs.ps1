<#
.SYNOPSIS
  拉取手持机上的接口/异常日志到项目 tmp/logs，供直接检索定位（无需再复制调试控制台）。

.EXAMPLE
  pwsh tools\pull_logs.ps1
  自动识别已安装的 jcjx 包并拉取全部日志

.EXAMPLE
  pwsh tools\pull_logs.ps1 -Tail 80
  拉取后直接查看最新日志文件的最后 80 行

.EXAMPLE
  pwsh tools\pull_logs.ps1 -Package com.jcjx_phone_dev.debug
  只拉取指定包（flutter run 调试包）
#>
[CmdletBinding()]
param(
  [string]$Package,
  [string]$Serial,
  [int]$Tail = 0,
  [string]$OutDir = (Join-Path $PSScriptRoot '..\tmp\logs')
)

$ErrorActionPreference = 'Stop'

function Get-AdbPath {
  $cmd = Get-Command adb -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $sdkAdb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
  if (Test-Path $sdkAdb) { return $sdkAdb }
  throw '未找到 adb：请安装 Android SDK platform-tools，或把 adb 加入 PATH。'
}

$adb = Get-AdbPath

# ---------- 选择设备 ----------
$devices = @()
foreach ($line in (& $adb devices)) {
  if ($line -match '^(\S+)\s+device(\s|$)') { $devices += $Matches[1] }
}
if ($devices.Count -eq 0) {
  throw '未检测到已连接设备：请确认 USB 已连接、设备已开启 USB 调试并授权本机。'
}
$target = $Serial
if (-not $target) {
  $target = $devices[0]
  if ($devices.Count -gt 1) {
    Write-Warning "检测到多台设备，默认使用 $target；可用 -Serial 指定。在线设备: $($devices -join ', ')"
  }
}
if ($devices -notcontains $target) {
  throw "设备 $target 不在线，当前在线: $($devices -join ', ')"
}

function Invoke-Adb {
  param([string[]]$AdbArgs)
  & $adb -s $target @AdbArgs
}

# ---------- 目标包 ----------
$installed = @()
foreach ($line in (Invoke-Adb @('shell', 'pm', 'list', 'packages'))) {
  if ($line -match '^package:(.+)$') { $installed += $Matches[1].Trim() }
}
$packages = if ($Package) { @($Package) } else { @($installed | Where-Object { $_ -like '*jcjx*' }) }
if ($packages.Count -eq 0) {
  throw '未找到 jcjx 相关安装包，可用 -Package 指定包名。'
}

# ---------- 逐包拉取 ----------
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$pulled = @()

foreach ($pkg in $packages) {
  if ($installed -notcontains $pkg) {
    Write-Warning "[跳过] $pkg 未安装"
    continue
  }
  # flutter run 安装的调试包会带 .debug 后缀，兼容两种目录
  $remoteDirs = @(
    "/sdcard/Android/data/$pkg/files/logs",
    "/sdcard/Android/data/$pkg/logs"
  )
  $remote = $null
  foreach ($dir in $remoteDirs) {
    $ok = Invoke-Adb @('shell', "if [ -d $dir ]; then echo YES; fi")
    if ($ok -match 'YES') { $remote = $dir; break }
  }
  if (-not $remote) {
    Write-Host "[跳过] $pkg 暂无日志目录（该包还没运行过带落盘日志的版本）"
    continue
  }

  $dest = Join-Path $OutDir $pkg
  New-Item -ItemType Directory -Force -Path $dest | Out-Null
  Write-Host "[拉取] $pkg  $remote  ->  $dest"
  & $adb -s $target pull $remote $dest 2>&1 | ForEach-Object { Write-Host "  $_" }

  # adb pull 目录到已存在目录时会多出一层 logs/，这里摊平，方便统一按 tmp/logs/<包名>/*.log 检索
  $nested = Join-Path $dest 'logs'
  if (Test-Path $nested) {
    Get-ChildItem -Path $nested -Filter *.log -File -ErrorAction SilentlyContinue |
      Move-Item -Destination $dest -Force
    Remove-Item $nested -Recurse -Force -ErrorAction SilentlyContinue
  }

  if (-not (Get-ChildItem -Path $dest -Filter *.log -File -ErrorAction SilentlyContinue)) {
    # 外部目录不可读时，退回应用私有目录（run-as）
    Write-Host "  [回退] 使用 run-as 逐个读取"
    $names = Invoke-Adb @('shell', "run-as $pkg ls files/logs 2>/dev/null")
    foreach ($name in @($names)) {
      $trimmed = "$name".Trim()
      if (-not $trimmed -or $trimmed -like '*No such file*') { continue }
      $content = & $adb -s $target exec-out "run-as $pkg cat files/logs/$trimmed" 2>$null
      if ($null -ne $content) {
        [System.IO.File]::WriteAllText((Join-Path $dest $trimmed), ($content -join "`n"))
      }
    }
  }

  $logs = @(Get-ChildItem -Path $dest -Filter *.log -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)
  if ($logs.Count -eq 0) {
    Write-Warning "[失败] $pkg 未拉到任何日志文件"
    continue
  }
  $newest = $logs[-1]
  $lineCount = @(Get-Content $newest.FullName -ErrorAction SilentlyContinue).Count
  Write-Host ("  最新: {0}  {1:N0} KB  {2} 行" -f $newest.FullName, ($newest.Length / 1KB), $lineCount)
  Write-Host ("  文件数: {0}" -f $logs.Count)
  $pulled += $newest.FullName

  if ($Tail -gt 0) {
    Write-Host "  ---- 最后 $Tail 行 ----"
    Get-Content $newest.FullName -Tail $Tail
  }
}

if ($pulled.Count -eq 0) {
  Write-Warning '没有拉到日志。请确认 App 已用带日志落盘的版本运行过一次。'
} else {
  Write-Host ''
  Write-Host "完成。日志已保存到: $OutDir"
  Write-Host "可直接在编辑器/AI 中按标签检索，例如: [机统28车号查询接口][RAW_RESPONSE]"
}
