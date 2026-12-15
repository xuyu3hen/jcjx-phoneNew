# 代码风格与目录约定

## 目录

```text
lib/
├── main.dart / main_env_dev.dart / main_env_test.dart / main_env_release.dart
├── flavors.dart            # 环境配置唯一出口（F.baseURL / F.apiPrefix / F.id）
├── index.dart              # 全局 barrel，页面里优先 import '../index.dart'
├── api/                    # AppApi 基类 + 各业务域接口
├── models/                 # 数据模型（json_serializable，*.g.dart 由 build_runner 生成）
├── pages/                  # 跨页面复用的业务组件/子视图
├── routes/                 # 页面，按业务域分子目录（production / vehicle28 / duigui / person ...）
├── services/               # 本地服务（售后本地库、日志上报等）
├── states/                 # provider 状态
├── utils/                  # 日志、通用函数
├── widgets/                # 通用 UI 组件
└── zjc_common/             # 公共底座
```

## 页面写法

- 文件名 `snake_case.dart`，类名 `PascalCase`（后缀 `Page` 或 `Route`，与所在目录保持一致）。
- 新建页面后必须在 `lib/routes/index.dart` 增加 `export '<sub>/<file>.dart';`，否则其他页面无法通过 barrel 引用。
- 标准骨架：

```dart
class XxxPage extends StatefulWidget {
  const XxxPage({super.key});

  @override
  State<XxxPage> createState() => _XxxPageState();
}

class _XxxPageState extends State<XxxPage> {
  var logger = AppLogger.logger;

  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('页面标题'),
      ),
      body: ...,
    );
  }
}
```

用 `scripts/new_page.ps1` 生成，避免手抄样式。

## 常用约定

- 导航：`Navigator.push(context, MaterialPageRoute(builder: (_) => XxxPage()))`，项目不使用命名路由表。
- Toast：`showToast('文案')`（`lib/common/funs.dart` 包装 bot_toast），不要直接用 `ScaffoldMessenger`。
- 弹窗：`flutter_smart_dialog`，轻提示用 `showToast`。
- 日志：`AppLogger.logger`；需要落盘+分块打印的大对象用 `AppLogSink.logTagged(tag, value)`。
- 状态：`provider` + `lib/states/`；页面内部状态用 `setState`，不要为一次性需求引入新状态管理方案。
- 屏幕适配：`flutter_screenutil` 已初始化，尺寸优先用现有写法，不要混用多种适配方式。
- 多语言：`intl` 已接入，但业务文案直接写中文即可。

## 对标标准

改造机统28 相关表单/列表时，以 `lib/routes/vehicle28/submit_28.dart` 与 `submit28_manage.dart` 为唯一参照：

- 两者除字段差异外视觉、结构、校验流程完全一致；
- 有分歧时不要自行发挥，先确认哪一版是目标。

其他通用参照：

- 列表 + 下拉刷新 + 预加载：`lib/routes/production/repair_train.dart`、`repair_train_manage.dart`
- 搜索 + 逐级展开：`lib/routes/production/repair_train_progress.dart`
- 消息中心与已读：`lib/routes/message_center_page.dart`

## 提交

- 一轮功能改完、`preflight.ps1` 通过后再一次性 commit + push，不要每步提交。
- commit message 沿用现有风格：`feat: 中文描述` / `fix: 中文描述` / `chore: ...` / `debug: ...`，必要时在描述后带版本号 `（1.2.35）`。
- 不提交 `tmp/`、`build/`、`.dart_tool/`、截图等本地产物。

## 禁止

- 不要做「顺手重构」：改 A 功能时不重排 B 文件的代码、不删「看起来没用」的分支。
- 不要引入新依赖解决小问题，先看 `pubspec.yaml` 里已有什么。
- 不要在页面里直接写死接口地址、包名、环境判断。
