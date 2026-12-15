<#
.SYNOPSIS
  jcjx-phone 改动后的统一自检：版本号合法性 + 路由注册 + flutter analyze。

.DESCRIPTION
  在项目根目录或任意目录执行均可，脚本自动向上定位 pubspec.yaml。
  - 校验 pubspec.yaml 的 version 格式（x.y.z+YYYYMMDDNN）及与 git HEAD 的递增关系
  - 检查 lib/routes 下新增页面是否已 export 到 lib/routes/index.dart
  - 执行 flutter analyze，统计 error/warning
  存在 error 时退出码为 1。

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\preflight.ps1

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\preflight.ps1 -SkipAnalyze
  只做版本号与路由注册检查，快速验证
#>
[CmdletBinding()]
param(
  [switch]$SkipAnalyze,
  [switch]$SkipVersionCheck
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

# 向上查找 pubspec.yaml 定位项目根
$projectRoot = $null
$probe = $PSScriptRoot
for ($i = 0; $i -lt 8 -and $probe; $i++) {
  if (Test-Path (Join-Path $probe 'pubspec.yaml')) { $projectRoot = $probe; break }
  $probe = Split-Path $probe -Parent
}
if (-not $projectRoot) {
  throw "未找到 pubspec.yaml，skill 脚本需放在 <项目>\.trae\skills\<skill>\scripts 下。起点：$PSScriptRoot"
}

$errors = 0
$warnings = 0

function Write-Section([string]$text) {
  Write-Host ''
  Write-Host "===== $text =====" -ForegroundColor Cyan
}

# ---------- 1. 版本号 ----------
$currentVersion = $null
$currentBuild = $null
if (-not $SkipVersionCheck) {
  Write-Section '1. 版本号校验'
  $pubspec = Join-Path $projectRoot 'pubspec.yaml'
  $versionLine = (Get-Content $pubspec | Where-Object { $_ -match '^\s*version\s*:' } | Select-Object -First 1)

  if (-not $versionLine) {
    Write-Host '[ERROR] pubspec.yaml 缺少 version 字段' -ForegroundColor Red
    $errors++
  } else {
    $m = [regex]::Match($versionLine, '^\s*version\s*:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$')
    if (-not $m.Success) {
      Write-Host "[ERROR] version 格式不合法：$($versionLine.Trim())（应为 x.y.z+YYYYMMDDNN）" -ForegroundColor Red
      $errors++
    } else {
      $currentVersion = "$($m.Groups[1].Value).$($m.Groups[2].Value).$($m.Groups[3].Value)"
      $currentBuild = $m.Groups[4].Value
      Write-Host "当前版本：$currentVersion+$currentBuild"

      if ($currentBuild.Length -lt 9) {
        Write-Host "[ERROR] build-number 应为 8 位日期 + 至少 1 位序号，当前为 $currentBuild" -ForegroundColor Red
        $errors++
      } else {
        $datePart = $currentBuild.Substring(0, 8)
        $seqPart = $currentBuild.Substring(8)
        $parsedDate = [datetime]::MinValue
        $dateOk = [datetime]::TryParseExact(
          $datePart, 'yyyyMMdd',
          [System.Globalization.CultureInfo]::InvariantCulture,
          [System.Globalization.DateTimeStyles]::None, [ref]$parsedDate)
        if (-not $dateOk) {
          Write-Host "[ERROR] build-number 前 8 位不是合法日期：$datePart" -ForegroundColor Red
          $errors++
        }
        if ($seqPart -notmatch '^\d{1,2}$') {
          Write-Host "[ERROR] build-number 序号应为 1-2 位数字：$seqPart" -ForegroundColor Red
          $errors++
        }
      }

      # 与 git HEAD 比较
      try {
        $headPubspec = & git -C $projectRoot show HEAD:pubspec.yaml 2>$null
        $headVersionLine = ($headPubspec | Where-Object { $_ -match '^\s*version\s*:' } | Select-Object -First 1)
        if ($headVersionLine) {
          $hm = [regex]::Match($headVersionLine, '^\s*version\s*:\s*(\d+\.\d+\.\d+)\+(\d+)')
          if ($hm.Success) {
            $headVersion = $hm.Groups[1].Value
            $headBuild = [long]$hm.Groups[2].Value
            Write-Host "HEAD 版本：$headVersion+$headBuild"

            if ([version]$currentVersion -lt [version]$headVersion) {
              Write-Host "[ERROR] 当前版本 $currentVersion 低于 HEAD 的 $headVersion，禁止回退版本号" -ForegroundColor Red
              $errors++
            } elseif ([long]$currentBuild -le $headBuild) {
              $changed = (& git -C $projectRoot status --porcelain -- lib pubspec.yaml 2>$null | Measure-Object).Count
              if ($changed -gt 0) {
                Write-Host "[WARN] build-number 未大于 HEAD（$currentBuild <= $headBuild）；如有代码改动，线上打包前必须递增小版本号与 build-number" -ForegroundColor Yellow
                $warnings++
              }
            } else {
              Write-Host '版本号递增正常' -ForegroundColor Green
            }
          }
        }
      } catch {
        Write-Host '[WARN] 无法读取 git HEAD 版本，跳过递增校验' -ForegroundColor Yellow
        $warnings++
      }
    }
  }
}

# ---------- 2. 新增页面路由注册 ----------
Write-Section '2. 新增页面路由注册检查'
$routesDir = Join-Path $projectRoot 'lib\routes'
$indexPath = Join-Path $routesDir 'index.dart'
if (-not (Test-Path $indexPath)) {
  Write-Host "[ERROR] 未找到 $indexPath" -ForegroundColor Red
  $errors++
} else {
  $indexText = Get-Content $indexPath -Raw
  # 只检查 git 中新增（未跟踪）的页面文件，避免历史遗留文件刷屏
  $newFiles = @()
  try {
    $newFiles = & git -C $projectRoot ls-files --others --exclude-standard -- lib/routes 2>$null
  } catch {
    $newFiles = @()
  }

  $unregistered = @()
  foreach ($rel in $newFiles) {
    if (-not $rel -or $rel -notmatch '\.dart$') { continue }
    if ($rel -match '(^|/)index\.dart$') { continue }
    $full = Join-Path $projectRoot $rel
    if (-not (Test-Path $full)) { continue }
    $text = Get-Content $full -Raw
    # 只关心对外暴露的 Page / Route 类
    if ($text -notmatch 'class\s+\w+(Page|Route)\b') { continue }
    $norm = $rel.Substring('lib/routes/'.Length) -replace '\\', '/'
    if ($indexText -notmatch [regex]::Escape("export '$norm'")) {
      $unregistered += $norm
    }
  }

  if ($unregistered.Count -eq 0) {
    Write-Host '新增页面均已注册（或本轮无新增页面）' -ForegroundColor Green
  } else {
    Write-Host '[WARN] 以下新增页面未在 index.dart 注册，需补 export：' -ForegroundColor Yellow
    $unregistered | Sort-Object | ForEach-Object { Write-Host "  - $_" }
    $warnings++
  }
}

# ---------- 3. flutter analyze ----------
if (-not $SkipAnalyze) {
  Write-Section '3. flutter analyze'
  $flutter = Get-Command flutter -ErrorAction SilentlyContinue
  if (-not $flutter) {
    Write-Host '[WARN] 未找到 flutter 命令，跳过静态分析' -ForegroundColor Yellow
    $warnings++
  } else {
    $output = & flutter analyze 2>&1 | Out-String
    # 兼容两种输出格式：
    #   error - 描述 - lib/x.dart:1:2 - code
    #   error • 描述 • lib/x.dart:1:2 • code
    $errorCount = ([regex]::Matches($output, '(?m)^\s*error\s+[-•]')).Count
    $warningCount = ([regex]::Matches($output, '(?m)^\s*warning\s+[-•]')).Count
    $infoCount = ([regex]::Matches($output, '(?m)^\s*info\s+[-•]')).Count

    if ($errorCount -gt 0) {
      Write-Host "[ERROR] analyze 发现 $errorCount 个 error" -ForegroundColor Red
      $output -split "`n" | Where-Object { $_ -match '^\s*error\s+[-•]' } | ForEach-Object { Write-Host "  $($_.Trim())" -ForegroundColor Red }
      $errors += $errorCount
    }

    if ($warningCount -gt 0) {
      Write-Host "[WARN] analyze 发现 $warningCount 个 warning" -ForegroundColor Yellow
      $warnings++
    }
    if ($errorCount -eq 0) {
      Write-Host "analyze 通过（warning: $warningCount, info: $infoCount）" -ForegroundColor Green
    }
  }
}

# ---------- 汇总 ----------
Write-Section '汇总'
if ($errors -gt 0) {
  Write-Host "自检失败：$errors 个 error，$warnings 个 warning" -ForegroundColor Red
  exit 1
}
Write-Host "自检通过：0 error，$warnings 个 warning" -ForegroundColor Green
Write-Host '提醒：本轮改动完成后统一提交，不要每步 commit。' -ForegroundColor Cyan
exit 0
