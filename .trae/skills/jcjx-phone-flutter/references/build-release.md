# 构建与发布

## 三套 flavor

| flavor | 应用名 | applicationId | 入口 |
|---|---|---|---|
| `env_dev` | 机车检修(本地) | `com.jcjx_phone_dev` | `lib/main_env_dev.dart` |
| `env_test` | 机车检修(测试) | `com.jcjx_phone_test` | `lib/main_env_test.dart` |
| `env_release` | 机车检修 | `com.jcjx_phone_release` | `lib/main_env_release.dart` |

环境差异集中在 [flavors.dart](../../../../lib/flavors.dart)：`F.baseURL`、`F.apiPrefix`（release 追加 `/jcjx-prod-api`）、`F.title`、`F.id`。新增环境相关逻辑必须走 `F`，禁止在业务代码里散写 URL 或包名。

## 常用命令

```powershell
# 本地调试
flutter run -t lib/main_env_dev.dart

# 线上打包（固定命令，不可改写参数顺序）
flutter build apk --target-platform android-arm --flavor env_release -t lib/main_env_release.dart --no-tree-shake-icons
```

也可直接跑仓库根目录的 `build_release.bat`（先清 `build\app\outputs` 再打包）。

产物路径：`build\app\outputs\flutter-apk\app-env_release-arm-release.apk`。

## 版本号规则

`pubspec.yaml` 的 `version` 形如 `1.2.36+2026121401`：

- 前半段是 `versionName`，**每次线上打包必须递增小版本号**（`1.2.36` → `1.2.37`）。
- 后半段是 `versionCode`，格式 `YYYYMMDD` + 两位构建序号（同日第二次打包用 `02`）。
- build-number 必须递增，否则覆盖安装失败。

## 打包前检查

1. `flutter analyze` 无 error。
2. 版本号已按上述规则递增。
3. 确认打包的是 `env_release`，不要把 dev/test 包发出去。
4. 打包耗时较长，先告诉用户在打包，不要中途改代码。

## 注意

- 用户没有明确说「打包/出包」时，不要执行 `flutter build`。
- 多版本配置来自 `flutter_flavorizr`，改 flavor 名称需同步改 `pubspec.yaml` 的 `flavorizr` 段和 `lib/flavors.dart`。
- test 环境的图标是 `img/logo4.jpg`，图标资源不要随意替换。
