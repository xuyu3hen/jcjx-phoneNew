# 提交与推送

## 三条纪律

1. **一轮改完再提交**：不要每改一步就 commit，等 `preflight.ps1` 通过、功能验证完，一次性提交。
2. **只提交业务代码与必要配置**：`tmp/`、`build/`、`.dart_tool/`、`*.docx`、`analyze_out.txt`、`.trae/attachments/` 已在 `.gitignore` 里，脚本再兜一层。
3. **提交信息写业务**：不写「修改了某文件」「更新代码」，要让人只看 message 就知道这轮做了什么。

## 分支与远程

| 远程 | 地址 | 用途 |
|---|---|---|
| `origin` | gitee（SSH） | 主仓库，默认推这个 |
| `github` | GitHub | 镜像，需要同步时单独推 |

当前分支是 `main`。禁止 force push，脚本不提供该能力，也不做 `--amend` 已推送的提交。

## commit message 规范

格式：`<type>: <业务描述>（可选版本号）`

| type | 用途 |
|---|---|
| `feat` | 新增功能、流程调整 |
| `fix` | 修 bug、字段映射错误 |
| `chore` | 配置、依赖、仓库整理 |
| `docs` | 只改文档 |
| `perf` | 纯性能优化 |
| `debug` | 临时排查提交（尽量少） |

写法要求：

- 动词开头：新增 / 优化 / 修复 / 统一 / 调整 / 移除。
- 一条 message 覆盖 2~4 个要点，用「，」连接，不要写成流水账。
- 版本号只在发版相关时带，格式 `（1.2.37）`。
- 不写「代码优化」「若干修改」这类空话。

仓库里的真实示例：

```
feat: 机统28安指派工流程与自检自修互检专检，管理端三Tab查询派工，日志落盘上报
feat: 车间自修统一改为车间派工，作业列表待办置顶
fix: listAllRole与getUserListByRoleIdList响应双层data嵌套解包(对齐Web端request.js)
chore: 忽略本地生成物，停止跟踪 tmp 调试日志
```

## commit.ps1

```powershell
# 看当前变更、自动排除不该提交的文件
pwsh .trae\skills\jcjx-phone-flutter\scripts\commit.ps1 -Action status

# 只生成建议 message，不动仓库
pwsh .trae\skills\jcjx-phone-flutter\scripts\commit.ps1 -Action message

# 暂存安全文件并提交（message 必填）
pwsh .trae\skills\jcjx-phone-flutter\scripts\commit.ps1 -Action commit -Message "feat: 消息中心已读逻辑调整（1.2.37）"

# 推送当前分支到 origin（默认），或同步 github
pwsh .trae\skills\jcjx-phone-flutter\scripts\commit.ps1 -Action push
pwsh .trae\skills\jcjx-phone-flutter\scripts\commit.ps1 -Action push -Remote github

# 只打印将执行的 git 命令
pwsh .trae\skills\jcjx-phone-flutter\scripts\commit.ps1 -Action commit -Message "..." -DryRun
```

## 提交前自查

1. `preflight.ps1` 是否通过（analyze 无 error）。
2. 变更清单里有没有本地临时文件、截图、docx。
3. 是否涉及线上打包 → 版本号是否已递增。
4. message 是否说明了**业务效果**，而不是改了哪些文件。
5. 提交后是否要同时推 `github`。

## 不要做

- 不要 `git push -f`，不要跳过钩子（`--no-verify`）。
- 不要把 `android/key.properties`、`local.properties` 提交上去（已忽略，别手动加）。
- 不要在功能没验证完时用「临时提交」占位。
- 不要自动改版本号，版本号由发版流程决定。
