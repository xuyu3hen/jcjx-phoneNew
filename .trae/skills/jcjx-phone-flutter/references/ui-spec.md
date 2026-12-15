# UI 规范

## 配色

| 用途 | 色值 |
|---|---|
| AppBar 背景 | `#1E40AF`（白字） |
| 页面背景 | `#F1F5F9` |
| 机车信息区块 | 琥珀橙 |
| 施修明细区块 | 青蓝 |
| 签收流程区块 | 玫紫 |
| 主按钮 | 深蓝渐变圆角胶囊 |

要求：顶部深蓝渐变标题卡 → 内容区白色圆角卡片 → 底部主按钮深蓝渐变胶囊。同一业务流程的多个页面（如 `submit_28.dart` 与 `submit28_manage.dart`）除字段差异外视觉必须完全一致。

## 键盘遮挡（有输入框的页面必做）

1. `Scaffold` 显式 `resizeToAvoidBottomInset: true`。
2. ListView 用 `LayoutBuilder` 动态计算底部 padding：

```dart
padding: EdgeInsets.only(
  bottom: MediaQuery.of(context).viewInsets.bottom + 100,
)
```

3. `showModalBottomSheet` 外层包 `Padding(bottom: MediaQuery.of(context).viewInsets.bottom)`。
4. 移除 ListView 的固定高度限制，否则键盘弹出会 `sizeoverflow`。

## 布局坑

- 卡片内 `Row` 需要等高时外层包 `IntrinsicHeight`，否则会出现无限高度崩溃。
- 顶部多标签用 `Wrap` 自动换行，不要横向滚动。
- 功能入口图标每行固定 3 个，按权限过滤后自动补齐，不允许留空位（参考 `normal_mainpage.dart` 的 `_FeatureEntry`）。

## 图片与视频

- 预览统一 `PhotoPreviewDialog.show`（`lib/routes/production/photo_preview.dart`），所有机统28 卡片保持一致。
- 本地上传预览用 `Image.file` 直接读 `asset.file`；视频显示缩略帧 + 播放角标；仅文件读取失败时回退缩略数据。

## 状态徽章

机统28 卡片状态直接由 `completeStatus` 映射，不用 `status` 字段：

| 值 | 文案 | 颜色 |
|---|---|---|
| 0 | 待施修 | 橙 |
| 1 | 待派工 | 黄 |
| 2 | 待互检 | 蓝 |
| 3 | 待专检 | 紫 |
| 4 | 已完成 | 绿 |
| 5 | 已放行 | 深绿 |
| 6 | 已开工 | 青 |

徽标样式参考调令卡片：字号 13 加粗，内边距 `10,4`，圆角 6。

## 文案

- 界面文案用中文，专业名词与后端字段保持一致（如「车间」「班组」「机统28」「修程」）。
- 必填校验提示要指出具体缺失项，不要只写「请完善信息」。
- 空值展示：机统28 卡片字段为空直接留白，不加「暂无」；仪表类无数据用 `—` 占位。
