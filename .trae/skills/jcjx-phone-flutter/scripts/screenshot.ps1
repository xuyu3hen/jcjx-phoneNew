<#
.SYNOPSIS
  真机/模拟器截图与控件树导出，用于界面改前改后对比。

.DESCRIPTION
  通过 adb 抓取当前界面，默认存到 <项目>\tmp\screenshots（tmp 已被 git 忽略）。
  不依赖 Cursor/Trae 内置截图能力，手持机、模拟器都能用。

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\screenshot.ps1 -Name before_submit28
  截一张到 tmp\screenshots\before_submit28_20261215_101500.png

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\screenshot.ps1 -Name after_submit28 -UiDump
  同时导出控件树 XML，便于核对文案截断与控件层级

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\screenshot.ps1 -Serial 01602444010216 -Name home
  多设备时指定序列号
#>
[CmdletBinding()]
param(
  [string]$Name = 'shot',

  # 期望在前台运行的应用包名，仅用于打印校验信息，可省略
  [string]$Package = 'com.jcjx_phone_release',

  [string]$Serial,

  # 默认 <项目>\tmp\screenshots
  [string]$OutDir,

  # 同时导出 uiautomator 控件树 XML
  [switch]$UiDump
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

# ---------- 定位 adb ----------
function Get-AdbPath {
  $cmd = Get-Command adb -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $sdkAdb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
  if (Test-Path $sdkAdb) { return $sdkAdb }
  throw '未找到 adb：请安装 Android SDK platform-tools，或把 adb 加入 PATH。'
}

# ---------- 定位项目根 ----------
$projectRoot = $null
$probe = $PSScriptRoot
for ($i = 0; $i -lt 8 -and $probe; $i++) {
  if (Test-Path (Join-Path $probe 'pubspec.yaml')) { $projectRoot = $probe; break }
  $probe = Split-Path $probe -Parent
}
if (-not $projectRoot) { $projectRoot = (Get-Location).Path }

if (-not $OutDir) { $OutDir = Join-Path $projectRoot 'tmp\screenshots' }

$adb = Get-AdbPath

# ---------- 选择设备 ----------
$devices = @()
foreach ($line in (& $adb devices)) {
  if ($line -match '^(\S+)\s+device(\s|$)') { $devices += $Matches[1] }
}
if ($devices.Count -eq 0) {
  throw '没有已连接的设备：请先 flutter run 或用 USB 连接手持机，并确认已开启 USB 调试。'
}

if ($Serial) {
  if ($devices -notcontains $Serial) {
    throw "指定设备 $Serial 不在线。当前在线：$($devices -join ', ')"
  }
} elseif ($devices.Count -eq 1) {
  $Serial = $devices[0]
} else {
  throw "检测到多台设备（$($devices -join ', ')），请用 -Serial 指定。"
}

Write-Host "设备：$Serial" -ForegroundColor Cyan

# ---------- 前台应用校验 ----------
if ($Package) {
  try {
    $focus = (& $adb -s $Serial shell dumpsys window 2>$null | Select-String 'mCurrentFocus|mFocusedApp' | Select-Object -First 1)
    if ($focus) {
      Write-Host "前台：$($focus.ToString().Trim())"
      if ($focus.ToString() -notmatch [regex]::Escape($Package)) {
        Write-Host "[WARN] 前台不是 $Package，请确认已切到目标页面" -ForegroundColor Yellow
      }
    }
  } catch {
    # 取不到前台信息不影响截图
  }
}

# ---------- 截图 ----------
if (-not (Test-Path $OutDir)) {
  New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$safeName = ($Name -replace '[^\w\-]', '_')
$localPng = Join-Path $OutDir "${safeName}_${stamp}.png"
$remotePng = '/sdcard/jcjx_shot_tmp.png'

& $adb -s $Serial shell screencap -p $remotePng | Out-Null
& $adb -s $Serial pull $remotePng $localPng | Out-Null
& $adb -s $Serial shell rm -f $remotePng | Out-Null

if (-not (Test-Path $localPng)) {
  throw "截图失败：未生成 $localPng"
}
Write-Host "截图已保存：$localPng" -ForegroundColor Green

# ---------- 控件树 ----------
if ($UiDump) {
  $localXml = Join-Path $OutDir "${safeName}_${stamp}.xml"
  $remoteXml = '/sdcard/jcjx_ui_tmp.xml'
  & $adb -s $Serial shell uiautomator dump $remoteXml | Out-Null
  & $adb -s $Serial pull $remoteXml $localXml | Out-Null
  & $adb -s $Serial shell rm -f $remoteXml | Out-Null
  if (Test-Path $localXml) {
    Write-Host "控件树已保存：$localXml" -ForegroundColor Green
  } else {
    Write-Host '[WARN] 控件树导出失败（部分页面/Flutter 自定义渲染不支持 uiautomator dump）' -ForegroundColor Yellow
  }
}

Write-Host ''
Write-Host '对比建议：改前用 -Name before_xxx，改后用 -Name after_xxx，两张图并排检查层级、间距、截断。' -ForegroundColor Cyan
