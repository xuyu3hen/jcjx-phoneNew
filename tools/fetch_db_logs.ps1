<#
.SYNOPSIS
  从后端数据库拉取手持机上报的异常/运行日志到项目 tmp/logs，供直接检索定位。

.EXAMPLE
  pwsh tools\fetch_db_logs.ps1 -Token <登录token>

.EXAMPLE
  pwsh tools\fetch_db_logs.ps1 -Token <登录token> -UserName 黄龙俊 -StartTime 2026-12-14 -Keyword 轮径

.NOTES
  依赖后端已实现 GET /jcjxsystem/appLog/selectAll（见 doc/日志上报接口约定.md）。
  Token 取法：浏览器登录后台后从请求头复制，或抓一次手持机请求。
#>
[CmdletBinding()]
param(
  [string]$BaseUrl = 'http://10.105.84.122:8080',
  [string]$Token = '',
  [string]$UserName = '',
  [string]$DeviceId = '',
  [string]$Level = '',
  [string]$Keyword = '',
  [string]$StartTime = '',
  [string]$EndTime = '',
  [int]$PageSize = 100,
  [int]$MaxPages = 20,
  [string]$OutDir = (Join-Path $PSScriptRoot '..\tmp\logs')
)

$ErrorActionPreference = 'Stop'

if (-not $Token) {
  throw '请用 -Token 传入登录 token（从浏览器或手持机请求头复制）'
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$jsonlPath = Join-Path $OutDir "db_logs_$stamp.jsonl"
$textPath = Join-Path $OutDir "db_logs_$stamp.txt"

$headers = @{
  token         = $Token
  authorization = $Token
  Accept        = 'application/json'
}

$all = New-Object System.Collections.Generic.List[object]
$total = 0

for ($page = 1; $page -le $MaxPages; $page++) {
  $query = @{
    pageNum  = $page
    pageSize = $PageSize
  }
  if ($UserName) { $query['userName'] = $UserName }
  if ($DeviceId) { $query['deviceId'] = $DeviceId }
  if ($Level) { $query['level'] = $Level }
  if ($Keyword) { $query['keyword'] = $Keyword }
  if ($StartTime) { $query['startTime'] = $StartTime }
  if ($EndTime) { $query['endTime'] = $EndTime }

  $pairs = ($query.GetEnumerator() | ForEach-Object {
      '{0}={1}' -f $_.Key, [System.Uri]::EscapeDataString([string]$_.Value)
    }) -join '&'
  $uri = "$BaseUrl/jcjxsystem/appLog/selectAll?$pairs"

  try {
    $resp = Invoke-RestMethod -Uri $uri -Headers $headers -Method Get -TimeoutSec 30
  } catch {
    throw "查询失败：$($_.Exception.Message)。请确认 BaseUrl、token 与后端接口是否已上线。"
  }

  $inner = $resp
  if ($resp.data -ne $null -and $resp.data -isnot [array]) { $inner = $resp.data }
  if ($inner.data -ne $null) { $inner = $inner.data }

  $total = 0
  if ($inner.total -ne $null) { $total = [int]$inner.total }
  $rows = @()
  if ($inner.rows -ne $null) { $rows = @($inner.rows) }
  if ($rows.Count -eq 0) { break }

  $all.AddRange([object[]]$rows)
  Write-Host ("已拉取第 {0} 页，累计 {1}/{2} 条" -f $page, $all.Count, $total)
  if ($all.Count -ge $total) { break }
}

if ($all.Count -eq 0) {
  Write-Warning '没有查到日志记录（可能后端接口未上线，或筛选条件过窄）。'
  exit 0
}

# 原始 JSON 行：方便 AI/Grep 按字段检索
$jsonLines = foreach ($row in $all) { $row | ConvertTo-Json -Depth 8 -Compress }
[System.IO.File]::WriteAllLines($jsonlPath, $jsonLines, [System.Text.UTF8Encoding]::new($false))

# 人读版本：一条记录一段
$sb = New-Object System.Text.StringBuilder
foreach ($row in ($all | Sort-Object occurredAt)) {
  [void]$sb.AppendLine(('===== {0} {1} {2} ===' -f $row.occurredAt, $row.level, $row.tag))
  foreach ($field in @('userName', 'deptName', 'deviceModel', 'appVersion', 'env', 'deviceId', 'lastTag')) {
    [void]$sb.AppendLine(('{0}: {1}' -f $field, $row.$field))
  }
  [void]$sb.AppendLine(('message: {0}' -f $row.message))
  if ($row.extra) { [void]$sb.AppendLine(('extra: {0}' -f $row.extra)) }
  if ($row.stack) { [void]$sb.AppendLine(('stack: {0}' -f $row.stack)) }
  if ($row.recentLogs) {
    [void]$sb.AppendLine('--- 现场日志 ---')
    [void]$sb.AppendLine([string]$row.recentLogs)
  }
  [void]$sb.AppendLine('')
}
[System.IO.File]::WriteAllText($textPath, $sb.ToString(), [System.Text.UTF8Encoding]::new($false))

Write-Host ''
Write-Host ("完成：共 {0} 条" -f $all.Count)
Write-Host ("原始数据: {0}" -f $jsonlPath)
Write-Host ("可读文本: {0}" -f $textPath)
