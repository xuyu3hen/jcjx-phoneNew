# 日志与问题排查

## 基础设施

- [app_log_sink.dart](../../../../lib/utils/app_log_sink.dart)：统一落盘出口，同时写调试控制台和设备文件。
  - 目录：`Android/data/<包名>/files/logs/`
  - 单文件 4MB 切片，总量 30MB，保留 5 天，自动滚动清理
  - `AppLogSink.lastTag` 保留最后一条标签，异常上报时用于还原用户操作现场
- [logger.dart](../../../../lib/utils/logger.dart)：`AppLogger.logger`，`ProductionFilter` + `PrettyPrinter`，**release 也输出**，线上问题必须可查。
- [app_log_reporter.dart](../../../../lib/utils/app_log_reporter.dart)：异常上报，全静默，不得出现入口、按钮、弹窗或任何用户可感知提示；网络/部署类异常（超时、连接失败、401/403/404）只记 WARN 摘要，仅服务端 5xx、业务提交失败、Flutter 异常带现场日志切片。

## 拉日志

```powershell
# 自动识别设备与 jcjx 包，拉到 tmp/logs/
pwsh tools\pull_logs.ps1

# 拉完直接看最后 80 行
pwsh tools\pull_logs.ps1 -Tail 80

# 只拉 flutter run 的调试包
pwsh tools\pull_logs.ps1 -Package com.jcjx_phone_dev.debug

# 从后端日志库取
pwsh tools\fetch_db_logs.ps1
```

拉完直接用 Grep 检索 `tmp/logs/`，按标签或字段名定位，不要让用户去调试控制台搜索或复制内容。

## 日志书写规范

- 业务模块统一前缀，便于过滤：`[机统28查询]`、`[JT28派工]`、`[调查清单]`、`[销售信息]`。
- 接口请求参数与原始响应使用 BEGIN/END 包裹：

```dart
logger.i('===== BEGIN [机统28查询] =====');
logger.i('接口: POST /tasks/vJtWebSearch/selectAllByConfigCodeList');
logger.i('参数 code: $code');
logger.i('参数 trainType: $trainType');
logger.i('响应: ${r.data}');
logger.i('===== END [机统28查询] =====');
```

- 每个字段单独一行打印，不要拼成一行 JSON 字符串。
- 大对象用项目现有的 `_logLargeTagged` 风格分块输出。

## 排查流程

1. 让用户复现一次，然后 `pwsh tools\pull_logs.ps1`。
2. Grep `tmp/logs/` 里的模块标签或字段名，确认是请求参数错、后端返回结构问题，还是前端字段映射错。
3. 接口返回是三层嵌套时（`data.data.rows`），按 `business-rules.md` 的剥壳规则取值。
4. 定位后改代码，保留原有日志前缀，方便下次继续查。
5. 结论告诉用户时，说明是哪一层出的问题，不要只说「已修复」。
