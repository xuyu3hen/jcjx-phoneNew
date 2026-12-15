# 接口封装规范

## 目录与类

- 接口按业务域放 `lib/api/<domain>_api.dart`：`app_api.dart`（基类与 Dio）、`jt_api.dart`（机统28）、`production_api.dart`（生产/检修作业）、`duigui_api.dart`（对规）、`login_api.dart`、`update.dart`。
- 业务 API 类继承 `AppApi`，例如 `class JtApi extends AppApi`。
- 页面里不要在 `build` 或按钮回调里直接拼 URL 调 `dio`，统一走 API 类方法。

## Dio 实例

[app_api.dart](../../../../lib/api/app_api.dart) 里有两个静态实例：

- `AppApi.dio`：主实例
- `AppApi.dio2`：次要实例（不同证书/场景）

配置：`baseUrl = F.appBaseURL`，connect/send 15s，receive 30s。release 环境所有接口由 `F.apiPrefix` 追加 `/jcjx-prod-api` 前缀，不要手写。

## 响应结构

后端统一被 ResponseAdvice 包两层：

```json
{ "code": 200, "message": "操作成功", "data": { "code": "S_/E_", "message": "", "data": {} } }
```

- 需要判成败时用 `BizResult.fromResponse(r.data, statusCode: r.statusCode)`：`ok` 判业务成功，`toastText` 可直接给现场人员看。
- 只要业务数据时按现有写法取 `r.data['data']['data']`，列表类优先复用 `_extractListPayload`（兼容 `data/records/list/rows` 多层结构）。
- 需要剥壳时参考 `duigui_api.dart` 的 `_deepData`（最多 3 层）。
- 禁止自己拍脑袋写「万能剥壳」；先看同一模块已有的解析函数。

## 日志

接口方法内用 `_logLargeTagged`（内部即 `AppLogSink.logTagged`）记录请求参数与原始响应，格式见 `logging-debug.md`。标签用业务前缀，例如：

```dart
Future<dynamic> selectJt28List(Map<String, dynamic> body) async {
  _logLargeTagged('[机统28查询][REQUEST]', {
    'url': '/tasks/vJtWebSearch/selectAllByConfigCodeList',
    ...body,
  });
  final r = await AppApi.dio.post(
    '/tasks/vJtWebSearch/selectAllByConfigCodeList',
    queryParameters: {'pageNum': 1, 'pageSize': 20},
    data: body,
  );
  _logLargeTagged('[机统28查询][RAW_RESPONSE]', r.data);
  return r.data;
}
```

## 异常

- 复用 `production_api.dart` 的 `_handleException(e, stackTrace: st, silent: true)`：后台预加载、轮询等非用户交互路径必须 `silent: true`，只记日志不弹 toast。
- `DioException` 已从 `app_api.dart` 导出，页面侧可直接 catch。
- 提交类接口失败要提示用户并保留现场日志，不要吞异常。

## 上传

图片/视频统一 `FormData` + `MultipartFile`，字段名 `uploadFileList`（见 `uploadJt` / `uploadMixJt`）。多文件时 `List<MultipartFile>`，不要循环单传。
