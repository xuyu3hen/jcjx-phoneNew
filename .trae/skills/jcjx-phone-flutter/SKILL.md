---
name: jcjx-phone-flutter
description: 机车检修手持机 Flutter 客户端开发规范，覆盖 flavor 打包发布、日志落盘排查、接口封装、UI 配色与键盘遮挡、机统28等业务硬约束、页面脚手架。在本项目新增或修改 Flutter 页面、接口、打包、排查线上日志时使用，不适用于其他项目。
---

# jcjx-phone Flutter 客户端开发

`lib/` 下约 230 个 dart 文件，按 `api / models / pages / routes / services / states / utils / widgets` 分层。本 skill 把散落在项目记忆和 `doc/` 里的规范压成可执行流程。

## 开工前先定位

按任务类型只读需要的参考文件，不要全量加载：

| 任务 | 读什么 |
|---|---|
| 新增/改造页面、路由 | `references/code-style.md` + `references/ui-spec.md` |
| 界面打磨、排版/卡顿/交互节奏 | `references/ui-polish.md` |
| 调接口、加字段、看响应 | `references/api-conventions.md` |
| 打包、发版、改版本号 | `references/build-release.md` |
| 用户反馈线上异常、字段不对 | `references/logging-debug.md` |
| 启动应用、自动跑起来调试、看运行日志 | `references/dev-run.md` |
| 机统28 / 故障处置单 / 调令 / 调查清单 | `references/business-rules.md` |
| 提交代码、写 commit message、推送 | `references/git-commit.md` |

## 标准工作流

1. **定位现状**：先 Grep 找同类页面（如 `submit_28.dart`、`submit28_manage.dart`），读现有实现，再动手。禁止凭想象自定义写法。
2. **改代码**：新增页面用 `scripts/new_page.ps1` 出骨架；接口方法加到对应 `lib/api/*_api.dart`。
3. **跑起来验证**：用 `scripts/dev_run.ps1 -Action launch` 冷启动并抓日志，`-Action flutter` 起热重载会话，`-Action stop` 收尾。
4. **自检**：跑 `pwsh .trae\skills\jcjx-phone-flutter\scripts\preflight.ps1`，要求 analyze 无 error、版本号合法。
5. **提交**：用 `scripts/commit.ps1 -Action status` 核对变更，`-Action message` 生成草稿后改成业务描述，再 `-Action commit` + `-Action push`。一轮改完只提交一次。

## 硬性纪律

- 用户说「打包」才打包；日常改完只跑 `flutter analyze` 和基础测试，不自动出 APK。
- 线上打包必须递增小版本号（如 `1.2.36` → `1.2.37`），build-number 用 `YYYYMMDD` + 两位序号。
- 不擅自重构、不清理「看起来没用」的代码、不动与本次需求无关的文件。
- 有输入框的子页面必须处理键盘遮挡（见 `references/ui-spec.md`）。
- 接口日志必须同时落盘，排查一律 `pwsh tools\pull_logs.ps1` 后直接读 `tmp/logs/`，禁止让用户去调试控制台复制日志。
- 业务字段以后端返回为准，不合并、不兜底、不造默认值。

## 脚本

- `scripts/new_page.ps1` 按项目模板生成页面骨架，可选自动注册到 `lib/routes/index.dart`。
- `scripts/preflight.ps1` 改完代码后的统一自检（版本号校验 + 路由注册检查 + flutter analyze）。
- `scripts/screenshot.ps1` 真机/模拟器截图与控件树导出，默认落 `tmp/screenshots`，用于改前改后对比。
- `scripts/dev_run.ps1` 自动运行与调试：列设备、冷启动、按进程抓 logcat、拉落盘日志、起热重载会话、强停收尾。
- `scripts/commit.ps1` 提交助手：过滤本地产物、生成 message 草稿、暂存提交、推送 origin 或 github。

## 参考文件

- `references/code-style.md` 目录结构、页面写法、命名与对标标准
- `references/ui-spec.md` 配色、卡片、键盘遮挡、图片预览、状态徽章
- `references/ui-polish.md` 排版一致性、渲染性能体检、交互流畅度、验收清单
- `references/api-conventions.md` Dio 封装、接口写法、日志格式
- `references/build-release.md` 三套 flavor、打包命令、版本规则
- `references/logging-debug.md` 日志落盘与拉取排查
- `references/dev-run.md` 运行模式、自动启动抓日志、热重载、常见故障
- `references/business-rules.md` 机统28、故障处置单、调令、调查清单硬约束
- `references/git-commit.md` 提交纪律、message 规范、分支与远程、排除清单
