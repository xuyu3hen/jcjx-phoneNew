<#
.SYNOPSIS
  提交与推送助手：过滤本地产物、生成 commit message 草稿、暂存提交、推送远程。

.DESCRIPTION
  默认只读（-Action status）。所有动作都支持 -DryRun 只打印将执行的 git 命令。
  不会 force push，不会 amend 已推送提交。

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\commit.ps1 -Action status
  查看变更清单，并标出哪些文件不会提交

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\commit.ps1 -Action message
  只生成建议的 commit message，不改仓库

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\commit.ps1 -Action commit -Message "feat: 消息中心已读逻辑调整（1.2.37）"
  暂存安全文件并提交

.EXAMPLE
  pwsh .trae\skills\jcjx-phone-flutter\scripts\commit.ps1 -Action push -Remote github
  推送当前分支到 github 镜像
#>
[CmdletBinding()]
param(
  [ValidateSet('status', 'message', 'commit', 'push')]
  [string]$Action = 'status',

  # commit 必填；不填时只输出建议草稿
  [string]$Message,

  [ValidateSet('origin', 'github')]
  [string]$Remote = 'origin',

  [switch]$DryRun
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
  throw '未找到 git 命令。'
}

# ---------- 定位仓库 ----------
$projectRoot = $null
$probe = $PSScriptRoot
for ($i = 0; $i -lt 8 -and $probe; $i++) {
  if (Test-Path (Join-Path $probe 'pubspec.yaml')) { $projectRoot = $probe; break }
  $probe = Split-Path $probe -Parent
}
if (-not $projectRoot) { $projectRoot = (Get-Location).Path }

$gitRoot = (& git -C $projectRoot rev-parse --show-toplevel 2>$null)
if (-not $gitRoot) { throw "当前目录不在 git 仓库内：$projectRoot" }
$gitRoot = $gitRoot.Trim()

$branch = (& git -C $gitRoot branch --show-current).Trim()

# ---------- 变更清单 ----------
# 不提交的本地产物（.gitignore 之外再兜一层）
$excludePatterns = @(
  '^tmp/',
  '^build/',
  '^\.dart_tool/',
  '^\.trae/attachments/',
  '^\.trae/documents/',
  '^\.screenshots/',
  '^\.trae-html-share-packages/',
  '\.docx$',
  '^~\$',
  '\.log$',
  '^analyze_out\.txt$'
)

function Test-Excluded([string]$path) {
  $normalized = $path -replace '\\', '/'
  foreach ($pattern in $excludePatterns) {
    if ($normalized -match $pattern) { return $true }
  }
  return $false
}

$changes = @()
$rawStatus = & git -C $gitRoot -c core.quotepath=false status --porcelain
foreach ($line in $rawStatus) {
  if (-not $line -or $line.Length -lt 4) { continue }
  $code = $line.Substring(0, 2)
  $path = $line.Substring(3).Trim()
  if ($path -match ' -> ') { $path = ($path -split ' -> ')[-1].Trim() }
  $path = $path.Trim('"')
  $changes += [pscustomobject]@{
    Code     = $code
    Path     = $path
    Excluded = (Test-Excluded $path)
    Untracked = ($code -eq '??')
  }
}

$safeChanges = @($changes | Where-Object { -not $_.Excluded })
$blocked = @($changes | Where-Object { $_.Excluded })

# ---------- message 草稿 ----------
function Get-ModuleName([string]$path) {
  $p = $path -replace '\\', '/'
  switch -Wildcard ($p) {
    'lib/routes/vehicle28/*' { return '机统28' }
    'lib/routes/production/*' { return '检修作业' }
    'lib/routes/duigui/*' { return '对规' }
    'lib/routes/person/*' { return '个人中心' }
    'lib/routes/message_center_page.dart' { return '消息中心' }
    'lib/routes/login.dart' { return '登录' }
    'lib/routes/*' { return '页面路由' }
    'lib/api/*' { return '接口' }
    'lib/models/*' { return '数据模型' }
    'lib/utils/app_log*' { return '日志' }
    'lib/utils/*' { return '工具' }
    'lib/common/*' { return '公共' }
    'lib/states/*' { return '状态管理' }
    'lib/widgets/*' { return '通用组件' }
    'lib/pages/*' { return '业务组件' }
    'android/*' { return 'Android配置' }
    '.trae/skills/*' { return '开发规范' }
    'doc/*' { return '文档' }
    'docs/*' { return '文档' }
    'tools/*' { return '工具脚本' }
    default { return '其他' }
  }
}

function Get-PubVersion {
  $pubspec = Join-Path $gitRoot 'pubspec.yaml'
  if (-not (Test-Path $pubspec)) { return $null }
  $line = Get-Content $pubspec | Where-Object { $_ -match '^\s*version\s*:' } | Select-Object -First 1
  if (-not $line) { return $null }
  $m = [regex]::Match($line, '^\s*version\s*:\s*(\d+\.\d+\.\d+)')
  if ($m.Success) { return $m.Groups[1].Value }
  return $null
}

function Get-DraftMessage {
  if ($safeChanges.Count -eq 0) { return '' }

  # 按出现次数排序，取影响最大的几个模块
  $moduleCounts = @{}
  foreach ($item in $safeChanges) {
    $name = Get-ModuleName $item.Path
    if ($moduleCounts.ContainsKey($name)) { $moduleCounts[$name]++ }
    else { $moduleCounts[$name] = 1 }
  }
  $sorted = $moduleCounts.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { $_.Key }
  $modules = @($sorted)
  $truncated = $false
  if ($modules.Count -gt 4) {
    $modules = $modules[0..3]
    $truncated = $true
  }

  $hasLib = @($safeChanges | Where-Object { $_.Path -like 'lib/*' }).Count -gt 0
  $onlyDocs = @($safeChanges | Where-Object { $_.Path -notmatch '^(doc|docs)/' -and $_.Path -notmatch '\.md$' }).Count -eq 0
  $onlyMeta = @($safeChanges | Where-Object { $_.Path -match '^(\.trae/|android/|pubspec|\.gitignore)' }).Count -eq $safeChanges.Count

  $type = if ($hasLib) { 'feat' } elseif ($onlyDocs) { 'docs' } elseif ($onlyMeta) { 'chore' } else { 'feat' }

  $text = "$type`: $($modules -join '、')"
  if ($truncated) { $text += '等' }

  # 只有本次改动包含 pubspec.yaml 时才带版本号，避免误导
  $versionChanged = @($safeChanges | Where-Object { $_.Path -eq 'pubspec.yaml' }).Count -gt 0
  if ($versionChanged) {
    $version = Get-PubVersion
    if ($version) { $text += "（$version）" }
  }
  return $text
}

function Show-Status {
  Write-Host "分支：$branch" -ForegroundColor Cyan
  $remotes = (& git -C $gitRoot remote)
  if ($remotes) { Write-Host "远程：$($remotes -join ', ')" }

  if ($changes.Count -eq 0) {
    Write-Host '工作区干净，没有待提交变更' -ForegroundColor Green
    return
  }

  Write-Host ''
  Write-Host '待提交：' -ForegroundColor Cyan
  foreach ($item in $safeChanges) {
    $mark = if ($item.Untracked) { '+' } else { '*' }
    Write-Host "  $mark $($item.Path)"
  }

  if ($blocked.Count -gt 0) {
    Write-Host ''
    Write-Host '自动排除（本地产物，不会提交）：' -ForegroundColor DarkYellow
    foreach ($item in $blocked) { Write-Host "  - $($item.Path)" }
  }

  $draft = Get-DraftMessage
  if ($draft) {
    Write-Host ''
    Write-Host '建议 message（需人工换成业务描述）：' -ForegroundColor Cyan
    Write-Host "  $draft"
  }
}

# ---------- 提交 ----------
function Invoke-Commit {
  if ($safeChanges.Count -eq 0) {
    throw '没有可提交的安全变更（可能只有本地产物）。'
  }

  if (-not $Message) {
    $draft = Get-DraftMessage
    Write-Host '未提供 -Message，只输出草稿：' -ForegroundColor Yellow
    Write-Host "  $draft"
    Write-Host ''
    Write-Host '请把草稿改成业务描述后重跑，例如：' -ForegroundColor Cyan
    Write-Host '  -Message "feat: 消息中心已读逻辑调整，列表返回自动刷新（1.2.37）"'
    return
  }

  if ($Message.Trim().Length -lt 6) {
    throw "commit message 过短：$Message"
  }

  $paths = @($safeChanges | ForEach-Object { $_.Path })
  Write-Host "暂存 $($paths.Count) 个文件（排除 $($blocked.Count) 个本地产物）" -ForegroundColor Cyan

  if ($DryRun) {
    Write-Host "  git add -- $($paths -join ' ')" -ForegroundColor DarkGray
    Write-Host "  git commit -m `"$Message`"" -ForegroundColor DarkGray
    return
  }

  & git -C $gitRoot add -- $paths
  if ($LASTEXITCODE -ne 0) { throw 'git add 失败' }

  & git -C $gitRoot commit -m $Message
  if ($LASTEXITCODE -ne 0) { throw 'git commit 失败（可能没有实际改动）' }

  Write-Host ''
  Write-Host '提交完成：' -ForegroundColor Green
  & git -C $gitRoot log --oneline -1
  Write-Host '下一步：-Action push 推送；需要同步 GitHub 时加 -Remote github' -ForegroundColor Cyan
}

# ---------- 推送 ----------
function Invoke-Push {
  $remotes = @(& git -C $gitRoot remote)
  if ($remotes -notcontains $Remote) {
    throw "远程 $Remote 不存在。当前远程：$($remotes -join ', ')"
  }

  if ($branch -eq 'main' -and $Action -eq 'push') {
    Write-Host '提示：当前在 main 分支，确认这轮改动已验证通过' -ForegroundColor Yellow
  }

  if ($DryRun) {
    Write-Host "  git push $Remote HEAD:$branch" -ForegroundColor DarkGray
    return
  }

  Write-Host "推送 $branch -> $Remote ..." -ForegroundColor Cyan
  & git -C $gitRoot push $Remote "HEAD:$branch"
  if ($LASTEXITCODE -ne 0) {
    throw '推送失败：请检查网络、远程权限，或先 pull 合并'
  }
  Write-Host '推送完成' -ForegroundColor Green
}

# ---------- 执行 ----------
switch ($Action) {
  'status' { Show-Status }
  'message' {
    $draft = Get-DraftMessage
    if (-not $draft) { Write-Host '没有可提交的变更' -ForegroundColor Yellow }
    else { Write-Host $draft }
  }
  'commit' { Invoke-Commit }
  'push' { Invoke-Push }
}
