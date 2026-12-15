# 运行与调试

## 三种运行模式

| 模式 | 场景 | 命令 |
|---|---|---|
| 交互式开发 | 改 UI、调字段，需要热重载 | `flutter run -t lib/main_env_dev.dart` |
| 真机自动化 | 让 AI 自己跑起来、抓日志、截图验收 | `scripts/dev_run.ps1 -Action launch` |
| 性能验证 | 确认卡顿是否真实存在 | `flutter run --profile` 或装 release 包 |

热重载只对 debug 模式生效：会话里 `r` 热重载、`R` 热重启、`q` 退出。改了 `main`、全局变量初始化、`pubspec.yaml` 依赖后必须热重启或重装。

## 包名与入口

| flavor | 包名 | 入口 |
|---|---|---|
| `env_dev` | `com.jcjx_phone_dev` | `lib/main_env_dev.dart` |
| `env_test` | `com.jcjx_phone_test` | `lib/main_env_test.dart` |
| `env_release` | `com.jcjx_phone_release` | `lib/main_env_release.dart` |

`flutter run` 装出来的调试包，包名会带 `.debug` 后缀（如 `com.jcjx_phone_dev.debug`），脚本已做兼容识别。

## dev_run.ps1

```powershell
# 看设备 + 已安装的 jcjx 包及版本
pwsh .trae\skills\jcjx-phone-flutter\scripts\dev_run.ps1 -Action devices

# 当前前台应用与进程（确认 App 是否还活着）
pwsh .trae\skills\jcjx-phone-flutter\scripts\dev_run.ps1 -Action status

# 清日志 → 冷启动 → 按进程抓 logcat 到 tmp/logs
pwsh .trae\skills\jcjx-phone-flutter\scripts\dev_run.ps1 -Action launch -Flavor env_dev

# 拉 AppLogSink 落盘日志并打印最新尾部
pwsh .trae\skills\jcjx-phone-flutter\scripts\dev_run.ps1 -Action logs -Tail 80

# 强停应用并结束 logcat 抓取
pwsh .trae\skills\jcjx-phone-flutter\scripts\dev_run.ps1 -Action stop -Flavor env_dev

# 前台起交互式会话（要热重载时用这个）
pwsh .trae\skills\jcjx-phone-flutter\scripts\dev_run.ps1 -Action flutter -Flavor env_dev

# 只打印将执行的命令，不动设备
pwsh .trae\skills\jcjx-phone-flutter\scripts\dev_run.ps1 -Action launch -DryRun
```

多设备时统一加 `-Serial <设备号>`。

## 调试闭环（AI 按这个顺序做）

1. `-Action devices` 确认设备在线、目标包已安装。
2. `-Action launch` 冷启动，开始落 logcat。
3. 让用户复现一次操作，或自己点按复现。
4. `-Action logs` 拉日志，直接读 `tmp/logs/` 下的文件定位，**不要让用户去调试控制台复制**。
5. 改代码。
6. `preflight.ps1` 过一遍。
7. 交互式场景用 `-Action flutter` 热重载；非交互场景 `-Action launch` 重启。
8. `screenshot.ps1` 截改后图对比。
9. `-Action stop` 收尾，不要在用户设备上长期挂 logcat。

## 日志怎么读

- 优先读 `AppLogSink` 落盘文件（`tmp/logs/`），内容完整、按标签可检索，比 logcat 可靠。
- logcat 只用于兜底：崩溃栈、原生层错误、权限弹窗。
- 崩溃过滤：`AndroidRuntime`、`FATAL EXCEPTION`。
- Flutter 侧 `print` / `debugPrint` 在 logcat 里 tag 是 `flutter`。

## 常见故障

| 现象 | 处理 |
|---|---|
| `device offline` / `unauthorized` | `adb kill-server` 后 `adb devices`，手机上重新授权 USB 调试 |
| 安装失败、签名冲突 | `adb uninstall <包名>` 后再装（dev/test/release 三个包互不影响） |
| release 包登录/接口失败 | `env_release` 走 `https://10.102.124.50` + `/jcjx-prod-api`，确认在车场内网或 VPN |
| 启动白屏 | 先看 logcat 是否有 `AndroidRuntime`，再看 `AppLogSink.lastTag` 停在哪一步 |
| 热重载不生效 | 改的是 `main` / 全局单例 / 依赖，改用 `R` 热重启 |
| 断线后想接着调 | `flutter attach -d <设备号>` |
| 多台设备报错 | 加 `-Serial`，不要靠猜 |

## 边界

- 不要为了调试在业务代码里留临时打印，用 `AppLogSink.logTagged`，改完保留正式日志。
- 不要在用户手持机上后台常挂 logcat，调试结束 `-Action stop`。
- 自动化脚本只负责「装/起/抓/停」，不替用户点业务按钮；要驱动 UI 需另配自动化桥（见下）。

## 更强的 UI 自动化（可选）

如果需要 AI 自己点按钮、填表、滑动来跑完整流程，社区有 `flutter-skill-mcp`（npm 包）：它对运行中的 Flutter 应用提供截图、点击、输入、滚动、断言能力，通过 MCP 接入。代价是要装 Node 环境、改 MCP 配置，且需要以 debug 模式运行。

在没接入它之前，用 `dev_run.ps1` + `screenshot.ps1` + `uiautomator dump`（截图脚本带 `-UiDump`）已经能覆盖「起服务 → 抓日志 → 截图核对」这条主线。
