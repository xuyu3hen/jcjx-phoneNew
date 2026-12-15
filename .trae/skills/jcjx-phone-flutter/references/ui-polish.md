# UI 打磨：排版 / 渲染 / 交互流畅度

界面打磨不是重做设计。本项目没有 `lib/theme/`，颜色、字号、圆角全是内联常量，所以打磨的基准只能来自于现有页面，不能另起一套设计系统。

## 0. 开工前

1. **锁定参照屏**：默认以 `submit_28.dart`、`repair_train.dart`、`normal_mainpage.dart` 中已完成且用户认可的页面为基准。
2. **先取证再动手**：`pwsh .trae\skills\jcjx-phone-flutter\scripts\screenshot.ps1 -Name before_页面名`，截图看现状。
3. **一轮只改 1 个页面、只做一类问题**，改完再截一张 `-Name after_页面名` 对比。
4. 需要动结构或新增动画时，先停下来问，不要顺手重构。

## 1. 排版与视觉一致性

### 现有基准（实测统计，不要擅自偏离）

| 维度 | 现状基准 |
|---|---|
| 主色 | AppBar `#1E40AF`（27 处），页面背景 `#F1F5F9` |
| 字号档位 | 11 / 12 / 13 / 14 / 16 / 18，主力是 12、13、14；`12.5` 这类半档有 57 处，属于历史遗留，**新代码不要再用** |
| 圆角 | 卡片 `10`，按钮/标签 `8`，小徽标 `6`（这是出现最多的三档） |
| 阴影 | 已有 129 处 `BoxShadow`，沿用现有强度，不要加新的「悬浮感」 |
| 卡片 | 白底 + 圆角 10 + 内边距 12~16，卡片间距 12 |

### 检查表

- **层级**：一屏只有一个主操作按钮；标题 / 副标题 / 正文 / 辅助文字最多 4 级差异，靠字号 + 字重 + 颜色三者区分，不要只靠颜色。
- **间距**：统一 8 的倍数（8 / 12 / 16 / 24），同一屏内同类间距必须一致。
- **对比度**：正文与背景对比度不低于 4.5:1；白色文字只出现在 `#1E40AF` 及更深的底色上，浅色底禁止白字。
- **对齐**：卡片内左边缘对齐，标签列宽度用固定值或 `IntrinsicWidth`，避免因文案长度不同而参差。
- **截断**：长文本最多 2 行 + 省略号；不允许出现半截字、溢出黄条。
- **一致性**：同一业务的多个页面（`submit_28` 与 `submit28_manage`）字段块顺序、标题样式、按钮样式必须完全一致。
- **状态色**：机统28 的 7 种状态色以 `ui-spec.md` 的映射表为准，不要改。

### 禁止

- 不新增字体、不改主色、不新增圆角/阴影档位。
- 不引入 Material 3 主题体系，不为了「统一」去批量改全项目颜色。
- 不把 `#1E40AF` 之类的颜色抽成全局常量（那是重构，不是打磨，需要单独确认）。

## 2. 渲染性能体检

### 先量化，再动手

```powershell
# 长列表写法分布
$f = (Get-ChildItem lib -Recurse -Filter *.dart).FullName
foreach ($p in 'ListView.builder','ListView.separated','ListView(','SingleChildScrollView','RepaintBoundary','AnimationController') {
  "$p : $((Select-String -Path $f -Pattern $p -SimpleMatch | Measure-Object).Count)"
}
```

当前基线：`ListView.builder` 81、`ListView.separated` 39、`ListView(` 66、`SingleChildScrollView` 87、`RepaintBoundary` 0、`AnimationController` 0。

### 检查表

- **长列表**：超过 50 项的列表必须用 `ListView.builder` / `ListView.separated`；用 `Column(children: items.map(...))` 一次性构建是本项目最大的卡顿源。改成懒加载时，item 高度必须固定或可预估，否则先只改最热的一屏验证。
- **阻塞式预加载**：`repair_train_progress.dart`、`repair_train.dart` 这类超大页面在 `build` 里做数据加工会直接掉帧，重计算移到 `initState` / 缓存字段，不要在 `build` 里 `map` / `where` 大数组。
- **局部刷新**：避免整页 `setState`，只重建变化的子树（把列表项抽成独立 `StatefulWidget`，或用已有的缓存字段）。
- **RepaintBoundary**：滚动列表的卡片、图片、`graphview` 图表外包一层 `RepaintBoundary`。
- **const**：静态 widget 一律加 `const`。`analysis_options.yaml` 里已把 `prefer_const_constructors` 关掉，所以 analyze 不会提醒，必须手动检查。
- **图片**：列表缩略图用 `cacheWidth` 限制解码尺寸；不要在小卡片里解码原图。
- **文件体量**：`repair_train_progress.dart` 已 6800+ 行，改动时只做局部替换，不整体重排；要拆分需单独提需求。

### 采集证据

```powershell
# 帧耗时（先 reset 再操作页面，最后取数据）
adb shell dumpsys gfxinfo com.jcjx_phone_release reset
adb shell dumpsys gfxinfo com.jcjx_phone_release framestats

# 过度绘制
adb shell dumpsys SurfaceFlinger --latency
```

要求：每轮只做一类优化，改完在同一台真机、同一屏复测，帧耗时数字变好才算有效。

## 3. 交互流畅度

- **点击反馈**：任何可点区域 300ms 内必须有反馈（按下态 / loading / Toast），不能点完毫无动静。
- **加载态**：请求超过 300ms 显示 loading；超过 3s 提供可取消或重试；失败保留现场，不清空已填内容。
- **防重复提交**：复用现有 flag 写法（如 `_isLoggingIn`），不要每次新造一套。
- **键盘**：提交前先 `FocusScope.of(context).unfocus()`，避免提交后键盘还挡着结果。
- **页面切换**：统一 `MaterialPageRoute`，不加自定义转场；本项目目前没有任何转场动画，新增动效必须单独确认。
- **返回刷新**：从业务页返回列表或消息中心时，无条件刷新列表与未读计数（规则见 `business-rules.md`）。
- **节奏一致**：提交成功后「Toast → 返回上一页 → 列表刷新」三步顺序固定，不要让有的页面先返回再 Toast。

## 4. 验收

1. 改前 / 改后截图各一张（`screenshot.ps1`，加 `-UiDump` 可同时导出控件树核对文案截断）。
2. `preflight.ps1` 通过。
3. 人工过一遍：只有一个主操作、无溢出、无半截字、加载态存在、返回会刷新、键盘不遮挡。

## 5. 与社区 skill 的关系

社区有 `design-polish`（ChunkyTofuStudios）这类成熟 skill，但它假定 `lib/theme/` + `ThemeExtensions` + Material 3，且依赖模拟器。本项目不满足前提，**不要直接套用**；如果要借鉴，只用它的「先锁参照屏、再改、最后独立评审」流程，配色与组件仍以本文件为准。
