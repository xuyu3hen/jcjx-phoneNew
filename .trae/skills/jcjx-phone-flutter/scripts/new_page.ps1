<#
.SYNOPSIS
  按 jcjx-phone 项目模板生成 Flutter 页面骨架。

.DESCRIPTION
  生成的页面默认带项目规范：深蓝 AppBar(#1E40AF)、浅灰背景(#F1F5F9)、
  resizeToAvoidBottomInset、ListView 键盘遮挡 padding。
  加 -Register 会同步写入 lib/routes/index.dart 的 export。

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\new_page.ps1 -Name jt28_transfer -SubDir vehicle28 -Title "机统28转交" -Register

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\new_page.ps1 -Name demo_page -DryRun
  只打印将生成的内容，不落盘
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true, Position = 0)]
  [string]$Name,

  # lib/routes 下的子目录，支持多级，如 vehicle28/taskpackage
  [string]$SubDir = 'production',

  # 页面标题，默认由文件名生成
  [string]$Title,

  # 类名，默认根据文件名生成 PascalCase + Page
  [string]$Class,

  # 是否自动注册到 lib/routes/index.dart
  [switch]$Register,

  [switch]$DryRun
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

# ---------- 定位项目根（向上查找 pubspec.yaml） ----------
$projectRoot = $null
$probe = $PSScriptRoot
for ($i = 0; $i -lt 8 -and $probe; $i++) {
  if (Test-Path (Join-Path $probe 'pubspec.yaml')) { $projectRoot = $probe; break }
  $probe = Split-Path $probe -Parent
}
if (-not $projectRoot) {
  throw "未找到 pubspec.yaml，skill 脚本需放在 <项目>\.trae\skills\<skill>\scripts 下。起点：$PSScriptRoot"
}

# ---------- 校验参数 ----------
$Name = $Name.Trim()
if ($Name -like '*.dart') { $Name = $Name.Substring(0, $Name.Length - 5) }
if ($Name -notmatch '^[a-z][a-z0-9_]*$') {
  throw "文件名必须是 snake_case（小写字母开头，只含小写字母/数字/下划线）：$Name"
}

$SubDir = ($SubDir -replace '\\', '/').Trim('/')
if ($SubDir -and $SubDir -notmatch '^[a-z0-9_]+(/[a-z0-9_]+)*$') {
  throw "子目录名不合法：$SubDir"
}

function ConvertTo-PascalCase([string]$text) {
  ($text -split '_' | Where-Object { $_ } | ForEach-Object {
      $_.Substring(0, 1).ToUpper() + $_.Substring(1)
    }) -join ''
}

if (-not $Class) {
  $base = ConvertTo-PascalCase $Name
  # 文件名已带 page/route 后缀时不再重复追加
  $Class = if ($base -match '(Page|Route)$') { $base } else { $base + 'Page' }
}
if ($Class -notmatch '^[A-Z][A-Za-z0-9]*$') {
  throw "类名不合法：$Class"
}
if (-not $Title) { $Title = $Class }

# ---------- 目标路径 ----------
$routesDir = Join-Path $projectRoot 'lib\routes'
$targetDir = if ($SubDir) { Join-Path $routesDir ($SubDir -replace '/', '\') } else { $routesDir }
$targetFile = Join-Path $targetDir "$Name.dart"

if (Test-Path $targetFile) {
  throw "目标文件已存在，未做任何修改：$targetFile"
}

# 计算回到 lib/index.dart 的相对层级，如 production -> ../../
$depth = 1
if ($SubDir) { $depth += ($SubDir -split '/').Count }
$up = ('../' * $depth)
$stateClass = "_${Class}State"

# ---------- 模板 ----------
$content = @"
import '$($up)index.dart';

/// $Title
class $Class extends StatefulWidget {
  const $Class({super.key});

  @override
  State<$Class> createState() => $stateClass();
}

class $stateClass extends State<$Class> {
  var logger = AppLogger.logger;

  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // 有输入框的页面必须开启，避免键盘遮挡
      resizeToAvoidBottomInset: true,
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('$Title'),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          return ListView(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 12,
              // 键盘弹出时留出空间，覆盖底部操作按钮
              bottom: MediaQuery.of(context).viewInsets.bottom + 100,
            ),
            children: [
              // TODO: 按 references/ui-spec.md 补充内容
            ],
          );
        },
      ),
    );
  }
}
"@

$exportLine = if ($SubDir) { "export '$SubDir/$Name.dart';" } else { "export '$Name.dart';" }

if ($DryRun) {
  Write-Host "===== 将创建：$targetFile =====" -ForegroundColor Cyan
  Write-Host $content
  if ($Register) {
    Write-Host "===== 将写入 lib/routes/index.dart =====" -ForegroundColor Cyan
    Write-Host $exportLine
  }
  return
}

# ---------- 落盘 ----------
if (-not (Test-Path $targetDir)) {
  New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
}
Set-Content -Path $targetFile -Value $content -Encoding UTF8
Write-Host "已创建页面：$targetFile" -ForegroundColor Green

# ---------- 注册路由 ----------
if ($Register) {
  $indexPath = Join-Path $routesDir 'index.dart'
  if (-not (Test-Path $indexPath)) { throw "未找到 $indexPath" }
  $lines = Get-Content -Path $indexPath
  if ($lines -contains $exportLine) {
    Write-Host "路由已存在，跳过注册：$exportLine" -ForegroundColor Yellow
  } else {
    $lastExport = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
      if ($lines[$i] -match "^\s*export\s+'") { $lastExport = $i }
    }
    $newLines = @()
    if ($lastExport -ge 0) {
      $newLines = @($lines[0..$lastExport]) + $exportLine
      if ($lastExport -lt $lines.Count - 1) {
        $newLines += $lines[($lastExport + 1)..($lines.Count - 1)]
      }
    } else {
      $newLines = @($exportLine) + $lines
    }
    Set-Content -Path $indexPath -Value $newLines -Encoding UTF8
    Write-Host "已注册路由：$exportLine" -ForegroundColor Green
  }
}

Write-Host ''
Write-Host '下一步：' -ForegroundColor Cyan
Write-Host '  1. 按 references/ui-spec.md 与 references/code-style.md 补全页面内容'
Write-Host '  2. 跑 preflight.ps1 自检'
