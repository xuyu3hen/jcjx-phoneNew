# jcjx-phone — 机车检修手持机客户端 Code Wiki

> 面向开发者的结构化代码知识地图。覆盖架构、模块、关键类与函数、状态管理、网络层、预加载机制、构建与运行。

---

## 1. 项目概览

| 项 | 说明 |
|---|---|
| 仓库 | `jcjx-phone` |
| 语言 | Dart 3.x (SDK `>=3.0.5 <4.0.0`) |
| 框架 | Flutter |
| 运行平台 | **仅 Android**（手持机 + 扫码枪），iOS 工程仅保留 |
| 当前版本 | `1.2.7+2026101201`（pubspec.yaml） |
| 版本管理 | `flutter_flavorizr` 三 flavor：`env_dev` / `env_test` / `env_release` |
| 主要业务 | 机务段机车检修移动作业：开工点名、机车入段、检修作业、机统28提报、检修调令、检修进度、调车、离段确认、售后登记、离线模式 |
| 工程规模 | `lib/` 约 **200 个 Dart 文件**，覆盖 UI 页面、API 层、数据模型、状态管理、通用组件 |

### 顶层目录一览

```
jcjx-phone/
├── android/            # Android 原生工程（flavor 配置 / 权限 / 竖屏锁定）
├── apk-distribution-server/  # APK 版本发布后端（Java Spring Boot，独立部署）
├── assets/             # 图片、证书、空态资源
├── docs/               # 发布 / CI / 运维文档
├── img/                # 开发用图标
├── ios/                # iOS 工程（保留，非当前重点）
├── jsons/              # 测试 / mock JSON 数据
├── lib/                # ⭐ 主要源码（见第 3 节）
├── test/               # Flutter 单元测试
├── pubspec.yaml        # 依赖 & flavor & asset & 版本号
└── README.md
```

---

## 2. 整体架构

### 2.1 分层视图

```
┌──────────────────────────────────────────────────────────────┐
│  Entry / Flavor                                               │
│  main.dart + main_env_*.dart + flavors.dart                  │
├──────────────────────────────────────────────────────────────┤
│  Root Widget                                                  │
│  MyApp (MaterialApp + MultiProvider)                         │
├──────────────────────────────────────────────────────────────┤
│  Pages / Routes                                               │
│  lib/routes/* + lib/pages/my_home_page.dart                   │
│  ├─ login.dart 登录页（SM2加密 / 历史账号 / 离线入口）          │
│  ├─ normal_mainpage.dart 首页（权限过滤的功能图标 3×N 网格）     │
│  ├─ main_page.dart 主框架（底部 Tab + 侧抽屉）                  │
│  ├─ message_center_page.dart 消息中心                          │
│  ├─ offline_mode_page.dart 离线模式主页                        │
│  ├─ production/*  检修作业核心：入段、作业、调令、进度、JT28…    │
│  ├─ vehicle28/*   机统28提报、派工、作业（工单生命周期）         │
│  ├─ rotable/*     周转件 / 扫码                                │
│  └─ person/*      个人中心 / 关于                               │
├──────────────────────────────────────────────────────────────┤
│  State Management (Provider + Global Singleton)               │
│  ProfileChangeNotifier / UserModel / ThemeModel               │
│  Global (profile + repairProcInfo + cached* + preload futures)│
├──────────────────────────────────────────────────────────────┤
│  Services                                                     │
│  AfterSaleLocalService (离线售后本地持久化 + 队列同步)           │
├──────────────────────────────────────────────────────────────┤
│  Widgets / ZJC Common / Config                                │
│  FeatureContainer / EntryTrainItem / KColors / filter_data…   │
├──────────────────────────────────────────────────────────────┤
│  Models (json_serializable)                                   │
│  pagelist.dart / profile.dart / permissions.dart /            │
│  formData/* / jtData/* / prework/* / searchWorkPackage/*      │
├──────────────────────────────────────────────────────────────┤
│  API Layer (Dio)                                              │
│  AppApi（Dio 实例 + init） / LoginApi / ProductApi / JtApi    │
└──────────────────────────────────────────────────────────────┘
```

### 2.2 关键设计模式

1. **Barrel 导出** — 每个子目录都有 `index.dart` 聚合导出；`lib/index.dart` 是整个项目的统一入口
2. **全局单例 + Provider 混合** — 业务/缓存状态挂在 `Global` 静态成员上；需要响应式 UI 时用 `Provider`（`UserModel` / `ThemeModel`）
3. **Future 去重式预加载** — `Global.startXXXPreload()` 用 `??=` 模式缓存 Future，登录时启动、页面进入时 `await` 复用，避免重复请求
4. **离线优先** — `AfterSaleLocalService` 实现本地队列 + 联网自动同步（登录成功后后台触发）
5. **分层 API 继承** — 所有 Api 类继承 `AppApi`，共享 `dio` / `dio2` 实例和初始化逻辑
6. **flavor 切换通过独立 main 入口** — `main_env_dev.dart` 先设置 `F.appFlavor` 再调用 `main()`

---

## 3. 目录与模块职责

### 3.1 `lib/` 顶层入口

| 文件 | 职责 |
|---|---|
| `main.dart` | 真正的 `main()`：`TextInputBinding` → 竖屏锁定 → 全局异常兜底 → `Global.init()` → `runApp(MyApp)` |
| `main_env_dev.dart` / `main_env_test.dart` / `main_env_release.dart` | 三 flavor 的薄入口：设置 `F.appFlavor` 后调用 `main.dart` 的 `main()` |
| `flavors.dart` | `F` 类：`appFlavor` 枚举、`baseURL` / `appBaseURL` / `id`、版本号缓存（`PackageInfo`） |
| `myapp.dart` | `MyApp` Widget：`MultiProvider`（`ThemeModel`, `UserModel`）、`MaterialApp`（`FlutterSmartDialog` + `BotToast`、路由表 `main_page/login/offlineMode/afterSaleTempRepairRegister`） |
| `index.dart` | 全部 barrel 聚合导出（routes / models / common / states / widgets / utils / api + 常用第三方） |
| `app.dart` | 旧的 flavor banner App（目前未使用，被 `myapp.dart` 取代） |

### 3.2 `lib/api/` — 网络层

| 文件 | 职责 |
|---|---|
| `app_api.dart` | **基类**；两个 Dio 实例（`dio` / `dio2`），从 `F.appBaseURL` 取 baseUrl；`init()` 设置 token header、生产环境 `/jcjx-prod-api` 前缀拦截器、禁用 SSL 校验 |
| `login_api.dart` | 登录相关：`getProfile()`（`/auth/login` SM2 加密密码）、`getpermissions()`（`/system/user/getInfo`）、`getRouters()`（`/system/menu/getRouters`，用于权限过滤）、`getMessageInfo()` |
| `production_api.dart` | **最大的业务 API 类**（约 1800 行）：入段、修程、机型、作业包、调车、调令、进度、消息、故障处置单（`manualPublish` / `update` / `selectAll`）、机统28（`jt28SaveOrUpdate`）、上传文件（Multipart）；统一 `_logLargeTagged`（BEGIN/END 包裹、分块 700 字符）、`_handleException`（DioException 细分） |
| `jt_api.dart` | 机统28专用：`uploadJt` / `uploadMixJt`（图片/视频）、`uploadJt28` / `dispatchJt28`（保存 / 派工）、`getAllConfigTreeByCode`（零部件树） |
| `update.dart` | 应用内更新（`FlutterXUpdate` 封装） |

**API 层通用模式**：
```dart
class ProductApi extends AppApi {
  Future<List<RepairGroup>> getTrainEntryAndDynamics(Map<String, dynamic>? params) async {
    try {
      final r = await AppApi.dio.get('/dispatch/trainEntry/getTrainEntryAndDynamics', queryParameters: params);
      // 从多层嵌套 (r.data['data']['data']) 解析业务数据
      return (r.data['data']['data'] as List).map((e) => RepairGroup.fromJson(e)).toList();
    } catch (e) {
      _handleException(e);  // 统一 toast
      return const [];
    }
  }
}
```

### 3.3 `lib/common/` — 全局与通用

| 文件 | 职责 |
|---|---|
| `global.dart` | **核心全局状态**（见第 5.2 节） |
| `funs.dart` | 顶层工具函数：`showToast`（SmartDialog）、`formatTrainNumWithEnds`（车号带端位拼接）、`gmAvatar`（CachedNetworkImage）、`showLoading` |
| `app_constant.dart` | 常量（目前仅一个 TextStyle） |

### 3.4 `lib/config/`

| 文件 | 职责 |
|---|---|
| `colors.dart` | `KColors`（微信风格主题）+ `Colours`（另一套蓝紫主题），暗黑模式已预留但未启用 |
| `filter_data.dart` | 筛选 / 过滤枚举、静态数据（修程 / 动态类型选项等） |
| `loadCA.dart` | 加载 CA 证书的工具（已注释，当前统一禁用 SSL 校验） |

### 3.5 `lib/models/` — 数据模型

所有模型使用 `json_serializable`（`build_runner` 生成 `*.g.dart`）。按业务域分组：

| 目录 | 核心模型 | 用途 |
|---|---|---|
| 根 | `Profile`, `Permissions`, `AccessToken`, `PageList`, `CacheConfig`, `MaterialStore`, `Package`, `Rotable`, `MyApkVersion` | 登录/权限/全局 |
| `formData/` | `Datalist`, `DynamicTypeList`, `JcTypeList`, `RepairProcList`, `RepairTimesList`, `TrainEntryList`, `RepairPlanList` | 入段 / 修程 / 机型 |
| `jtData/` | `GroupDataList`, `IndividualTaskPackage`, `PackageBaseList`, `PackageUserList`, `PatchList`, `JtTypeList`, `RepairProc`, `TrainEntryByNodeCode` | 机统28 |
| `prework/` | `MainStructure`, `RepairMainNode`, `RepairSys`, `RepairTimes`, `PackageUser`, `WorkInstructPackageUser` | 预检 / 开工前 |
| `getWorkPackage/` | `GetWorkPackage`, `Repair` | 作业包 |
| `searchWorkPackage/` | `MainNode`, `SecondPackage`, `UserList` | 搜索作业包 |
| `enterDepot/` | `TrainLocation`, `TrainNum` | 机车入段 |

### 3.6 `lib/routes/` — UI 页面

#### 3.6.1 根级路由

| 文件 | 关键说明 |
|---|---|
| `login.dart` | 登录页。SM2 加密密码、历史账号、记住密码、XUpdate 版本检查、登录成功后**并行启动**：`AppApi.init()` → `getRouters()` → `startRepairProgressPreload()` + `preloadRepairData()` + `preloadFaultHandlePermission()` + 离线同步 |
| `normal_mainpage.dart` | **首页**。`_FeatureEntry` 统一声明功能 → `_canShowByRouterTitle` 按后端权限（`Global.phoneChildrenMetaTitles`）过滤 → 每 3 个一行，空位自动补齐。功能覆盖：开工点名、机车入段、检修作业、报机统28（管理）、检修调令、检修进度、调车、调车计划查询、离段确认、售后登记 |
| `main_page.dart` | 主容器：底部 Tab + 侧抽屉（个人中心 / 退出登录） |
| `message_center_page.dart` | 消息中心：按 `shuntingType` 分类展示（调令、通知、故障处置单、调查清单等 23 种 noticeMap） |
| `main_scanner.dart` / `qr_searchpage.dart` | 扫码入口（手持机扫码枪 + 摄像头二维码） |
| `offline_mode_page.dart` | 离线模式：展示本地待同步队列，点击「售后登记」进入离线表单 |

#### 3.6.2 `production/` — 检修作业核心

| 文件分组 | 关键文件 | 说明 |
|---|---|---|
| 入段 | `sec_enter_modify_new.dart`, `enter_list.dart` | 机车入段细录、入段列表 |
| 开工 / 作业 | `repair_train.dart`, `repair_train_manage.dart`, `repair_train_temp.dart`, `repair_info.dart`, `pre_train_work.dart`, `pre_dispatch_work.dart` | 开工点名、全部机车派工、用户作业机车、入段修程信息、预检、派工前作业 |
| 调令 / 进度 | `repair_train_progress.dart`, `jt28_dispatch_page.dart`, `jt28_search.dart` | **检修调令（故障处置单核心页）**：三级加载 + 搜索自动逐级展开；发布模式 `noticeType=22`、填写模式 `fillStatus=0/1/2` |
| 机统28 | `jt_assign.dart`, `jt_assign_team.dart`, `jt_work.dart`, `jt_repair.dart`, `jt_show.dart`, `jt_startwork.dart`, `mutual_*.dart`, `special_*.dart` | JT28 派工、开工、作业、完检、专检、互检 |
| 调车 | `train_shunting_package_page.dart`, `train_departure_confirm_page.dart` | 调车计划 / 离段确认 |
| 售后 | `after_sale_temp_repair_register_page.dart`, `submit_fault.dart`, `temporary_repair_info_page.dart` | 售后临修登记、故障提报、查询 |
| 工单详情 | `task_package_detail_list.dart`, `task_content_details_page.dart`, `team_people.dart`, `search_work_package.dart`, `get_work_package.dart` | 作业包列表 / 详情 / 搜索 |

#### 3.6.3 `vehicle28/` — 机统28工单

| 文件 | 说明 |
|---|---|
| `submit_28.dart` | **作业版提报表单**：必填校验、图片/视频上传、派工方式切换（工长派工 vs 自检自修） |
| `submit28_manage.dart` | **管理版提报表单**：多 `repairScheme` / `faultAssumption` 字段，无部门字段 |
| `taskpackage/*.dart` | 工单生命周期：`task_package.dart`（列表）、`certain_package.dart`（作业项）、`proc_node_list.dart`（工序节点）、`package_viewer.dart`（查看） |
| `roll_call/*.dart` | 开工点名 |
| `dispatch_list.dart` / `repair_list.dart` / `mutual_list.dart` / `special_list.dart` | 各角色工单列表 |

#### 3.6.4 `person/` — 个人中心

| 文件 | 说明 |
|---|---|
| `person_page.dart` | 个人中心主页 |
| `mypageitems.dart` | 退出登录、版本号（震动开关已移除） |
| `aboutapppage.dart` | 关于 App |

### 3.7 `lib/services/`

| 文件 | 说明 |
|---|---|
| `after_sale_local_service.dart` | **离线售后登记核心服务**（单例）：图片写入沙盒、草稿持久化、待同步队列、`syncAllPending()` 后台上传 |

### 3.8 `lib/states/` — Provider 状态

| 文件 | 类 | 说明 |
|---|---|---|
| `profile_change_notifier.dart` | `ProfileChangeNotifier` | 基类：`notifyListeners` 时自动 `Global.saveProfile()` 持久化 |
| | `UserModel` | 封装 `accessToken`；`isLogin` getter |
| | `ThemeModel` | 主题色（蓝色等 5 色）切换；持久化到 `Global.profile.theme` |

### 3.9 `lib/utils/`

| 文件 | 说明 |
|---|---|
| `logger.dart` | `AppLogger` 单例，全局统一 Logger |
| `index.dart` | barrel |

### 3.10 `lib/widgets/` — 业务通用组件

| 文件 | 说明 |
|---|---|
| `feature_container.dart` | 首页功能图标卡片 |
| `entrytrain_item.dart` | 机车条目卡片 |
| `icon_container.dart` | 图标容器 |
| `side_drawer.dart` | 侧抽屉 |
| `photo_area.dart` | 图片选择区 |
| `datetime_formitem.dart` | 日期时间表单项 |
| `rotable_forscan.dart` | 周转件扫码 |
| `material_item.dart` | 物料条目 |

### 3.11 `lib/zjc_common/` — 项目内「第三方组件库」

自研/引入的通用 UI 组件，统一 `Zjc` 前缀。非业务强绑定，可在其他项目复用。

| 子目录 | 关键文件 | 说明 |
|---|---|---|
| `utils/` | `zjc_screen_utils.dart`, `zjc_device_utils.dart`, `zjc_status_bar_utils.dart`, `zjc_permission_utils.dart`, `zjc_image_utils.dart`, `zjc_color_utils.dart`, `zjc_common_utils.dart` | 屏幕适配 / 设备信息 / 权限 / 图片选择 |
| `widgets/` | `zjc_cascade_tree_picker.dart`（部门/班组/人员级联选择）、`zjc_asset_picker.dart`（微信风格图片视频选择）、`zjc_bottom_sheet.dart`, `zjc_dialog.dart`, `zjc_empty_view.dart`, `zjc_badge.dart`, `zjc_progress_hud.dart`, `zjc_network_image.dart`, `zjc_top_tabbar.dart` | 通用交互组件 |
| `zjc_form/` | `zjc_form_input_cell.dart`, `zjc_form_select_cell.dart`, `zjc_searchbar.dart`, `zjc_login_text_field.dart`, `zjc_text_field.dart` | 表单专用组件 |
| 根 | `base_appbar.dart` | 基础 AppBar |

---

## 4. 关键类与函数说明

### 4.1 `Global` — 全局状态中心

文件：`lib/common/global.dart`

**职责**：集中存放登录后跨页面共享的状态、缓存、预加载 Future。是整个项目最核心的类。

**成员清单**：

| 类别 | 成员 | 类型 | 说明 |
|---|---|---|---|
| 基础 | `profile` | `Profile` | 当前登录用户 / 权限 / token |
| | `parentDeptName` | `String?` | 父部门名称 |
| | `phoneChildrenMetaTitles` | `Set<String>` | 后端 `/system/menu/getRouters` 返回的手机端权限 meta title 集合，首页 `_canShowByRouterTitle` 用它过滤功能图标 |
| 基础数据缓存 | `repairProcInfo` | `List<Map>` | 修程信息（C4/C5/临修等） |
| | `typeInfo` | `List<Map>` | 机型信息 |
| | `repairInfo` / `faultPartList` / `packageList` | `List<Map>` | 其他字典类 |
| 全部机车派工（预加载） | `cachedRepairMainNodeInfoC4/C5/LinXiu` | `List<Map>` | 按修程分桶缓存 |
| | `isRepairTrainDataLoaded` / `repairTrainDataLoadTime` | `bool` / `DateTime?` | 缓存有效性标记（**只要非空即有效，不做 5 分钟过期**） |
| | `_repairTrainLoadingFuture` | `Future<void>?` | 多次 `startRepairTrainPreload()` 复用；登录时启动 |
| 检修进度（预加载） | `cachedRepairProgressData` | `List<RepairGroup>` | 进度数据缓存 |
| | `isRepairProgressDataLoaded` / `repairProgressDataLoadTime` | | |
| | `_repairProgressLoadingFuture` | `Future<List<RepairGroup>>?` | 登录时 `startRepairProgressPreload()` 启动 |
| 用户个人机车作业 | `cachedUserRepairMainNodeInfoC4/C5/LinXiu` | | |
| | `isUserRepairTrainDataLoaded` / `userRepairTrainDataLoadTime` | | |
| | `_userRepairTrainLoadingFuture` | | |
| 故障处置单权限 | `hasFaultHandlePermission` | `bool` | 登录时预查结论 |
| | `faultHandlePermissionChecked` | `bool` | 预查是否完成 |
| | `_faultHandlePermissionFuture` | | |

**核心方法**：

| 方法 | 说明 |
|---|---|
| `init()` | 应用启动时调用：`SharedPreferences` + `PackageInfo` 并行获取 → `AppApi.init()` |
| `preloadRepairData()` | 登录后后台触发的总入口：确保修程加载 → Future.wait 并行启动全部机车派工 + 检修进度 + 用户个人机车 |
| `startRepairTrainPreload()` | 多次调用复用同一个 Future；whenComplete 后置空 → 下次调用会重新发起 |
| `awaitRepairTrainPreload()` | 页面进入时调用；返回 null 表示未在预加载，页面自己发请求 |
| `startRepairProgressPreload()` / `awaitRepairProgressPreload()` / `clearRepairProgressLoadingFuture()` | 检修进度同构 |
| `preloadFaultHandlePermission()` | 登录时并行调 `getpermissions()` + `getShuntingRoleList(shuntingType=25)`；比对 `user.roleIds` 是否命中允许角色列表 |
| `_matchesRepairProcName(name, target)` | 修程名兼容匹配：C4/C5 前缀匹配、临修 contains 匹配 |

### 4.2 `F` — Flavor 配置类

文件：`lib/flavors.dart`

| 成员 | 说明 |
|---|---|
| `appFlavor` | 当前 flavor 枚举（由 main_env_*.dart 静态赋值） |
| `title` | 应用显示名（机车检修(本地) / 机车检修 / 机车检修(测试)） |
| `baseURL` / `appBaseURL` | API base URL：dev/test 指向 `http://10.105.84.122:8080`，release 指向 `https://10.102.124.50` |
| `id` | ApplicationId（com.jcjx_phone_dev / _test / _release） |
| `initVersion()` / `version` / `buildNumber` | 从 PackageInfo 获取并缓存版本号 |

### 4.3 `AppApi` — 网络基座

文件：`lib/api/app_api.dart`

| 成员 | 说明 |
|---|---|
| `static Dio dio` / `static Dio dio2` | 两个 Dio 实例，都配置 `baseUrl = F.appBaseURL`；`dio2` 额外 `content-type: application/json`，部分写操作（如 `finishCertainPackage`）用 |
| `init()` | 设置 token header（`accessToken` + `token` 双字段）；release 环境加 `/jcjx-prod-api` 路径前缀拦截器 + REQ 日志拦截器；`disableCertificateVerification` |
| `disableCertificateVerification(Dio)` | 将 `IOHttpClientAdapter.onHttpClientCreate` 设为 `badCertificateCallback = true`；release 环境也不做证书校验 |

### 4.4 `ProductApi` — 生产业务 API

文件：`lib/api/production_api.dart`（约 1800 行，80+ 方法）

**通用辅助方法**：
- `_logLargeTagged(tag, value)` — BEGIN/END 包裹，700 字符分块，`debugPrintSynchronously`，用于生产日志
- `_handleException(e, stackTrace)` — DioException 细分提示（超时/401/403/500/证书等），`showToast` 给用户

**关键业务方法**（节选）：

| 方法 | HTTP | 接口路径 | 说明 |
|---|---|---|---|
| `getTrainEntryAndDynamics` | GET | `/dispatch/trainEntry/getTrainEntryAndDynamics` | 检修进度（登录预加载用） |
| `getRepairProc` | — | — | 修程信息 |
| `getRepairingAllTrainEntryByRepairProcCode` | — | — | 按修程 code 查全部机车派工（登录预加载用） |
| `getRepairingTrainEntryByUserIdAndRepairProcCode` | — | — | 按 userId+修程 code 查用户作业机车 |
| `getRepairProcessFaultShuntingSelectAll` | GET | `/dispatch/repairProcessFaultShunting/selectAll?code=xxx` | 故障处置单回查（三层嵌套 `data.data.rows`） |
| `publishRepairProcessFaultShunting` | POST | `/dispatch/repairProcessFaultShunting/manualPublish` | 故障处置单发布 / 填写后发送 |
| `updateRepairProcessFaultShunting` | POST | `/dispatch/repairProcessFaultShunting/update` | 故障处置单保存（仅更新，不发送） |
| `getShuntingRoleList` | GET | `/dispatch/shuntingRole/selectAll?shuntingType=25` | 故障处置单权限角色列表 |
| `getLatestOne` | — | `/fileserver/TApkVersion/getLatestOne` | APK 版本更新检查 |
| `getTrainShunting*` 系列 | — | — | 调车 CRUD + 发布 |
| `getShuntingNotice` / `getShuntingReceiveGroup` | — | — | 调令 & 签收组 |
| `upload*` 系列 | POST (Multipart) | `/fileserver/*/uploadFile` | 图片视频上传 |

### 4.5 `LoginApi`

文件：`lib/api/login_api.dart`

| 方法 | 接口 | 说明 |
|---|---|---|
| `getProfile` | `POST /auth/login` | 接收 SM2 加密密码，返回 `Profile` |
| `getpermissions` | `GET /system/user/getInfo` | 用户权限（角色列表），登录后调用 |
| `getRouters` | `GET /system/menu/getRouters` | 菜单树 → 解析 `Phone.children.meta.title` 写入 `Global.phoneChildrenMetaTitles` |
| `getMessageInfo` | `POST /jcjxsystem/message/getMessageInfo` | 消息中心 |

### 4.6 `NormalMainPage` — 首页

文件：`lib/routes/normal_mainpage.dart`

**关键设计**：`_FeatureEntry` 统一声明功能 → `_canShowByRouterTitle(permTitle)` 按 `Global.phoneChildrenMetaTitles` 过滤（支持 `（` 与 `(` 归一化、别名映射）→ 过滤后每 3 个一行布局，后面的自动前移补齐。

### 4.7 `MyApp` — 根 Widget

文件：`lib/myapp.dart`

```dart
MultiProvider(
  providers: [
    ChangeNotifierProvider(create: (_) => ThemeModel()),
    ChangeNotifierProvider(create: (_) => UserModel()),
  ],
  child: MaterialApp(
    builder: (_, child) => FlutterSmartDialog.init()(BotToastInit()(context, child)),
    navigatorObservers: [FlutterSmartDialog.observer, BotToastNavigatorObserver()],
    home: Global.profile.data == null ? LoginRoute() : MainPage(), // 首屏路由
    routes: {'main_page': ..., 'login': ..., 'offlineMode': ..., 'afterSaleTempRepairRegister': ...},
  )
)
```

### 4.8 `AfterSaleLocalService` — 离线售后

文件：`lib/services/after_sale_local_service.dart`

**单例**，使用 `SharedPreferences` + App 沙盒目录持久化。支持：
- 草稿（单条未提交表单）
- 待同步队列（`status = pending` / `synced` / `failed`）
- 图片写入沙盒（缩略图 < 原图 copy）
- `syncAllPending()` — 遍历队列调后端 `POST`，成功置 `synced`，失败保留
- 登录成功后自动后台同步

### 4.9 工具函数（`funs.dart`）

| 函数 | 说明 |
|---|---|
| `showToast(text)` | 统一 toast；底层是 `SmartDialog.showToast` |
| `showLoading(context, [text])` | 原生 dialog + `CircularProgressIndicator` |
| `formatEndsSuffix(ends)` | 把 "A端" / "A/B" 等端位值规范化（只保留 A/B/A/B） |
| `formatTrainNumWithEnds(trainNum, ends)` | 车号带端位拼接（如 `5068A`），全部页面统一使用 |
| `extractEnds(obj)` | 从嵌套 Map 中递归提取 ends 字段 |
| `gmAvatar(url)` | `CachedNetworkImage` 圆形头像 |

---

## 5. 核心机制详解

### 5.1 应用启动流程

```
┌─ main.dart:main() ─────────────────────────────────┐
│  1. TextInputBinding()  // 扫码枪 + WidgetsFlutterBinding 合并 binding
│  2. SystemChrome.setPreferredOrientations([portraitUp])  // 竖屏锁定
│  3. FlutterError.onError / PlatformDispatcher.onError  // 全局异常兜底（抑制 flutter_local_notifications 旧缓存异常）
│  4. Global.init()                                      // SharedPreferences + PackageInfo 并行 → AppApi.init()
│  5. runApp(const MyApp())
└─────────────────────────────────────────────────────┘
          ↓
┌─ MyApp.build() ─────────────────────────────────────┐
│  MultiProvider(ThemeModel, UserModel)
│  MaterialApp
│    home: Global.profile.data == null ? LoginRoute : MainPage
└─────────────────────────────────────────────────────┘
```

**appflavor 注入顺序**：`main_env_*.dart` 在调用 `main.dart` 的 `main()` **之前**执行 `F.appFlavor = Flavor.env_xxx`，这保证了 `Global.init()` → `AppApi.init()` 读取 `F.appBaseURL` 时 flavor 已正确设置。

### 5.2 全局状态与持久化

```
Global.profile (Profile 实例)
  ├── data (AccessToken)   // accessToken + token
  ├── permissions (Permissions)  // 用户权限 + 角色
  ├── theme (int)           // 主题色索引
  ├── cache (CacheConfig)    // 缓存策略

持久化：
  Global.saveProfile() → SharedPreferences.setString('profile', jsonEncode(profile.toJson()))
  
Provider 桥接：
  UserModel  extends ProfileChangeNotifier
  ThemeModel extends ProfileChangeNotifier
  notifyListeners() 内部自动调用 Global.saveProfile()
```

### 5.3 预加载机制（Future 去重模式）

三个主要预加载流采用相同范式：

```dart
// 1. 对外暴露启动函数（可重复调用，不重复请求）
static Future<void> startRepairTrainPreload() {
  _repairTrainLoadingFuture ??=            // 首次 / 上次已完成才为 null
      _preloadRepairTrainDataInternal()
          .whenComplete(() { _repairTrainLoadingFuture = null; }); // 完成后重置
  return _repairTrainLoadingFuture!;
}

// 2. 页面进入时调用 await（复用在途 Future）
static Future<void>? awaitRepairTrainPreload() => _repairTrainLoadingFuture;

// 3. 内部实现：C4/C5/临修 并行查询，分项记录成功
static Future<bool> _preloadRepairTrainDataInternal() async {
  // 匹配修程 code
  // Future.wait 三个修程接口
  // 全部成功才 isLoaded=true；部分失败保留旧缓存、loaded=false
}
```

**调用时机**：登录成功后并行启动三条预加载流（检修进度 / 全部机车派工 / 故障处置单权限），后台静默不阻塞 UI；用户点击进入对应页面时，页面内先 `awaitGlobal.awaitXXXPreload()` 复用结果，否则自己发起请求。

### 5.4 三级加载策略

核心数据列表页（`repair_train.dart` / `repair_train_manage.dart` / `repair_train_temp.dart` / `repair_train_progress.dart`）统一采用：

```
1. 预加载在途 → await 复用同一 Future
2. 有成功缓存 → 立即展示 + 后台静默刷新（forceRefresh=false 时）
3. 无缓存 → 主动加载
4. 失败但有旧缓存 → 展示缓存 + toast 提示
5. 彻底失败 → 错误页 + 重新加载按钮
```

下拉刷新使用 `forceRefresh=true` 参数，强制跳过缓存重新请求。

### 5.5 网络层

```
AppApi.dio (或 dio2)
  │
  ├── BaseOptions(baseUrl: F.appBaseURL)
  ├── 请求前拦截器 (release 环境)：自动加 /jcjx-prod-api 路径前缀
  ├── 请求前拦截器 (release 环境)：REQ 日志
  └── SSL：全部禁用（测试 / 生产环境）
  
token 传递：
  dio.options.headers[HttpHeaders.authorizationHeader] = accessToken
  dio.options.headers['token'] = Global.profile.accessToken
  → 两套命名兼容后端
  
响应解析：
  后端通常是三层嵌套 data.data.rows；
  API 方法内用兼容解析（rows 为 List 或 Map 的多种 fallback）
  
日志：
  _logLargeTagged 输出 BEGIN/END 包裹的完整 payload / response，
  分块 700 字符，debugPrintSynchronously 不异步
```

### 5.6 登录安全

- 密码使用 **SM2 非对称加密**（`dart_sm` 库），公钥硬编码在 `login.dart`
- 公钥来源：`049d14df9951e1d14dd0e411419f111cb6f42da259...`（65 字节未压缩点）
- 后端接口：`POST /auth/login` 返回 `Profile`

### 5.7 权限过滤首页图标

```dart
// 1. 登录成功后 / 首页 initState 调用
LoginApi().getRouters()
  → 解析 /system/menu/getRouters 返回的菜单树
  → 定位 name='Phone' 的节点
  → 收集其 children.meta.title
  → Global.phoneChildrenMetaTitles = { ... }

// 2. 首页构建功能图标时
allFeatures.where((f) => _canShowByRouterTitle(f.permTitle))
  → 支持全角括号归一化 (（ → ()、）→ ))
  → 支持别名映射（如 "报机统28（管理）" ↔ "机统28-提报(管理)"）
```

### 5.8 检修过程故障处置单（核心业务流）

**调令类型**：`shuntingType = 25`

**阶段流转**：`fillStatus` 决定当前谁填写
| 值 | 阶段 | 说明 |
|---|---|---|
| 0 | 待总成填写建议维修方案 | 发布后默认流转到此 |
| 1 | 待技术科填写维修方案 | 总成提交后流转 |
| 2 | 待安指填写完成节点与车间 | 技术科提交后流转 |
| 3 | 已下发 | 安指下发后终态 |

**关键 API**：
| 接口 | 方法 | 说明 |
|---|---|---|
| `getRepairProcessFaultShuntingSelectAll?code=xxx` | GET | 回查整张单（表头 + detailList + shuntingNoticeList） |
| `updateRepairProcessFaultShunting` | POST | 保存（仅更新 detailList，不发送签收；payload 含 `code` + `detailList` + `encode` + `trainEntryCode`） |
| `manualPublish`（在 ProductApi 中叫 `publishRepairProcessFaultShunting`） | POST | 发送（payload 含 `code` + `detailList` + `shuntingNoticeList` + `fillStatus: 1` + `encode` + `trainEntryCode`） |
| `getShuntingRoleList?shuntingType=25` | GET | 权限角色比对 |

**默认签收组**（`getShuntingReceiveGroup` 返回的列表按索引选中）：
| 场景 | 默认索引 |
|---|---|
| 从调令页发布（阶段 0） | 第 2 个（总成流转至技术科） |
| 填写阶段 0（待总成） | 第 2 个 |
| 填写阶段 1（待技术科） | 第 3 个 |
| 填写阶段 2（待安指） | 第 4 个（安指下发） |
| 发布模式（`noticeType=22`） | 第 2 个，`fillStatus` 固定 1 |

**提交前回查保护**：保存/发送前回查 `fillStatus`，若已被其他端处理则拦截并刷新页面。

### 5.9 离线优先售后登记

```
登录离线登记入口
     │
     ▼
AfterSaleLocalService
  ├─ copyAssetToSandbox(asset)   // 缩略图优先，原图兜底
  ├─ saveDraft(payload)          // 单条草稿
  ├─ enqueuePending(payload)     // 加入待同步队列
  └─ syncAllPending()            // 遍历队列 → POST 后端
                                   // 成功 status='synced'
                                   // 失败 status='failed'（保留重试）
     ▲
     │ 登录成功后自动后台触发
```

### 5.10 异常处理

| 场景 | 处理方式 |
|---|---|
| 网络异常 | `_handleException` 细分 + `showToast`；三级加载策略在页面层兜底展示缓存 |
| 后端返回空数组不再视为"没有数据" | `isXXXDataLoaded = false` 保留旧缓存，下次重试 |
| 通知插件旧缓存异常 | `FlutterError.onError` + `PlatformDispatcher.onError` 双重抑制（"Missing type parameter"） |
| API 响应多层嵌套 | 每个 API 方法内自定义兼容解析（`data.data.rows` / `data.rows` / `data.data.data.rows`） |
| 提交前数据被其他端篡改 | 故障处置单保存/发送前回查 fillStatus，变化则拦截并刷新 |

---

## 6. 依赖关系图

### 6.1 包级依赖

```
myapp.dart
  ├── lib/routes/index.dart
  │     └── lib/routes/*
  ├── lib/common/index.dart
  │     └── global.dart (最核心，依赖 api + models)
  ├── lib/api/index.dart
  │     └── app_api.dart (Dio 单例，Global.init 初始化)
  │           ├── login_api.dart
  │           ├── production_api.dart
  │           └── jt_api.dart
  ├── lib/models/index.dart
  ├── lib/states/index.dart (Provider)
  ├── lib/widgets/index.dart
  └── lib/zjc_common/*
```

### 6.2 `Global` 依赖拓扑（简化）

```
Global
  ├── api/app_api.dart (AppApi.dio)
  ├── api/production_api.dart (ProductApi 被 preload 调用)
  ├── api/login_api.dart (LoginApi 被权限预查调用)
  ├── models/profile.dart (Profile 类型)
  ├── models/permissions.dart (LoginApi.getpermissions 结果)
  ├── models/progress.dart (RepairGroup 类型)
  ├── common/funs.dart (showToast)
  └── utils/logger.dart (AppLogger)
```

### 6.3 `api/` 继承关系

```
AppApi (extends 无)
  ├── 静态 Dio dio / dio2
  ├── static Future<void> init()
  └── ProductApi extends AppApi
      ├── _logLargeTagged()
      ├── _handleException()
      └── 80+ Future<*> 业务方法
  └── LoginApi extends AppApi
      └── getProfile / getpermissions / getRouters / getMessageInfo
  └── JtApi extends AppApi
      └── uploadMixJt / uploadJt28 / dispatchJt28 / ...
```

---

## 7. 项目运行与构建

### 7.1 开发环境前置

- Flutter SDK >= 3.0.5 < 4.0.0
- Dart SDK（随 Flutter）
- Android SDK（minSdkVersion 见 android/build.gradle）
- Java JDK（Gradle 需要）

### 7.2 拉依赖 & 生成模型代码

```bash
flutter pub get
flutter pub run build_runner build --delete-conflicting-outputs
```

`build_runner` 生成所有 `*.g.dart`（`json_serializable`）。每次修改 model 后需重新执行。

### 7.3 Debug 运行

```bash
# 开发环境
flutter run --flavor env_dev -t lib/main_env_dev.dart

# 测试环境
flutter run --flavor env_test -t lib/main_env_test.dart

# 生产环境（本地）
flutter run --flavor env_release -t lib/main_env_release.dart
```

**flavor 必须与入口文件配套**，否则 `F.appFlavor` 未被设置、`F.baseURL` 会 fallback 到默认值。

### 7.4 Release 打包

```bash
# armeabi-v7a（手持机常用）
flutter build apk --target-platform android-arm --flavor env_release -t lib/main_env_release.dart --no-tree-shake-icons

# 全部架构
flutter build apk --flavor env_release -t lib/main_env_release.dart --no-tree-shake-icons
```

产物路径：
```
build/app/outputs/flutter-apk/app-env_release-release.apk
build/app/outputs/apk/env_release/release/app-release.apk
```

**APK 命名规则**（自定义脚本）：`jcjx-phone-<环境>-<构建类型>-v<版本号>.apk`，版本号取自 `pubspec.yaml`。

### 7.5 多 flavor 配置原理

```
pubspec.yaml flavorizr 配置：
flavorizr:
  app:
    android:
      flavorDimensions: "flavor-type"
  flavors:
    env_dev:
      app: { name: "机车检修(本地)" }
      android: { applicationId: "com.jcjx_phone_dev" }
    env_test:
    env_release:

运行 flutter_flavorizr CLI（首次）：
dart run flutter_flavorizr:generate
  → 自动生成 android/app/build.gradle 的 flavor 块
  → 自动生成 src/env_*/ 资源目录（ic_launcher.png）
  → 自动创建 main_env_*.dart 入口（已手写，可覆盖）
```

### 7.6 签名

release 构建需要签名 keystore，配置在 `android/app/build.gradle`。开发阶段可用 debug keystore。

### 7.7 CI/CD

- GitHub Actions：`.github/workflows/build-and-release.yml`
- GitLab CI：`.gitlab-ci.yml`
- 版本号脚本：`scripts/bump_version.dart`（patch / minor / major / build 模式）

### 7.8 后端接口地址

| Flavor | baseURL | 备注 |
|---|---|---|
| env_dev | `http://10.105.84.122:8080` | 开发服务器 |
| env_test | `http://10.105.84.122:8080` | 测试服务器 |
| env_release | `https://10.102.124.50` | 生产 HTTPS，但客户端**禁用**证书校验 |

release 环境额外自动为所有请求路径加 `/jcjx-prod-api` 前缀（Dio 拦截器）。

---

## 8. 关键外部依赖

| 包 | 版本 | 用途 |
|---|---|---|
| `dio` | ^5.2.0 | HTTP 客户端（主网络层） |
| `provider` | ^6.0.0 | 状态管理（ThemeModel / UserModel） |
| `shared_preferences` | ^2.0.9 | 本地持久化（profile / 历史账号 / 离线队列） |
| `flutter_smart_dialog` | ^4.9.4 | toast / loading / dialog 统一入口 |
| `bot_toast` | ^4.0.4 | 额外 loading / toast |
| `logger` | ^1.4.0 | Logger 封装（`AppLogger`） |
| `json_annotation` / `json_serializable` | ^4.8.0 / ^6.7.1 | 数据模型序列化（`.g.dart`） |
| `build_runner` | ^2.4.0 | 代码生成 |
| `flutter_flavorizr` | ^2.2.0 | 多 flavor 自动化 |
| `scan_gun` | ^2.0.2 | 手持机扫码枪（键盘模拟） |
| `qr_code_scanner` | ^1.0.1 | 摄像头扫码 |
| `camera` | ^0.10.5+9 | 拍照录像 |
| `image_picker` | ^1.0.5 | 系统图片选择 |
| `wechat_assets_picker` | ^8.5.0 | 微信风格图片/视频选择 |
| `wechat_camera_picker` | ^3.8.0 | 微信风格拍照录像 |
| `flutter_xupdate` | ^3.0.0 | 应用内 APK 更新 |
| `dart_sm` | ^0.1.4 | SM2 非对称加密（登录密码） |
| `device_info_plus` | ^9.0.2 | 设备信息 |
| `permission_handler` | ^10.3.0 | Android 权限管理 |
| `flutter_screenutil` | ^5.8.4 | 屏幕适配 |
| `cached_network_image` | ^3.2.0 | 图片缓存 |
| `url_launcher` | ^6.1.14 | 打开外链（更新下载） |
| `path_provider` | ^2.1.2 | App 沙盒路径 |
| `package_info_plus` | any | 版本号获取 |
| `flutter_local_notifications` | ^17.2.4 | 本地通知（消息推送） |
| `flutter_app_badger` | ^1.5.0 | 桌面角标 |
| `date_format` | ^2.0.7 | 日期格式化 |
| `intl` | ^0.19.0 | 国际化 |
| `rotated_corner_decoration` | ^2.1.0 | 角标 UI |
| `badges` | ^3.1.1 | 小红点 |
| `multi_select_flutter` | ^4.1.3 | 多选弹窗 |
| `graphview` | ^1.1.6 | 图形可视化 |
| `video_player` | any | 视频播放 |
| `board_datetime_picker` | ^1.4.0 | 日期时间选择器 |
| `flutter_custom_dropdown` | ^0.0.3 | 下拉筛选 |
| `path` | any | 路径拼接 |
| `flutter_svg` | ^2.0.7 | SVG 渲染 |

---

## 9. 工程约定与踩坑记录

### 9.1 Flutter/Dart

- **屏幕方向**：`SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp])` + `AndroidManifest.xml` `android:screenOrientation="portrait"` 双重锁定
- **扫码枪 binding 初始化顺序**：`TextInputBinding`（继承自 `WidgetsFlutterBinding`）必须在任何其他 binding 初始化之前执行，否则会 `_AssertionError`
- **index.dart barrel 导出顺序**：顶部先 `export 'routes/index.dart'` 还是先 `export 'common/index.dart'` 影响编译警告；当前顺序为 routes → models → common → states → widgets → utils → api
- **全局静态字段不可变性假设**：`Global.repairProcInfo` 是 List，多线程访问未加锁；目前所有写操作都在 UI / 预加载单次路径下串行，无并发问题

### 9.2 网络

- **token 双字段兼容**：后端同时读 `Authorization: Bearer` 和 `token` header，所以 `AppApi.init()` 中两个都设置
- **SSL 全部禁用**：测试/生产环境都走 `disableCertificateVerification`；如后续要启用证书校验，需先在生产设备上导入 `assets/chuke-ca.crt` 并改回注释中的 `HttpClient(context: ...)` 逻辑
- **响应三层嵌套解析**：`data.data.rows` 结构在后端几乎是默认格式；每个 API 方法内都有 fallback 链 `rows → rows→data → 内层data` 等

### 9.3 预加载

- **页面进入前必须 `ensureXXXPreload()` 或 await**：否则可能遇到预加载尚未写入缓存时读到空数组
- **forceRefresh 的语义**：跳过 Future 复用，直接置 `_repairProgressLoadingFuture = null` 触发新请求
- **"部分失败保留旧缓存"原则**：不因为一次网络抖动就把缓存标记为"没数据"；`isXXXDataLoaded` 只有全部成功才置 true

### 9.4 业务

- **故障处置单发布权限**：登录时并发查询 `getpermissions()` + `getShuntingRoleList(shuntingType=25)` 比对角色 ID；首页进入发布页时若 `hasFaultHandlePermission=false` 则拦截
- **车号显示统一走 `formatTrainNumWithEnds`**：避免页面间车号显示不一致（有的不带端位、有的带 A/B）
- **机统28 派工方式（作业版 vs 管理版）**：作业版多 `deptId/deptName`（自检自修）；管理版多 `repairScheme/faultAssumption`；二者都走 `POST /tasks/locomotiveMaintenanceLogDO/saveOrUpdate`

### 9.5 本地调试

```powershell
# 常用 adb 日志过滤
adb logcat -s flutter | Select-String "故障处置单"

# APK 安装
adb install -r build/app/outputs/flutter-apk/app-env_dev-release.apk

# 连接手持机
adb devices
```

---

## 10. 文件索引（按职责分组）

### 10.1 新增业务页面的位置指南

| 要做什么 | 去哪里加 |
|---|---|
| 新增一个 tab / 主容器页面 | `lib/routes/main_page.dart` 的 Tab 列表 |
| 新增一个功能入口（首页） | `lib/routes/normal_mainpage.dart` 的 `allFeatures` 列表（`_FeatureEntry`） |
| 新增一个全新业务域 | 在 `lib/routes/` 下建子目录，如 `lib/routes/新业务/` |
| 新增一个后端 API | `lib/api/production_api.dart`（业务类）或继承 `AppApi` 新建文件 |
| 新增一个数据模型 | 在 `lib/models/` 下建 `.dart`，加 `@JsonSerializable()`，然后 `flutter pub run build_runner build` |
| 新增一个全局缓存 / 预加载 | 在 `lib/common/global.dart` 加字段 + 按 `startXXXPreload` 范式实现 |
| 新增一个 flutter_flavorizr 配置 | 改 `pubspec.yaml` 的 `flavorizr` 块，然后 `dart run flutter_flavorizr:generate` |

### 10.2 关键文件速查表

| 文件 | 行数 | 职责 |
|---|---|---|
| `lib/common/global.dart` | ~510 | **全局状态 + 预加载** |
| `lib/api/production_api.dart` | ~1820 | **生产业务 API** |
| `lib/routes/normal_mainpage.dart` | ~370 | **首页** |
| `lib/routes/login.dart` | ~727 | **登录** |
| `lib/myapp.dart` | ~108 | **根 Widget** |
| `lib/flavors.dart` | ~120 | Flavor 配置 |
| `lib/app_api.dart` | ~156 | 网络基座 |
| `lib/services/after_sale_local_service.dart` | ~200+ | 离线售后 |
| `lib/routes/production/repair_train_progress.dart` | 千行级 | 检修调令（故障处置单核心页） |
| `lib/routes/vehicle28/submit_28.dart` | 千行级 | 机统28 作业版提报 |
| `lib/routes/vehicle28/submit28_manage.dart` | 千行级 | 机统28 管理版提报 |

---

> **维护说明**：本文档是基于仓库当前代码快照 + 项目记忆整理的"实时 Wiki"。若后续新增/重构重要模块，请同步更新对应章节。建议更新入口在 `CODE_WIKI.md` 顶部增加 change log。
