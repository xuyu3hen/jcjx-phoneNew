# 业务硬约束

改动相关模块前先读本节；这里的字段和流转是后端确认过的，不要按直觉改。

## 机统28

### 查询

`POST /tasks/vJtWebSearch/selectAllByConfigCodeList`

- Query String 只放 `pageNum`、`pageSize`。
- Body：`code`、`trainType`（机型名称）、`machineModel`（机型 code）、`faultyComponent`、`queryConfigCodeList`、`queryRoleId`、`queryStartTime`、`queryEndTime`、`repairPerson`、`trainEntryCode`、`deptId`（当前用户所属车间 `parentId`）、`deptName`（车间 `parentName`）。
- 日志前缀 `[机统28查询]`。

### 班组派工

`POST /tasks/locomotiveMaintenanceLogDO/update`

- 参数只允许每行机统28 的 `code` 与 `team`（班组 deptId，**Long 数字**，禁止传对象）。
- 禁止附带 `completeStatus`、`status`、`deptName`、`repairPersonnel` 等多余字段。
- 日志前缀 `[JT28派工]`。
- 派工弹窗：车间 → 班组 → 施修人 三级懒加载，每行明细独立选择，不自动回填签收人。

### 提报

- `submit_28.dart`（作业）：派工方式为「自检自修 / 车间派工」，默认车间派工，对应 `completeStatus=1`。
- `submit28_manage.dart`（管理）：派工方式为「车间自修 / 安指派工」，默认车间自修；选车间自修时 `completeStatus=1` 且必须带 `deptId = 当前用户 parentId`。
- 提报前逐项校验：机型、车号、故障现象、建议施修方案、故障图片/视频；无图提示「请上传故障图片或视频」，文件失效提示「故障图片已失效，请重新选择」。
- 字段映射：建议施修方案 = `repairScheme`，施修方案 = `maintenanceNotice`，空值留白。

### 修程编码

`repairProcCode` / `procCode` 必须取自机车数据 `locoInfo`，优先级：`locoInfo['repairProcCode']` > `locoInfo['repair_procode']` > `locoInfo['procCode']`。**禁止**使用 `/subparts/repairProc/selectAll` 返回的 UUID code（后端不认）。

## 故障处置单

- 技术科填写阶段（`fillStatus=1`）不展示风险等级，UI / 校验 / payload 全部不涉及。
- `fillStatus=3`（已下发）时消息中心点「查看」进只读详情页，用户手动点绿色「派工」按钮才进 `PreparationDetailPage`。
- 只有故障处置单、修程通知单有「保存 + 发送」双按钮：保存允许部分填写（弹窗列出未填项，确认后保存已填部分），发送要求完整必填校验。其他表单只保留「提交」。
- Debug 模式下连续点 AppBar 标题 5 次打开调试面板（Mock 数据、阶段切换、角色视角、一键走流程），Release 必须完全隐藏。

## 消息中心与已读

- 调令通知：点「查看」无论是否有对应业务页，一律标记已读。
- 故障处置单、修程通知单：点「查看」**不**标已读，必须在填写/派工提交成功后调已读接口。
- 其他无需填写的消息类型保持「点查看即已读」。
- 从业务页返回消息详情页时，无条件刷新列表与未读/已读计数。

## 调查清单（shuntingType=4）

- 详情接口：`GET /dispatch/masSaleInformation/selectAll`，入参 `code = 列表项 masInformationCode`。
- 前次修程 = `repairTimes`，走行公里 = `kilometersTravelled`，原样展示，不合并、不兜底。
- 修程公里数只读，隐藏加号编辑、日期选择、增删行。
- 返回为三层嵌套，按 `repairTimes` + `kilometersTravelled` → `rows[0]` → 内层 `data` 顺序递归剥壳（最多 5 层）。
- 日志前缀 `[调查清单]`、`[销售信息]`。

## 用户与部门

`Profile.dept` 结构：

- `dept.deptId` / `dept.deptName` = 班组
- `dept.parentId` / `dept.parentName` = 部门/车间

展示格式统一「XX车间 - XX班组」，车间优先取 `Global.parentDeptName` 兜底 `dept.parentName`。

## 预加载

检修作业进度与机车数据在登录时预加载（`startRepairProgressPreload()` / `startRepairTrainPreload()`），页面进入时复用同一 Future，避免重复请求；下拉刷新 `forceRefresh=true` 强制拉新。缓存只要非空即有效，不设有效期。
