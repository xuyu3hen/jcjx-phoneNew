import 'dart:developer';
import 'dart:isolate';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:jcjx_phone/models/prework/repair_sys.dart';
import 'package:jcjx_phone/models/prework/repair_main_node.dart';
import 'package:jcjx_phone/models/searchWorkPackage/main_node.dart';
import '../index.dart';
import '../models/prework/package_user.dart';
import '../models/progress.dart';

/// 安全序列化响应用于日志输出，避免不可序列化对象导致日志打印异常
String _jsonText(dynamic value) {
  try {
    return jsonEncode(value);
  } catch (_) {
    return '$value';
  }
}

/// 兼容不同环境的响应结构，提取列表数据。
/// 支持：直接返回 List、{data: List}、{data: {data|records|list|rows: List}}、
/// {records|list|rows: List}。线上网关与线下后端结构不一致时避免解析成 null。
dynamic _extractListPayload(dynamic payload) {
  if (payload is List) return payload;
  if (payload is! Map) return null;
  for (final key in const ['data', 'records', 'list', 'rows']) {
    final value = payload[key];
    if (value is List) return value;
    if (value is Map) {
      for (final innerKey in const ['data', 'records', 'list', 'rows']) {
        final inner = value[innerKey];
        if (inner is List) return inner;
      }
    }
  }
  return null;
}

class ProductApi extends AppApi {
  // 创建 Logger 实例
  var logger = Logger(
    // release 构建同样输出日志，否则线上问题无任何日志可查
    filter: ProductionFilter(),
    printer: PrettyPrinter(), // 漂亮的日志格式化
  );

  // 控制台分块打印 + 设备文件落盘，排查时无需再从调试控制台复制内容
  void _logLargeTagged(String tag, dynamic value) {
    AppLogSink.logTagged(tag, value);
  }

  // 统一异常处理方法
  // [silent=true] 时只打 log 不弹 toast，用于后台预加载等非用户交互路径
  void _handleException(dynamic e,
      {StackTrace? stackTrace, bool silent = false}) {
    String errorMessage = '';
    if (e is DioException) {
      // 根据DioException的不同类型进行更细致的处理，比如网络连接错误、超时等
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
          errorMessage = '网络连接超时，请检查网络设置';
          break;
        case DioExceptionType.sendTimeout:
          errorMessage = '发送请求超时，请稍后重试';
          break;
        case DioExceptionType.receiveTimeout:
          errorMessage = '接收响应超时，请稍后重试';
          break;
        case DioExceptionType.badResponse:
          // 服务器返回了错误状态码，可以根据具体的状态码进行不同提示等
          if (e.response?.statusCode == 401) {
            errorMessage = '未授权，请重新登录';
          } else if (e.response?.statusCode == 403) {
            errorMessage = '权限不足，无法访问该资源';
          } else if (e.response?.statusCode == 404) {
            errorMessage = '请求的资源不存在，请检查请求地址';
          } else if ((e.response?.statusCode ?? 0) >= 500) {
            errorMessage = '服务器内部错误，请稍后重试';
          } else {
            errorMessage = '服务器返回错误，状态码: ${e.response?.statusCode}';
          }
          break;
        case DioExceptionType.cancel:
          errorMessage = '请求已被取消';
          break;
        case DioExceptionType.badCertificate:
          errorMessage = '证书验证出现问题，请检查服务器证书配置';
          break;
        case DioExceptionType.unknown:
          errorMessage = '网络出现未知错误，请稍后重试';
          break;
        default:
          errorMessage = '出现未知网络异常，请稍后重试';
      }
    } else {
      // 其他非DioException类型的异常处理，比如文件读取错误等（如果相关方法涉及文件操作等）
      errorMessage = '出现未知错误，请稍后重试';
    }

    // 在开发环境下，打印更详细的错误信息，方便排查问题
    if (kDebugMode) {
      debugPrintSynchronously('===== [ERROR] [API] =====');
      if (e is DioException) {
        debugPrintSynchronously('[ERROR] 接口路径: ${e.requestOptions.path}');
        debugPrintSynchronously('[ERROR] 请求方法: ${e.requestOptions.method}');
        debugPrintSynchronously('[ERROR] 请求头: ${e.requestOptions.headers}');
        debugPrintSynchronously('[ERROR] 请求body: ${e.requestOptions.data}');
        debugPrintSynchronously(
            '[ERROR] 请求query: ${e.requestOptions.queryParameters}');
        if (e.response != null) {
          debugPrintSynchronously('[ERROR] 响应状态码: ${e.response?.statusCode}');
          _logLargeTagged('[ERROR] 响应Data', e.response?.data);
        }
        debugPrintSynchronously('[ERROR] 错误类型: ${e.type}');
        debugPrintSynchronously('[ERROR] 错误信息: ${e.message}');
      }
      debugPrintSynchronously('[ERROR] 异常对象: $e');
      if (stackTrace != null) {
        debugPrintSynchronously('[ERROR] 堆栈信息:\n$stackTrace');
      }
      debugPrintSynchronously('===== [ERROR] END =====');
    }

    // 异常自动上报：多台手机、事后都能查，避免不可复现的问题丢失现场
    AppLogReporter.reportError(
      tag: '接口异常',
      error: e,
      stack: stackTrace,
      extra: e is DioException
          ? 'method=${e.requestOptions.method} path=${e.requestOptions.path} '
              'query=${_jsonText(e.requestOptions.queryParameters)} '
              'status=${e.response?.statusCode}'
          : null,
    );

    // 显示错误提示给用户（silent 模式跳过，由调用方决定是否 toast）
    if (!silent) {
      showToast(errorMessage);
    } else {
      logger.w('[silent] API 异常已静默: $errorMessage');
    }
  }

  // 统一动作接口请求：解析两层包装，返回 BizResult；接口层不弹 toast，
  // 由页面统一按 result.toastText 提示，避免重复弹窗。
  Future<BizResult> _postBizAction(
    String path,
    dynamic body, {
    required String tag,
    Dio? client,
  }) async {
    final dio = client ?? AppApi.dio;
    final sw = Stopwatch()..start();
    try {
      logger.i('[$tag][REQ] baseUrl=${dio.options.baseUrl} path=$path '
          'body=${_jsonText(body)}');
      // 显式指定 JSON content-type：List<String> 无法被 Dio 推断出默认类型，
      // 否则会抛 "List<String> cannot be used to imply a default content-type"
      final r = await dio.post(
        path,
        data: body,
        options: Options(contentType: Headers.jsonContentType),
      );
      sw.stop();
      logger.i(
          '[$tag][RESP] ${sw.elapsedMilliseconds}ms status=${r.statusCode}');
      _logLargeTagged('[$tag][RAW]', r.data);
      final result = BizResult.fromResponse(r.data, statusCode: r.statusCode);
      logger.i('[$tag][PARSED] ok=${result.ok} code=${result.code} '
          'message=${result.message} data=${_jsonText(result.data)}');
      // 动作类接口业务失败（提交失败/被他人处理等）自动上报现场，事后可查
      if (!result.ok) {
        AppLogReporter.reportError(
          tag: '提交失败[$tag]',
          error: '${result.code} ${result.message}',
          extra: 'path=$path body=${_jsonText(body)}',
        );
      }
      return result;
    } on DioException catch (e) {
      sw.stop();
      final statusCode = e.response?.statusCode;
      final responseBody = e.response?.data;
      logger.e('[$tag][ERROR] type=${e.type} status=$statusCode '
          'method=${e.requestOptions.method} uri=${e.requestOptions.uri} '
          'requestBody=${_jsonText(e.requestOptions.data)} '
          'error=${e.message}');
      _logLargeTagged('[$tag][ERROR_RAW]', responseBody);
      _handleException(e, silent: true);

      // 优先透出后端响应里的真实原因（兼容 Map 与 JSON 字符串）
      final parsed = _tryParseBizBody(responseBody, statusCode);
      if (parsed != null) {
        // 失败原因优先取 data.data（后端 StateResult 把具体原因放在这里）
        final dataText =
            parsed.data is String ? parsed.data.trim() : '';
        final reason = (dataText.isNotEmpty && dataText != 'null')
            ? dataText
            : (parsed.message.isNotEmpty ? parsed.message : parsed.code);
        if (reason.isNotEmpty && reason != 'null') {
          return BizResult(
            ok: false,
            code: parsed.code,
            message: statusCode != null && statusCode >= 400
                ? '请求失败（HTTP $statusCode）：$reason'
                : reason,
            data: parsed.data,
            statusCode: statusCode,
            raw: responseBody,
          );
        }
      }

      // 非 JSON 文本也原样带出，避免只剩“网络异常”
      if (responseBody is String && responseBody.trim().isNotEmpty) {
        final text = responseBody.trim();
        final brief =
            text.length > 200 ? '${text.substring(0, 200)}...' : text;
        return BizResult.failure(
          statusCode != null ? '请求失败（HTTP $statusCode）：$brief' : brief,
          statusCode: statusCode,
          raw: responseBody,
        );
      }

      // 无响应体时按 Dio 异常类型给出可执行提示
      String message;
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          message = '请求超时，请检查网络后重试';
          break;
        case DioExceptionType.connectionError:
          message = '连接服务器失败，请检查网络或服务器地址';
          break;
        case DioExceptionType.badCertificate:
          message = '服务器证书校验失败，请联系管理员';
          break;
        case DioExceptionType.badResponse:
          message = statusCode != null
              ? '服务器返回异常（HTTP $statusCode）'
              : '服务器返回异常，请稍后重试';
          break;
        case DioExceptionType.cancel:
          message = '请求已取消';
          break;
        case DioExceptionType.unknown:
        default:
          final detail = (e.message ?? '').trim();
          message = detail.isNotEmpty
              ? '请求失败：$detail'
              : '网络请求失败，请检查网络后重试';
      }
      return BizResult.failure(message,
          statusCode: statusCode, raw: responseBody);
    } catch (e, stackTrace) {
      sw.stop();
      _handleException(e, stackTrace: stackTrace, silent: true);
      return BizResult.failure('操作失败：$e');
    }
  }

  /// 兼容 Map / JSON 字符串的响应体解析
  BizResult? _tryParseBizBody(dynamic body, int? statusCode) {
    dynamic decoded = body;
    if (body is String) {
      final text = body.trim();
      if (text.isEmpty) return null;
      try {
        decoded = jsonDecode(text);
      } catch (_) {
        return null;
      }
    }
    if (decoded is Map) {
      return BizResult.fromResponse(decoded, statusCode: statusCode);
    }
    return null;
  }

  // 入段列车查询
  Future<TrainEntryList> getTrainEntry({
    Map<String, dynamic>? queryParametrs, // 分页参数
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainEntry/selectAll',
        queryParameters: queryParametrs,
      );
      return TrainEntryList.fromJson((r.data['data'])['data']);
    } catch (e) {
      _handleException(e);
      // 根据具体情况可以选择重新抛出异常，让调用者进一步处理，这里简单返回一个默认值或null（需要根据实际业务调整）
      return TrainEntryList();
    }
  }

  //  /task/taskCertainPackage/getNeedToMutualInspectionCertainPackageList
  Future<dynamic> getNeedToMutualInspectionCertainPackageList(
    Map<String, dynamic>? queryParametrs,
  ) async {
    const path =
        '/tasks/taskCertainPackage/getNeedToMutualInspectionCertainPackageList';
    final sw = Stopwatch()..start();
    try {
      logger.i('[待互检列表][REQ] baseUrl=${AppApi.dio.options.baseUrl} '
          'path=$path params=${_jsonText(queryParametrs)}');
      var r = await AppApi.dio.get(path, queryParameters: queryParametrs);
      sw.stop();
      logger.i('[待互检列表][RESP] ${sw.elapsedMilliseconds}ms '
          'status=${r.statusCode}');
      _logLargeTagged('[待互检列表][RAW]', r.data);
      final list = _extractListPayload(r.data);
      final result = list is List ? list : const [];
      logger.i('[待互检列表][PARSED] count=${result.length}');
      return result;
    } catch (e, stackTrace) {
      sw.stop();
      _handleException(e, stackTrace: stackTrace);
      return [];
    }
  }

  // /dispatch/trainShunting/selectAll
  Future<dynamic> getTrainShunting({
    Map<String, dynamic>? queryParametrs, // 分页参数
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainShunting/selectAll',
        queryParameters: queryParametrs,
      );
      logger.i(((r.data['data'])['data'])['rows']);
      return ((r.data['data'])['data'])['rows'];
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  // /dispatch/trainShuntingPackage/selectAll
  Future<dynamic> getTrainShuntingPackage({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainShuntingPackage/selectAllByDeptId',
        queryParameters: queryParametrs,
      );
      final body = r.data;
      dynamic rows;
      if (body is Map) {
        final data = body['data'];
        final inner = data is Map ? data['data'] : null;
        if (inner is Map && inner['rows'] is List) {
          rows = inner['rows'];
        } else if (inner is List) {
          rows = inner;
        } else if (data is Map && data['rows'] is List) {
          rows = data['rows'];
        }
      }
      final list = rows is List ? rows : const <dynamic>[];
      logger.i(list);
      return list;
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  Future<dynamic> getTrainShuntingPackageAll({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainShuntingPackage/selectAll',
        queryParameters: queryParametrs,
      );
      logger.i(((r.data['data'])['data'])['rows']);
      return ((r.data['data'])['data'])['rows'];
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  // /dispatch/trainShuntingPackage/receiveShuntingPackage 领取作业包
  Future<dynamic> receiveTrainShuntingPackage({
    required String code,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainShuntingPackage/receiveShuntingPackage',
        queryParameters: {'code': code},
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // /dispatch/trainShuntingPackage/startWork
  Future<dynamic> startTrainShuntingPackage({
    required List<String> shuntingPlanCodeList,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainShuntingPlan/startWork',
        queryParameters: {
          'shuntingPlanCodeList': shuntingPlanCodeList.join(',')
        },
      );
      logger.i((r.data['data']));
      return (r.data['data']);
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // /dispatch/trainShuntingPackage/invalidPlan
  Future<dynamic> invalidTrainShuntingPackage({
    required List<String> shuntingPlanCodeList,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainShuntingPlan/invalidPlan',
        queryParameters: {
          'shuntingPlanCodeList': shuntingPlanCodeList.join(',')
        },
      );
      logger.i((r.data['data']));
      return (r.data['data']);
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // /dispatch/trainShuntingPackage/completeShuntingPlan
  Future<dynamic> completeTrainShuntingPackage({
    required List<String> shuntingPlanCodeList,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainShuntingPlan/completeShuntingPlan',
        queryParameters: {
          'shuntingPlanCodeList': shuntingPlanCodeList.join(',')
        },
      );
      logger.i((r.data['data']));
      return (r.data['data']);
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  Future<dynamic> uploadTrainShuntingPlanFile({
    required String code,
    required XFile file,
  }) async {
    try {
      final fileName = file.name.isNotEmpty
          ? file.name
          : file.path.split(RegExp(r'[\\/]+')).last;
      final bytes = await file.readAsBytes();
      FormData formData = FormData.fromMap({
        'file': MultipartFile.fromBytes(bytes, filename: fileName),
        'shuntingPlanCode': code,
      });

      var r = await AppApi.dio.post(
        '/fileserver/trainShuntingPlanFile/uploadFile',
        data: formData,
      );
      logger.i(r.data);
      return r.data;
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // /dispatch/trainShunting/selectAll
  Future<dynamic> saveTrainShunting({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.post(
        '/dispatch/trainShunting/save',
        data: queryParametrs,
      );
      logger.i((r.data['data']));
      return ((r.data['data']));
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  // /dispatch/trainShuntingPlan/directPublishShuntingPlan
  Future<dynamic> directPublishShuntingPlan({
    List<Map<String, dynamic>>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.post(
        '/dispatch/trainShuntingPlan/directPublishShuntingPlan',
        data: queryParametrs,
      );
      logger.i((r.data['data']));
      return ((r.data['data']));
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  //  /dispatch/masInestigate/selectAll
  Future<dynamic> getMasInestigate({
    Map<String, dynamic>? queryParametrs, // 分页参数
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/masInvestigate/selectAll',
        queryParameters: queryParametrs,
      );
      // logger.i(r.data["data"]['data']['rows']);
      return r.data['data']['data']['rows'];
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  // 调查清单详情（点击查看时按 masInformationCode 查询）
  // /dispatch/masSaleInformation/selectAll
  Future<dynamic> getMasInformationList({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/masSaleInformation/selectAll',
        queryParameters: queryParametrs,
      );
      return r.data;
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // 更新调查内容。
  // /dispatch/masInvestigateList/update
  Future<dynamic> updateMasInvestigateList(
    Map<String, dynamic> queryParametrs,
  ) async {
    try {
      var r = await AppApi.dio.post(
        '/dispatch/masInvestigateList/update',
        data: queryParametrs,
      );
      logger.i('updateMasInvestigateList: ${(r.data)['data']}');
      return (r.data)['data'];
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  // /dispatch/masAfterSaleShunting/selectAll
  Future<dynamic> getMasAfterSaleShunting({
    Map<String, dynamic>? queryParametrs, // 分页参数
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/masAfterSaleShunting/selectAll',
        queryParameters: queryParametrs,
      );
      // logger.i(r.data["data"]['data']['rows']);
      return r.data['data']['data']['rows'];
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  // /dispatch/changeMainNodeShunting/selectAll
  Future<List<Map<String, dynamic>>> getChangeMainNodeShunting({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      final r = await AppApi.dio.get(
        '/dispatch/changeMainNodeShunting/selectAll',
        queryParameters: queryParametrs,
      );
      dynamic raw = r.data;
      if (raw is Map) {
        raw = raw['data'] ?? raw;
      }
      if (raw is Map) {
        raw = raw['data'] ?? raw['rows'] ?? raw['list'] ?? raw;
      }
      if (raw is Map) {
        raw =
            raw['rows'] ?? raw['records'] ?? raw['list'] ?? raw['data'] ?? raw;
      }
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      if (raw is Map) {
        return [Map<String, dynamic>.from(raw)];
      }
      return <Map<String, dynamic>>[];
    } catch (e) {
      _handleException(e);
      return <Map<String, dynamic>>[];
    }
  }

  // /dispatch/changeMainNodeShunting/save 新增下发转序通知单
  Future<dynamic> saveChangeMainNodeShunting({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      final r = await AppApi.dio.post(
        '/dispatch/changeMainNodeShunting/save',
        data: queryParametrs,
      );
      logger.i(r.data);
      return r.data;
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // /dispatch/changeMainNodeShunting/enableAutomaticShunting 编辑下发/批量人工确认
  Future<dynamic> enableChangeMainNodeShunting(
    List<Map<String, dynamic>> queryParametrs,
  ) async {
    try {
      final r = await AppApi.dio.post(
        '/dispatch/changeMainNodeShunting/enableAutomaticShunting',
        data: queryParametrs,
      );
      logger.i(r.data);
      return r.data;
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // /dispatch/changeMainNodeShunting/disableAutomaticShunting 废弃转序通知单
  Future<dynamic> disableChangeMainNodeShunting(
    List<String> codes,
  ) async {
    try {
      final r = await AppApi.dio.post(
        '/dispatch/changeMainNodeShunting/disableAutomaticShunting',
        data: codes,
        options: Options(contentType: Headers.jsonContentType),
      );
      logger.i(r.data);
      return r.data;
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // /dispatch/trainRepairScheduleEdit/getScheduleEditAndCompleteStatusByRepairMainNodeCode
  // 根据工序节点查该机车可转入的排程节点
  Future<List<Map<String, dynamic>>>
      getScheduleEditAndCompleteStatusByRepairMainNodeCode({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      final r = await AppApi.dio.get(
        '/dispatch/trainRepairScheduleEdit/'
        'getScheduleEditAndCompleteStatusByRepairMainNodeCode',
        queryParameters: queryParametrs,
      );
      dynamic raw = r.data;
      if (raw is Map) {
        raw = raw['data'] ?? raw;
      }
      if (raw is Map) {
        raw = raw['data'] ?? raw['rows'] ?? raw['list'] ?? raw;
      }
      if (raw is Map) {
        raw =
            raw['rows'] ?? raw['records'] ?? raw['list'] ?? raw['data'] ?? raw;
      }
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      if (raw is Map) {
        return [Map<String, dynamic>.from(raw)];
      }
      return <Map<String, dynamic>>[];
    } catch (e) {
      _handleException(e);
      return <Map<String, dynamic>>[];
    }
  }

  // /dispatch/masSaleInformation/getMasInformationByJt28Code
  Future<dynamic> getMasSaleInformation(
    Map<String, dynamic> queryParametrs,
  ) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/masSaleInformation/getMasInformationByJt28Code',
        queryParameters: queryParametrs,
      );
      logger.i('getMasSaleInformation: ${(r.data)['data']}');
      return (r.data)['data'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // /dispatch/masSaleInformation/selectAll
  Future<List<Map<String, dynamic>>> getMasSaleInformationList({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      final r = await AppApi.dio.get(
        '/dispatch/masSaleInformation/selectAll',
        queryParameters: queryParametrs,
      );
      dynamic raw = r.data;
      if (raw is Map) {
        raw = raw['data'] ?? raw;
      }
      if (raw is Map) {
        raw = raw['data'] ?? raw['rows'] ?? raw['list'] ?? raw;
      }
      if (raw is Map) {
        raw =
            raw['rows'] ?? raw['records'] ?? raw['list'] ?? raw['data'] ?? raw;
      }
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      if (raw is Map) {
        return [Map<String, dynamic>.from(raw)];
      }
      return <Map<String, dynamic>>[];
    } catch (e) {
      _handleException(e);
      return <Map<String, dynamic>>[];
    }
  }

  //jcjxsystem/message/getMessageInfo  响应格式: { code, message, data: { sysMessageVO: [...], count } }
  Future<dynamic> getMessageInfo({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      final body = queryParametrs ?? {};
      // 15秒轮询接口，不打日志避免刷屏
      var r = await AppApi.dio.post(
        '/jcjxsystem/message/getMessageInfo',
        data: body,
        options: Options(
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
      return _unwrapPollingPayload(r.data, '[消息数量轮询]');
    } catch (e) {
      _handleException(e);
      return [];
    }
  }
  // /dispatch/shuntingNotice/selectAll
  Future<dynamic> getShuntingNotice({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/shuntingNotice/selectAll',
        queryParameters: queryParametrs,
      );
      return _unwrapPollingPayload(r.data, '[调车未读轮询]');
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  /// 轮询接口响应兼容：data 可能是 Map / List / JSON 字符串。
  /// 直接对非 Map 取 ['data'] 会抛
  /// type 'String' is not a subtype of type 'int' of 'index'
  dynamic _unwrapPollingPayload(dynamic raw, String tag) {
    // 兼容 {code,data:...} 与直接返回 {total,rows} 两种结构
    dynamic v = raw is Map
        ? (raw.containsKey('data') ? raw['data'] : raw)
        : raw;
    v = _unwrapData(v);
    if (v is String) {
      try {
        v = jsonDecode(v);
      } catch (_) {}
      v = _unwrapData(v);
    }
    if (v is Map || v is List) return v;
    _logLargeTagged('$tag[异常结构]', raw);
    return <String, dynamic>{};
  }

  // /dispatch/shuntingReceiveGroup/selectAll
  Future<dynamic> getShuntingReceiveGroup({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      debugPrintSynchronously(
        '[修程通知单签收组] 请求开始 query=$queryParametrs',
      );
      _logLargeTagged('[修程通知单签收组][QUERY]', queryParametrs ?? {});
      var r = await AppApi.dio.get(
        '/dispatch/shuntingReceiveGroup/selectAll',
        queryParameters: queryParametrs,
      );
      _logLargeTagged('[修程通知单签收组][RAW_RESPONSE]', r.data);
      final outer = r.data;
      final d1 = outer is Map ? outer['data'] : null;
      final d2 = d1 is Map ? d1['data'] : null;
      final d3 = d2 is Map ? d2['data'] : null;
      if (d3 is Map && d3['rows'] is List) {
        debugPrintSynchronously(
          '[修程通知单签收组] 请求完成 rows=${(d3['rows'] as List).length}',
        );
        return d3['rows'];
      }
      if (d2 is Map && d2['rows'] is List) {
        debugPrintSynchronously(
          '[修程通知单签收组] 请求完成 rows=${(d2['rows'] as List).length}',
        );
        return d2['rows'];
      }
      if (d3 is List) {
        debugPrintSynchronously(
          '[修程通知单签收组] 请求完成 rows=${d3.length}',
        );
        return d3;
      }
      if (d2 is List) {
        debugPrintSynchronously(
          '[修程通知单签收组] 请求完成 rows=${d2.length}',
        );
        return d2;
      }
      if (d1 is Map && d1['rows'] is List) {
        debugPrintSynchronously(
          '[修程通知单签收组] 请求完成 rows=${(d1['rows'] as List).length}',
        );
        return d1['rows'];
      }
      debugPrintSynchronously('[修程通知单签收组] 请求完成 rows=0');
      return [];
    } catch (e) {
      debugPrintSynchronously('[修程通知单签收组] 请求失败 error=$e');
      _handleException(e);
      return [];
    }
  }

  // 获取最新数据
  // /fileserver/TApkVersion/getLatestOne
  Future<dynamic> getLatestOne({
    String? env, // 环境参数：dev, test, release
  }) async {
    try {
      Map<String, dynamic> queryParams = {};
      if (env != null) {
        queryParams['env'] = env;
      }
      logger.i(queryParams);
      var r = await AppApi.dio.get(
        '/fileserver/TApkVersion/getLatestOne',
        queryParameters: queryParams.isNotEmpty ? queryParams : null,
      );
      // 解析返回的数据为 MyApkVersion 对象
      if (r.data['data'] != null) {
        return (r.data['data'])['data'];
      }
      return null;
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // 通过通用下载接口下载文件 (POST请求，参数为url)
  Future<String?> downloadFileByGeneralDownload({
    required String url,
    required String savePath,
    required Function(int, int) onReceiveProgress,
  }) async {
    try {
      // 使用 download 方法直接保存文件
      // url 是目标文件的地址，通过 POST body 传递给通用下载接口
      await AppApi.dio.download(
        '/fileserver/FileOperation/generalDownloadFile',
        savePath,
        data: {'url': url},
        options: Options(
          method: 'POST',
        ),
        onReceiveProgress: onReceiveProgress,
      );
      return savePath;
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // /dispatch/shuntingNotice/update  参数为 list
  Future<dynamic> updateShuntingNotice(List<dynamic>? queryParametrs) async {
    try {
      var r = await AppApi.dio.post(
        '/dispatch/shuntingNotice/update',
        data: queryParametrs,
        options: Options(
          contentType: Headers.jsonContentType,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
      logger.i((r.data)['data']);
      return (r.data)['data'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // /tasks/taskCertainPackage/wholePackageMutualInspection
  Future<BizResult> wholePackageMutualInspection(
    Map<String, dynamic>? queryParametrs,
  ) {
    return _postBizAction(
      '/tasks/taskCertainPackage/wholePackageMutualInspection',
      queryParametrs,
      tag: '互检完成',
    );
  }

  // /tasks/taskCertainPackage/wholePackageSpecialInspection
  Future<BizResult> wholePackageSpecialInspection(
    Map<String, dynamic>? queryParametrs,
  ) {
    return _postBizAction(
      '/tasks/taskCertainPackage/wholePackageSpecialInspection',
      queryParametrs,
      tag: '专检完成',
    );
  }

  //  /task/taskCertainPackage/getNeedToSpecialInspectionCertainPackageList
  Future<dynamic> getNeedToSpecialInspectionCertainPackageList(
    Map<String, dynamic>? queryParametrs,
  ) async {
    const path =
        '/tasks/taskCertainPackage/getNeedToSpecialInspectionCertainPackageList';
    final sw = Stopwatch()..start();
    try {
      logger.i('[待专检列表][REQ] baseUrl=${AppApi.dio.options.baseUrl} '
          'path=$path params=${_jsonText(queryParametrs)}');
      var r = await AppApi.dio.get(path, queryParameters: queryParametrs);
      sw.stop();
      logger.i('[待专检列表][RESP] ${sw.elapsedMilliseconds}ms '
          'status=${r.statusCode}');
      _logLargeTagged('[待专检列表][RAW]', r.data);
      final list = _extractListPayload(r.data);
      final result = list is List ? list : const [];
      logger.i('[待专检列表][PARSED] count=${result.length}');
      return result;
    } catch (e, stackTrace) {
      sw.stop();
      _handleException(e, stackTrace: stackTrace);
      return [];
    }
  }

  // 机统28施修
  Future<dynamic> jt28SaveOrUpdate(
    List<Map<String, dynamic>> queryParametrs,
  ) async {
    try {
      var r = await AppApi.dio.post(
        '/tasks/locomotiveMaintenanceLogDO/saveOrUpdate',
        data: queryParametrs,
      );
      logger.i((r.data)['data']);
      return (r.data)['data'];
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  // /tasks/locomotiveMaintenanceLogDO/updateUserId
  Future<dynamic> updateUserId(
    Map<String, dynamic> queryParametrs,
  ) async {
    try {
      var r = await AppApi.dio.post(
        '/tasks/locomotiveMaintenanceLogDO/update',
        data: queryParametrs,
      );
      logger.i((r.data)['data']);
      return (r.data)['data'];
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  // 预派工查询
  Future<MainDataStructure> getPreDispatchWork({
    Map<String, dynamic>? queryParametrs, // 分页参数
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/workInstructPackageUser/getPackageUserList',
        queryParameters: queryParametrs,
      );
      return MainDataStructure.fromJson((r.data['data'])['data']);
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
      _handleException(e);
      return MainDataStructure(
          assigned: false, packageUserDTOList: [], station: '');
    }
  }

  // 车号展示
  Future<InnerData> getTrainNum() async {
    try {
      var r = await AppApi.dio
          .get('/dispatch/trainRepairScheduleEdit/getNeedToDeptSchedulePlan');
      logger.i(r.data);
      return InnerData.fromJson(r.data['data']);
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
      _handleException(e);
      return InnerData(list: null, data: []);
    }
  }

  //置为AB端作业包 subparts/workInstructPackage/updateTaskInstructPackage
  Future<dynamic> updateTaskInstructPackage(
      List<WorkPackage> workPackages) async {
    try {
      var r = await AppApi.dio2.post(
        '/subparts/workInstructPackage/updateTaskInstructPackage',
        data: workPackages,
      );
      logger.i(r.data['data']);
      if ((r.data['data'])['data'] != null) {
        Map<String, dynamic> data = (r.data['data'])['data'];
        if (data['code'] == 500) {
          showToast(data['msg']);
        }
      }
      return r.data['data'];
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
    }
  }

  //同步作业包 subparts/workInstructPackage/syncWorkPackageToPackageUser
  Future<dynamic> syncWorkPackageToPackageUser({
    Map<String, dynamic>? queryParametrs, // 分页参数
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/workInstructPackage/syncWorkPackageToPackageUser',
        queryParameters: queryParametrs,
      );
      logger.i(r);
      logger.i(r.data['data']);
      return r.data['data'];
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
    }
  }

  //入段车号展示dynamic
  Future<dynamic> getTrainNumDynamic() async {
    try {
      var r = await AppApi.dio
          .get('/dispatch/trainRepairScheduleEdit/getNeedToDeptSchedulePlan');
      logger.i('展示获取信息');
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
    }
  }

  // 检修地点展示
  Future<TrainLocation> getstopLocation(
    Map<String, dynamic>? queryParametrs,
  ) async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/stopPosition/selectAll',
        queryParameters: queryParametrs,
      );
      logger.i(r.data['data']);
      return TrainLocation.fromJson((r.data['data'])['data']);
    } catch (e) {
      _handleException(e);
      return TrainLocation();
    }
  }

  // 动力类型查询
  Future<DynamicTypeList> getDynamicType({
    Map<String, dynamic>? queryParametrs, // 分页参数
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/jcDynamicType/selectAll',
        queryParameters: queryParametrs,
      );
      logger.i(r.data['data']);
      logger.i((r.data['data'])['data']['rows']);
      return DynamicTypeList.fromJson((r.data['data'])['data']);
    } catch (e) {
      _handleException(e);
      return DynamicTypeList();
    }
  }

  //  获取加工方法 /tasks/jt28Dict/selectAll
  Future<dynamic> getProcessMethod(
    Map<String, dynamic>? queryParametrs, // 分页参数
  ) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/jt28Dict/selectAll',
        queryParameters: queryParametrs,
      );
      logger.i(((r.data['data']))['data']['rows']);
      return (((r.data['data']))['data']['rows']);
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  // 故障零部件查询
  Future<dynamic> getFaultPart(Map<String, dynamic>? queryParametrs) async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/jcConfigNode/getPrefixConfigNode',
        queryParameters: queryParametrs,
      );
      // logger.i((r.data["data"])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

// 查询互检专检人员
  Future<dynamic> getCheckPerson(Map<String, dynamic>? queryParametrs) async {
    try {
      var r = await AppApi.dio.post(
        '/subparts/riskLevelPost/getUserList',
        data: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
    }
  }

  // tasks/taskContentItem/saveOrUpdate
  Future<dynamic> saveOrUpdateTaskContentItem(
      List<Map<String, dynamic>> queryParametrs) async {
    try {
      var r = await AppApi.dio.post(
        '/tasks/taskContentItem/saveOrUpdate',
        data: queryParametrs,
      );
      logger.i((r.data)['data']);
      return (r.data)['data'];
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  // 机车型号
  Future<JcTypeList> getJcType({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/jcType/selectAll',
        queryParameters: queryParametrs,
      );
      final data = r.data is Map ? r.data as Map : <String, dynamic>{};
      final outer = data['data'];
      final inner = (outer is Map) ? outer['data'] : null;
      final json = (inner is Map)
          ? Map<String, dynamic>.from(inner)
          : (outer is Map
              ? Map<String, dynamic>.from(outer)
              : <String, dynamic>{});
      return JcTypeList.fromJson(json);
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
      _handleException(e, stackTrace: stackTrace);
      return JcTypeList();
    }
  }

  // 获取车号（本质查询检修计划）
  Future<RepairPlanList> getRepairPlanList({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      _logLargeTagged('[机统28车号查询接口][QUERY]', queryParametrs ?? {});
      var r = await AppApi.dio.get(
        '/dispatch/trainEntry/selectAll',
        queryParameters: queryParametrs,
      );
      _logLargeTagged('[机统28车号查询接口][RAW_RESPONSE]', r.data);
      return RepairPlanList.fromJson((r.data['data'])['data']);
    } catch (e, stackTrace) {
      _handleException(e, stackTrace: stackTrace);
      return RepairPlanList();
    }
  }

  // 修程查询
  Future<RepairProcList> getRepairProc({
    Map<String, dynamic>? queryParametrs,
    bool silentError = false,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/repairProc/selectAll',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return RepairProcList.fromJson((r.data['data'])['data']);
    } catch (e) {
      _handleException(e, silent: silentError);
      return RepairProcList();
    }
  }

  // 修次查询
  Future<RepairTimesList> getRepairTimes({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/repairTimes/selectAll',
        queryParameters: queryParametrs,
      );
      return RepairTimesList.fromJson((r.data['data'])['data']);
    } catch (e) {
      _handleException(e);
      return RepairTimesList();
    }
  }

  // 新增入段
  Future<dynamic> newTrainEntry({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.post(
        '/dispatch/trainEntry/save',
        data: queryParametrs,
      );
      logger.i(r.data['data']);
      return r.data['data'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // 通过车号查询机车计划信息
  Future<dynamic> getTrainInfoByPlan({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.post(
        '/dispatch/trainEntryShunting/getTrainEntryShuntingByTrainNum',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  //查询修制
  Future<RepairSysResponse> selectRepairSys({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      logger.i('code');
      //get中使用queryParameters，post中使用data
      logger.i(queryParametrs!['dynamicCode']);
      var r = await AppApi.dio.get(
        '/subparts/repairSys/selectAll',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return RepairSysResponse.fromJson((r.data['data'])['data']);
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
      return RepairSysResponse();
    }
  }

  // 查询机统28相关 tasks/vJtWebSearch/selectAll
  Future<dynamic> selectRepairSys28({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/vJtWebSearch/selectAll',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
    }
  }

  Future<dynamic> selectRepairSys28ByConfigCodeList({
    Map<String, dynamic>? queryParametrs,
    Map<String, dynamic>? data,
  }) async {
    try {
      var r = await AppApi.dio.post(
        '/tasks/vJtWebSearch/selectAllByConfigCodeList',
        queryParameters: queryParametrs,
        data: data,
      );
      logger.i('selectAllByConfigCodeList: ${r.data}');
      return r.data;
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
      return null;
    }
  }

  // 机统28实际派工主列表接口 tasks/vJtWebSearch/selectNotCompletedJt28
  Future<dynamic> selectNotCompletedJt28({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/vJtWebSearch/selectNotCompletedJt28',
        queryParameters: queryParametrs,
      );
      logger.i('selectNotCompletedJt28: ${r.data}');
      // 响应可能被多层 data 包裹，尝试逐层解包
      final raw = r.data;
      if (raw is Map) {
        final inner = raw['data'];
        if (inner is Map) {
          final inner2 = inner['data'];
          if (inner2 is Map) return inner2;
          return inner;
        }
        return raw;
      }
      return raw;
    } catch (e, stackTrace) {
      logger.e('selectNotCompletedJt28: ${e.toString()}', e, stackTrace);
      return null;
    }
  }

  // 机统28派工 tasks/locomotiveMaitenanceLogDO/getNeedToDispatchJt28
  Future<dynamic> getNeedToDispatchJt28({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/locomotiveMaintenanceLogDO/getNeedToDispatchJt28',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
    }
  }

  // 机统28派工 tasks/locomotiveMaitenanceLogDO/getNeedToDispatchTeamJt28
  Future<dynamic> getNeedToDispatchTeamJt28({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/locomotiveMaintenanceLogDO/getNeedToDispatchTeamJt28',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
    }
  }

  // 机统28待作业 tasks/locomotiveMaitenanceLogDO/getNeedToWorkJt28
  Future<dynamic> getNeedToWorkJt28({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/locomotiveMaintenanceLogDO/getNeedToWorkJt28',
        queryParameters: queryParametrs,
      );
      final list = _extractListPayload(r.data);
      logger.i('[机统28待作业] 返回 ${list is List ? list.length : 0} 条');
      return list ?? (r.data['data'] is Map ? (r.data['data'])['data'] : null);
    } catch (e) {
      _handleException(e);
    }
  }

  // 机统28领活（入参为主键数组，逐条返回 Jt28ClaimResultVO）
  Future<BizResult> claimJt28(List<String> codes) {
    return _postBizAction(
      '/tasks/locomotiveMaintenanceLogDO/claimJt28',
      codes,
      tag: '机统28领活',
    );
  }

  // 机统28取消领活（入参为主键数组，逐条返回 Jt28ClaimResultVO）
  Future<BizResult> cancelClaimJt28(List<String> codes) {
    return _postBizAction(
      '/tasks/locomotiveMaintenanceLogDO/cancelClaimJt28',
      codes,
      tag: '机统28取消领活',
    );
  }

  // 机统28开工：沿用 saveOrUpdate，completeStatus=6
  Future<BizResult> startJt28Work(String code) {
    return _postBizAction(
      '/tasks/locomotiveMaintenanceLogDO/saveOrUpdate',
      [
        {'code': code, 'completeStatus': 6, 'status': 0}
      ],
      tag: '机统28开工',
    );
  }

  // 机统28待作业 tasks/locomotiveMaitenanceLogDO/getNeedToDispatchInspectionJt28
  Future<dynamic> getNeedToDispatchInspectionJt28({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/locomotiveMaintenanceLogDO/getNeedToDispatchInspectionJt28',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
    }
  }

  // tasks/locomotiveMainTenanceLogDO/queryMutualInspectionJt28ByUserId
  Future<dynamic> queryMutualInspectionJt28ByUserId({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/locomotiveMaintenanceLogDO/queryMutualInspectionJt28ByUserId',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
    }
  }

  // tasks/locomotiveMainTenanceLogDO/queryMutualInspectionJt28ByUserId
  Future<dynamic> querySpecialInspectionJt28ByUserId({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/locomotiveMaintenanceLogDO/querySpecialInspectionJt28ByUserId',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
    }
  }

  //获取 subparts/jcRoleConfigNode/getUerListByDeptId
  Future<dynamic> getUserListByDeptId({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      debugPrintSynchronously(
        '[修程通知单签收人] 请求开始 query=$queryParametrs',
      );
      _logLargeTagged('[修程通知单签收人][QUERY]', queryParametrs ?? {});
      var r = await AppApi.dio.get(
        '/subparts/jcRoleConfigNode/getUserListByDeptId',
        queryParameters: queryParametrs,
      );
      _logLargeTagged('[修程通知单签收人][RAW_RESPONSE]', r.data);
      final data = (r.data['data'])['data'];
      final rows = data is Map && data['rows'] is List
          ? data['rows'] as List
          : (data is List ? data : const []);
      debugPrintSynchronously(
        '[修程通知单签收人] 请求完成 rows=${rows.length}',
      );
      return data;
    } catch (e) {
      debugPrintSynchronously('[修程通知单签收人] 请求失败 error=$e');
      _handleException(e);
      return [];
    }
  }

  Future<dynamic> getVUserRolePostDetailListByRoleIdList(
    List<int> roleIdList,
  ) async {
    try {
      debugPrintSynchronously(
        '[修程通知单签收角色] 请求开始 roleIdList=$roleIdList',
      );
      _logLargeTagged('[修程通知单签收角色][QUERY]', roleIdList);
      final r = await AppApi.dio2.post(
        '/jcjxsystem/sysUser/getVUserRolePostDetailListByRoleIdList',
        data: roleIdList,
      );
      _logLargeTagged('[修程通知单签收角色][RAW_RESPONSE]', r.data);
      final outer = r.data is Map ? r.data['data'] : null;
      final data = outer is Map ? outer['data'] : null;
      final rows = data is Map ? data.keys.toList() : const [];
      debugPrintSynchronously(
        '[修程通知单签收角色] 请求完成 rows=${rows.length}',
      );
      return data ?? [];
    } catch (e) {
      debugPrintSynchronously('[修程通知单签收角色] 请求失败 error=$e');
      _handleException(e);
      return [];
    }
  }

  //dispatch/masAfterSaleShunting/Update
  Future<dynamic> update({
    dynamic data,
  }) async {
    try {
      var r = await AppApi.dio.post(
        '/dispatch/masAfterSaleShunting/update',
        data: data,
      );
      logger.i(r.data);
      return r.data;
    } catch (e) {
      _handleException(e);
    }
  }

  Future<dynamic> saveMasNotice({
    required Map<String, dynamic> data,
  }) async {
    try {
      debugPrintSynchronously('[修程通知单保存] 请求开始');
      _logLargeTagged('[修程通知单保存][QUERY]', data);
      final r = await AppApi.dio.post(
        '/dispatch/masNotice/save',
        data: data,
      );
      _logLargeTagged('[修程通知单保存][RAW_RESPONSE]', r.data);
      final code = r.data is Map ? r.data['code'] : null;
      debugPrintSynchronously('[修程通知单保存] 请求完成 code=$code');
      return r.data;
    } catch (e) {
      debugPrintSynchronously('[修程通知单保存] 请求失败 error=$e');
      _handleException(e);
    }
  }

  Future<dynamic> saveFaultDisposalNotice({
    required Map<String, dynamic> data,
  }) async {
    try {
      debugPrintSynchronously('[检修过程故障处置单保存] 请求开始');
      _logLargeTagged('[检修过程故障处置单保存][QUERY]', data);
      final r = await AppApi.dio.post(
        '/dispatch/masFaultDisposal/save',
        data: data,
      );
      _logLargeTagged('[检修过程故障处置单保存][RAW_RESPONSE]', r.data);
      final code = r.data is Map ? r.data['code'] : null;
      debugPrintSynchronously('[检修过程故障处置单保存] 请求完成 code=$code');
      return r.data;
    } catch (e) {
      debugPrintSynchronously('[检修过程故障处置单保存] 请求失败 error=$e');
      _handleException(e);
    }
  }

  Future<dynamic> publishRepairProcessFaultShunting({
    required Map<String, dynamic> data,
  }) async {
    try {
      debugPrintSynchronously('[检修过程故障处置单提报] 请求开始');
      _logLargeTagged('[检修过程故障处置单提报][QUERY]', data);
      final r = await AppApi.dio.post(
        '/dispatch/repairProcessFaultShunting/manualPublish',
        data: data,
      );
      _logLargeTagged('[检修过程故障处置单提报][RAW_RESPONSE]', r.data);
      final code = r.data is Map ? r.data['code'] : null;
      debugPrintSynchronously('[检修过程故障处置单提报] 请求完成 code=$code');
      return r.data;
    } catch (e) {
      debugPrintSynchronously('[检修过程故障处置单提报] 请求失败 error=$e');
      _handleException(e);
    }
  }

  /// 接口：POST /dispatch/repairProcessFaultShunting/update
  /// 保存故障处置单明细（仅更新 detailList，不发送签收）。
  Future<dynamic> updateRepairProcessFaultShunting({
    required Map<String, dynamic> data,
  }) async {
    try {
      debugPrintSynchronously('[检修过程故障处置单保存] 请求开始');
      _logLargeTagged('[检修过程故障处置单保存][QUERY]', data);
      final r = await AppApi.dio.post(
        '/dispatch/repairProcessFaultShunting/update',
        data: data,
      );
      _logLargeTagged('[检修过程故障处置单保存][RAW_RESPONSE]', r.data);
      final code = r.data is Map ? r.data['code'] : null;
      debugPrintSynchronously('[检修过程故障处置单保存] 请求完成 code=$code');
      return r.data;
    } catch (e) {
      debugPrintSynchronously('[检修过程故障处置单保存] 请求失败 error=$e');
      _handleException(e);
    }
  }

  /// 查询指定调车类型下可发布的角色列表
  /// 接口：GET /dispatch/shuntingRole/selectAll?shuntingType=25
  /// 返回 rows（每项含 roleId、roleName、shuntingType 等），
  /// 用于判断当前用户角色是否有权发布检修过程故障处置单
  Future<List<Map<String, dynamic>>> getShuntingRoleList({
    int shuntingType = 25,
    bool silentError = false,
  }) async {
    try {
      debugPrintSynchronously('[调车角色查询] 请求开始 shuntingType=$shuntingType');
      final r = await AppApi.dio.get(
        '/dispatch/shuntingRole/selectAll',
        queryParameters: {
          'shuntingType': shuntingType,
          'pageNum': 1,
          'pageSize': 100,
        },
      );
      _logLargeTagged('[调车角色查询][RAW_RESPONSE]', r.data);
      // 返回结构：data.data.rows（三层嵌套）
      dynamic root = r.data;
      final outer = root is Map ? root['data'] : null;
      final inner = outer is Map ? outer['data'] : null;
      dynamic rows;
      if (inner is Map) {
        rows = inner['rows'] ?? inner['data'];
      } else if (outer is Map) {
        rows = outer['rows'];
      } else if (root is Map) {
        rows = root['rows'];
      }
      final result = <Map<String, dynamic>>[];
      if (rows is List) {
        for (final e in rows) {
          if (e is Map) result.add(Map<String, dynamic>.from(e));
        }
      }
      debugPrintSynchronously('[调车角色查询] 请求完成 rows=${result.length}');
      return result;
    } catch (e) {
      debugPrintSynchronously('[调车角色查询] 请求失败 error=$e');
      _handleException(e, silent: silentError);
      return <Map<String, dynamic>>[];
    }
  }

  Future<dynamic> queryRepairProcessFaultDetailsForManualDispatch({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      debugPrintSynchronously('[检修过程故障处置单JT28明细] 请求开始 query=$queryParametrs');
      _logLargeTagged('[检修过程故障处置单JT28明细][QUERY]', queryParametrs ?? {});
      final r = await AppApi.dio.get(
        '/dispatch/repairProcessFaultShunting/queryDetailsForManualDispatch',
        queryParameters: queryParametrs,
      );
      _logLargeTagged('[检修过程故障处置单JT28明细][RAW_RESPONSE]', r.data);
      final data = r.data is Map ? r.data as Map : <String, dynamic>{};
      final outer = data['data'];
      final inner = outer is Map ? outer['data'] : null;
      final detailList = inner is Map
          ? inner['detailList']
          : (outer is Map ? outer['detailList'] : (data['detailList']));
      final rows = detailList ??
          (inner is List ? inner : (outer is List ? outer : data['rows']));
      final rowsCount = rows is List ? rows.length : 0;
      debugPrintSynchronously('[检修过程故障处置单JT28明细] 请求完成 rows=$rowsCount');
      return inner ?? outer ?? data;
    } catch (e) {
      debugPrintSynchronously('[检修过程故障处置单JT28明细] 请求失败 error=$e');
      _handleException(e);
    }
  }

  Future<dynamic> getMasNoticeSelectAll({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      debugPrintSynchronously('[修程通知单回写] 请求开始 query=$queryParametrs');
      _logLargeTagged('[修程通知单回写][QUERY]', queryParametrs ?? {});
      final r = await AppApi.dio.get(
        '/dispatch/masNotice/selectAll',
        queryParameters: queryParametrs,
      );
      _logLargeTagged('[修程通知单回写][RAW_RESPONSE]', r.data);
      final data = r.data is Map ? r.data as Map : <String, dynamic>{};
      final outer = data['data'];
      final inner = outer is Map ? outer['data'] : null;
      final rows = inner is Map
          ? inner['rows']
          : (outer is Map ? outer['rows'] : (data['rows'] ?? inner ?? outer));
      final rowsCount = rows is List ? rows.length : 0;
      debugPrintSynchronously('[修程通知单回写] 请求完成 rows=$rowsCount');
      return inner ?? outer ?? data;
    } catch (e) {
      debugPrintSynchronously('[修程通知单回写] 请求失败 error=$e');
      _handleException(e);
    }
  }

  /// 接口：GET /dispatch/repairProcessFaultShunting/selectAll?code=xxx
  /// 按处置单主表 code 回查整张故障处置单（表头+detailList故障明细+
  /// shuntingNoticeList签收人）。响应为三层嵌套，业务数据在 data.data.rows。
  Future<dynamic> getRepairProcessFaultShuntingSelectAll({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      debugPrintSynchronously('[机车检修过程故障处置单] 请求开始 query=$queryParametrs');
      _logLargeTagged('[机车检修过程故障处置单][QUERY]', queryParametrs ?? {});
      final r = await AppApi.dio.get(
        '/dispatch/repairProcessFaultShunting/selectAll',
        queryParameters: queryParametrs,
      );
      _logLargeTagged('[机车检修过程故障处置单][RAW_RESPONSE]', r.data);
      final data = r.data is Map ? r.data as Map : <String, dynamic>{};
      final outer = data['data'];
      final inner = outer is Map ? outer['data'] : null;
      final rows = inner is Map
          ? inner['rows']
          : (outer is Map ? outer['rows'] : (data['rows'] ?? inner ?? outer));
      final rowsCount = rows is List ? rows.length : 0;
      debugPrintSynchronously('[机车检修过程故障处置单] 请求完成 rows=$rowsCount');
      return inner ?? outer ?? data;
    } catch (e) {
      debugPrintSynchronously('[机车检修过程故障处置单] 请求失败 error=$e');
      _handleException(e);
    }
  }

  // 获取 /dispatch/releaseShunting/save
  Future<dynamic> releaseShunting({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.post(
        '/dispatch/releaseShunting/save',
        queryParameters: queryParametrs,
      );
      logger.i(r.data);
      return r.data;
    } catch (e) {
      _handleException(e);
    }
  }

  //上传 plan/repairPlan/addTempPlan
  Future<dynamic> uploadPlan({
    Map<String, dynamic>? queryParametrs,
  }) async {
    // try {
    var r = await AppApi.dio.post(
      '/plan/repairPlan/addTempPlan',
      queryParameters: queryParametrs,
    );
    logger.i(r.data);
    return r.data;
  }

  // 查看领取作业包
  Future<dynamic> getWorkPackage({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/taskInstructPackage/getCommonPackageList',
        queryParameters: queryParametrs,
      );
      logger.i(r.data['data']);
      return WorkPackageList.fromJson(r.data['data']);
    } catch (e) {
      _handleException(e);
      return WorkPackageList(data: []);
    }
  }

  // 成为主修
  Future<BizResult> beMainRepair(
    List<String> queryParametrs,
  ) {
    return _postBizAction(
      '/tasks/taskInstructPackage/selectPersonalPackage',
      queryParametrs,
      tag: '领取主修',
      client: AppApi.dio2,
    );
  }

  // 取消主修
  Future<BizResult> cancelMainRepair(List<String> queryParametrs) {
    return _postBizAction(
      '/tasks/taskInstructPackage/cancelPersonalPackage',
      queryParametrs,
      tag: '取消主修',
      client: AppApi.dio2,
    );
  }

  // 成为辅修
  Future<BizResult> beAssistantRepair(List<String> queryParametrs) {
    return _postBizAction(
      '/tasks/taskInstructPackage/selectAssistantPackage',
      queryParametrs,
      tag: '领取辅修',
      client: AppApi.dio2,
    );
  }

  //查询机车预派工机车
  Future<dynamic> getNotEnterTrainPlan(
      {Map<String, dynamic>? queryParameters}) async {
    try {
      var r = await AppApi.dio
          .post('/plan/repairPlan/getNotEnterTrainPlan', data: queryParameters);
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  //查询班组
  Future<dynamic> getTeamInfo(Map<String, dynamic>? queryParametrs) async {
    //获取班组
    var r = await AppApi.dio.get(
        '/tasks/deptSchedule/getDeptScheduleByPlanCodeAndDeptId',
        queryParameters: queryParametrs);
    logger.i((r.data['data'])['data']);
    return (r.data['data'])['data'];
  }

  // 取消辅修
  Future<BizResult> cancelAssistantRepair(List<String> queryParametrs) {
    return _postBizAction(
      '/tasks/taskInstructPackage/cancelAssistantPackage',
      queryParametrs,
      tag: '取消辅修',
      client: AppApi.dio2,
    );
  }

  // /subparts/repairProc/selectAll

  //dispatch/trainEntry/selectAll
  Future<dynamic> getTrainEntryDynamic(
      Map<String, dynamic>? queryParametrs) async {
    var r = await AppApi.dio.get(
      '/dispatch/trainEntry/selectAll',
      queryParameters: queryParametrs,
    );
    logger.i((r.data['data'])['data']);

    return (r.data['data'])['data'];
  }

  // dispatch/trainEntry/getTrainEntryByRepairMainNodeCodeList
  Future<Map<String, List<dynamic>>> getTrainEntryByRepairMainNodeCodeList(
      List<String> codeList) async {
    var r = await AppApi.dio2.post(
      '/dispatch/trainEntry/getTrainEntryByRepairMainNodeCodeList',
      data: codeList,
      options: Options(contentType: Headers.jsonContentType),
    );

    //将Map<String, dynamic>转换为Map<String, List<dynamic>>
    Map<String, List<dynamic>> map = {};
    for (var key in (r.data['data'])['data'].keys) {
      map[key] = (r.data['data'])['data'][key];
    }
    logger.i(map.toString());
    // return (r.data["data"])['data'];
    return map;
  }

  // dispatch/trainEntry/getRepairingTrainStatus
  Future<dynamic> getRepairingTrainStatus(List<String> codeList) async {
    var r = await AppApi.dio2.post(
      '/dispatch/trainEntry/getRepairingTrainStatus',
      data: codeList,
      options: Options(contentType: Headers.jsonContentType),
    );
    logger.i(r.data['data']);
    return r.data['data'];
  }

  // 上传油量照片
  Future<int> uploadOilImg(
      {Map<String, dynamic>? queryParametrs, File? imagedata}) async {
    try {
      FormData formData = FormData.fromMap({
        'trainEntryCode': queryParametrs!['trainEntryCode'],
        'uploadFileList': await MultipartFile.fromFile(imagedata!.path)
      });
      var r = await AppApi.dio.post('/fileserver/oilInfoFile/uploadFile',
          data: formData, options: Options(contentType: 'multipart/form-data'));
      logger.i('uploadOilImg${r.data}');
      return (r.data['code']);
    } catch (e) {
      _handleException(e);
      return -1; // 根据具体情况返回合适的表示错误的值，这里返回 -1 示意上传失败
    }
  }

  //上传机统28图片参数只有二进制文件
  Future<dynamic> uploadImgJt28({File? imagedata}) async {
    try {
      FormData formData = FormData.fromMap(
          {'uploadFileList': await MultipartFile.fromFile(imagedata!.path)});
      var r = await AppApi.dio.post('/fileserver/shuntingFile/uploadFile',
          data: formData, options: Options(contentType: 'multipart/form-data'));
      logger.i(r.data['data']);
      return (r.data['data']);
    } catch (e) {
      _handleException(e);
      return ''; // 根据具体情况返回合适的表示错误的值，这里返回 -1 示意上传失败
    }
  }

  //增加信息

  //上传调查清单图片
  Future<dynamic> uploadShuntingInfo(
      {required List<File>? data, String? code}) async {
    try {
      Map<String, dynamic> formMap = {};
      formMap['shuntingCode'] = code;
      if (data!.isNotEmpty) {
        List<MultipartFile> fileList = [];
        for (var i = 0; i < data.length; i++) {
          fileList.add(await MultipartFile.fromFile(data[i].path));
        }
        formMap['multipartFileList'] = fileList;
      }
      FormData formData = FormData.fromMap(formMap);
      var r = await AppApi.dio.post('/fileserver/shuntingFile/uploadFile',
          data: formData, options: Options(contentType: 'multipart/form-data'));
      logger.i(r.data['data']);
      return (r.data['data']);
    } catch (e) {
      _handleException(e);
      return ''; // 根据具体情况返回合适的表示错误的值，这里返回 -1 示意上传失败
    }
  }

  // 获取作业进度
  Future<dynamic> getWorkProgress(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      final path = '/tasks/taskInstructPackage/getRepairMainNodeProgress';
      final body = queryParametrs ?? const <String, dynamic>{};
      logger.i('====== [范围作业进度接口] 开始 ======');
      logger.i('[范围作业进度] HTTP=POST path=$path');
      logger.i('[范围作业进度] baseURL=${AppApi.dio.options.baseUrl}');
      logger.i('[范围作业进度] 请求参数(JSON)=${jsonEncode(body)}');
      final sw = Stopwatch()..start();
      final r = await AppApi.dio.post(path, data: body);
      sw.stop();
      logger.i('[范围作业进度] 耗时=${sw.elapsedMilliseconds}ms statusCode=${r.statusCode}');
      logger.i('[范围作业进度] 实际URL=${r.requestOptions.uri}');
      logger.i('[范围作业进度] Dio原始响应=${jsonEncode(r.data)}');
      final parsed = _extractListPayload(r.data);
      if (parsed == null) {
        logger.w(
            '[范围作业进度] 未解析出列表，响应顶层类型=${r.data.runtimeType}'
            '${r.data is Map ? ' 键=${(r.data as Map).keys.toList()}' : ''}');
      }
      logger.i('[范围作业进度] 解析后返回类型=${parsed?.runtimeType}');
      logger.i('[范围作业进度] 解析后返回=${jsonEncode(parsed)}');
      logger.i('====== [范围作业进度接口] 结束 ======');
      return parsed ?? [];
    } catch (e, stack) {
      logger.e('[范围作业进度接口][ERR] $e', e, stack);
      _handleException(e);
      return [];
    }
  }

  /// 获取班组作业包进度（范围作业进度 → 班组作业进度二级页）
  /// POST /tasks/taskInstructPackage/getPackageProgress
  Future<dynamic> getPackageProgress(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      final path = '/tasks/taskInstructPackage/getPackageProgress';
      final body = queryParametrs ?? const <String, dynamic>{};
      logger.i('====== [班组作业进度接口] 开始 ======');
      logger.i('[班组作业进度] HTTP=POST path=$path');
      logger.i('[班组作业进度] baseURL=${AppApi.dio.options.baseUrl}');
      logger.i('[班组作业进度] 请求参数(JSON)=${jsonEncode(body)}');
      final sw = Stopwatch()..start();
      final r = await AppApi.dio.post(path, data: body);
      sw.stop();
      logger.i('[班组作业进度] 耗时=${sw.elapsedMilliseconds}ms statusCode=${r.statusCode}');
      logger.i('[班组作业进度] 实际URL=${r.requestOptions.uri}');
      logger.i('[班组作业进度] Dio原始响应类型=${r.data.runtimeType}');
      logger.i('[班组作业进度] Dio原始响应=${jsonEncode(r.data)}');
      final parsed = _extractListPayload(r.data);
      if (parsed == null) {
        logger.w(
            '[班组作业进度] 未解析出列表，响应顶层类型=${r.data.runtimeType}'
            '${r.data is Map ? ' 键=${(r.data as Map).keys.toList()}' : ''}');
      }
      logger.i('[班组作业进度] 解析后返回类型=${parsed?.runtimeType}');
      logger.i('[班组作业进度] 解析后返回=${jsonEncode(parsed)}');
      logger.i('====== [班组作业进度接口] 结束 ======');
      return parsed ?? [];
    } catch (e, stack) {
      logger.e('[班组作业进度接口][ERR] $e', e, stack);
      _handleException(e);
      return [];
    }
  }

  /// 新总览接口：按车间聚合范围作业与机统28的自检/互检/专检进度
  Future<dynamic> getWorkProgressOverview(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      log(queryParametrs.toString());
      final r = await AppApi.dio.post(
        '/tasks/taskInstructPackage/getWorkProgressOverview',
        data: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  Future<int> uploadShuntingFile(
      {Map<String, dynamic>? queryParametrs,
      required List<File> imagedatas}) async {
    try {
      Map<String, dynamic> formMap = {};
      formMap['shuntingCode'] = queryParametrs?['code'];

      if (imagedatas.isNotEmpty) {
        List<MultipartFile> fileList = [];
        for (var i = 0; i < imagedatas.length; i++) {
          fileList.add(await MultipartFile.fromFile(imagedatas[i].path));
        }
        formMap['uploadFileList'] = fileList;
      }
      FormData formData = FormData.fromMap(formMap);
      var r = await AppApi.dio.post('/fileserver/shuntingFile/uploadFile',
          data: formData, options: Options(contentType: 'multipart/form-data'));
      logger.i(r.data['data']);
      return (r.data['data']);
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
      return -1;
    }
  }

  //上传作业项图片
  //传输多个图片
  Future<int> uploadCertainPackageImg(
      {Map<String, dynamic>? queryParametrs,
      required List<File> imagedatas}) async {
    try {
      Map<String, dynamic> formMap = {};
      formMap['certainPackageCodeList'] =
          queryParametrs?['certainPackageCodeList'];
      formMap['secondPackageCode'] = queryParametrs?['secondPackageCode'];
      if (imagedatas.isNotEmpty) {
        List<MultipartFile> fileList = [];
        for (var i = 0; i < imagedatas.length; i++) {
          fileList.add(await MultipartFile.fromFile(imagedatas[i].path));
        }
        formMap['uploadFileList'] = fileList;
      }
      FormData formData = FormData.fromMap(formMap);
      final sw = Stopwatch()..start();
      var r = await AppApi.dio.post(
          '/fileserver/taskCertainContentFile/uploadFile',
          data: formData,
          options: Options(
            contentType: 'multipart/form-data',
            // 文件上传单独放宽超时，避免全局 15s sendTimeout 把大文件直接判失败
            sendTimeout: const Duration(seconds: 120),
            receiveTimeout: const Duration(seconds: 120),
          ));
      sw.stop();
      logger.i(
          'uploadImg code=${r.data['code']} files=${imagedatas.length} cost=${sw.elapsedMilliseconds}ms');
      return (r.data['code']);
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
      return -1;
    }
  }

  /// 分批并发上传作业项媒体文件
  /// 返回仍然上传失败的文件列表（只重传失败文件，不做整包重来）
  Future<List<File>> uploadCertainPackageMedia({
    required String packageCode,
    required List<File> files,
    int batchSize = 2,
    int concurrency = 3,
    int retryTimes = 2,
  }) async {
    if (files.isEmpty) return const <File>[];
    if (packageCode.isEmpty) return List<File>.from(files);

    final batches = <List<File>>[];
    for (var i = 0; i < files.length; i += batchSize) {
      final end = i + batchSize < files.length ? i + batchSize : files.length;
      batches.add(files.sublist(i, end));
    }

    final failed = <File>[];
    for (var i = 0; i < batches.length; i += concurrency) {
      final end =
          i + concurrency < batches.length ? i + concurrency : batches.length;
      final group = batches.sublist(i, end);
      // 批次内部并发，批次之间按并发数推进
      final results = await Future.wait(group.map((batch) async {
        final code = await uploadCertainPackageImg(
          queryParametrs: {'certainPackageCodeList': packageCode},
          imagedatas: batch,
        );
        return code == 200 ? const <File>[] : batch;
      }));
      for (final batchFailed in results) {
        failed.addAll(batchFailed);
      }
    }

    if (failed.isEmpty) return const <File>[];

    // 只对失败文件逐个重传，避免把已经成功的文件再传一遍
    final stillFailed = <File>[];
    for (final file in failed) {
      var ok = false;
      for (var attempt = 0; attempt < retryTimes && !ok; attempt++) {
        if (attempt > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        final code = await uploadCertainPackageImg(
          queryParametrs: {'certainPackageCodeList': packageCode},
          imagedatas: [file],
        );
        ok = code == 200;
      }
      if (!ok) stillFailed.add(file);
    }
    logger.i(
        'uploadCertainPackageMedia total=${files.length} failed=${stillFailed.length}');
    return stillFailed;
  }

  // 完成作业项
  Future<int> finishCertainPackage(
      List<Map<String, dynamic>> queryParameters) async {
    try {
      var r = await AppApi.dio2.post(
          '/tasks/taskCertainPackage/completeTaskCertainPackage',
          data: queryParameters);
      logger.i(queryParameters);
      return (r.data['code']);
    } catch (e) {
      _handleException(e);
      return -1;
    }
  }

  // 查看分配作业包
  Future<dynamic> getAssignPackage(Map<String, dynamic>? queryParametrs) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/taskInstructPackage/getTaskPackageByTrainEntryCode',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
    }
  }

  // /dispatch/trainEntry/getTrainEntryAndDynamics
  // 查询检修调令
  Future<List<RepairGroup>> getTrainEntryAndDynamics(
      Map<String, dynamic>? queryParametrs,
      {bool silentError = false, Duration? receiveTimeout}) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainEntry/getTrainEntryAndDynamics',
        queryParameters: queryParametrs,
        options: Options(
          receiveTimeout: receiveTimeout ?? const Duration(seconds: 120),
          sendTimeout: const Duration(seconds: 30),
        ),
      );
      final rawData = (r.data['data'])['data'];
      if (rawData is! List) {
        return [];
      }
      final repairGroups = <RepairGroup>[];
      for (final item in rawData) {
        if (item is Map<String, dynamic>) {
          repairGroups.add(RepairGroup.fromJson(item));
        }
      }
      return repairGroups;
    } catch (e) {
      _handleException(e, silent: silentError);
      return const [];
    }
  }

  // 上传防溜照片
  Future<int> upSlipImg(
      {Map<String, dynamic>? queryParametrs, List<File>? imagedataList}) async {
    try {
      List<MultipartFile> multipartFiles = [];
      for (var file in imagedataList!) {
        var multipartFile = await MultipartFile.fromFile(file.path);
        multipartFiles.add(multipartFile);
      }

      final antiSlipType = queryParametrs?['antiSlipType'];
      final formMap = <String, dynamic>{
        'trainEntryCode': queryParametrs!['trainEntryCode'],
        'shuntingPlanCode': queryParametrs['shuntingPlanCode'],
        'uploadFileList': multipartFiles,
      };
      if (antiSlipType != null) {
        formMap['antiSlipType'] = antiSlipType;
      }
      FormData formData = FormData.fromMap(formMap);
      var r = await AppApi.dio.post('/fileserver/antiSlipFile/uploadFile',
          data: formData, options: Options(contentType: 'multipart/form-data'));
      logger.i('upSlipImg${r.data}');
      return (r.data['code']);
    } catch (e) {
      _handleException(e);
      return -1;
    }
  }

  // 上传调车防溜照片
  Future<int> upShuntingImg(
      {Map<String, dynamic>? queryParametrs, List<File>? imagedataList}) async {
    try {
      List<MultipartFile> multipartFiles = [];
      for (var file in imagedataList!) {
        var multipartFile = await MultipartFile.fromFile(file.path);
        multipartFiles.add(multipartFile);
      }

      final antiSlipType = queryParametrs?['antiSlipType'];
      final formMap = <String, dynamic>{
        'trainEntryCode': queryParametrs!['trainEntryCode'],
        'shuntingPlanCode': queryParametrs['shuntingPlanCode'],
        'uploadFileList': multipartFiles,
      };
      if (antiSlipType != null) {
        formMap['antiSlipType'] = antiSlipType;
      }
      FormData formData = FormData.fromMap(formMap);
      var r = await AppApi.dio.post('/fileserver/antiSlipFile/uploadFile',
          data: formData, options: Options(contentType: 'multipart/form-data'));
      logger.i('upShuntingImg${r.data}');
      return (r.data['code']);
    } catch (e) {
      _handleException(e);
      return -1;
    }
  }

  // 图片预览
  Future<Image?> previewImage({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      // 直接获取字节响应，指定responseType为bytes
      var response = await AppApi.dio.get(
          '/fileserver/FileOperation/previewImage',
          queryParameters: queryParametrs,
          options: Options(responseType: ResponseType.bytes));

      logger.i('previewImage bytes length: ${response.data?.length}');

      // 处理字节流数据
      if (response.data != null) {
        // response.data 应该是 Uint8List 类型的字节数据
        if (response.data is Uint8List) {
          return Image.memory(response.data as Uint8List);
        }
        // 如果是 List<int>，转换为 Uint8List
        else if (response.data is List<int>) {
          return Image.memory(Uint8List.fromList(response.data as List<int>));
        }
      }

      // 如果没有有效的数据，返回null
      return null;
    } catch (e) {
      _handleException(e);
      logger.e('previewImage 错误: $e');
      // 根据实际情况返回合适的默认图片或者抛出异常等，这里简单返回null
      return null;
    }
  }

  // 文件下载
  Future<dynamic> downloadFile({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      log(queryParametrs?['url']);
      var r = await AppApi.dio.post('/fileserver/FileOperation/downloadFile',
          queryParameters: queryParametrs);
      log('downloadFile${r.data}');
      return r;
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // 查看主流程节点以及工序节点
  Future<MainNodeList> getMainNodeANdProc1() async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/repairMainNode/getProcessingMainNodeAndProc',
      );
      logger.i((r.data['data'])['data']);
      return MainNodeList.fromJson(r.data['data']);
    } catch (e) {
      _handleException(e);
      return MainNodeList(data: []);
    }
  }

  // jcjxsystem/sysUser/selectAll
  Future<dynamic> getTeamUser({Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/jcjxsystem/sysUser/selectAll',
        queryParameters: queryParametrs,
      );
      // logger.i(((r.data["data"])["data"])['rows']);
      return ((r.data['data'])['data'])['rows'];
    } catch (e) {
      _handleException(e);
    }
  }

  // /subparts/riskLevelPost/getUserListByPostAndDeptId
  Future<dynamic> getUserListByPostAndDeptId(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/riskLevelPost/getUserListByPostAndDeptId',
        queryParameters: queryParametrs,
      );
      // logger.i(((r.data["data"])["data"])['rows']);
      logger.i(((r.data['data'])['data']));
      return ((r.data['data'])['data']);
    } catch (e) {
      _handleException(e);
    }
  }

  // jcjxsystem/sysUser/selectAll
  Future<dynamic> getUserList1({Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/jcjxsystem/sysUser/selectUserList',
        queryParameters: queryParametrs,
      );
      // logger.i(((r.data["data"])["data"])['rows']);
      return ((r.data['data'])['data'])['rows'];
    } catch (e) {
      _handleException(e);
    }
  }

  // /tasks/taskInstructPackage/update
  Future<dynamic> updateTaskInstructPackageRepairInfo(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.post(
        '/tasks/taskInstructPackage/update',
        data: queryParametrs,
      );
      logger.i(r.data);
      return r.data;
    } catch (e) {
      _handleException(e);
      return -1;
    }
  }

  // /dispatch/releaseShunting/save
  Future<dynamic> saveReleaseShunting(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.post(
        '/dispatch/releaseShunting/save',
        data: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
    }
  }

  //获取班组作业包
  Future<PackageUserData> getTeamWorkPackage(
      {Map<String, dynamic>? queryParametrs}) async {
    // try {
    var r = await AppApi.dio.get(
      '/subparts/workInstructPackageUser/getPakcageUserList',
      queryParameters: queryParametrs,
    );
    logger.i(r.data['data']);
    return PackageUserData.fromJson(r.data['data']);
    // } catch (e) {
    //   _handleException(e);
    //   return WorkPackageList(data: []);
    // }
  }

  //获取工序节点
  Future<RepairMainNode> getRepairMainNodeAll(
      {Map<String, dynamic>? queryParametrs}) async {
    // try {
    var r = await AppApi.dio.get(
      '/subparts/repairMainNode/selectAll',
      queryParameters: queryParametrs,
    );
    logger.i((r.data['data'])['data']);
    return RepairMainNode.fromJson((r.data['data'])['data']);
    // } catch (e) {
    //   _handleException(e);
    //   return RepairMainNode();
    // }
  }

  // 获取相关联排程 /dispatch/mainNodeSchedleNode/selectAll
  Future<dynamic> getMainNodeSchedleNodeAll(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/mainNodeScheduleNode/selectAll',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // 根据修程编码 + 工序主节点编码 获取排程节点
  // GET /dispatch/trainScheduleTemplate/getTemplateNodeByProcCodeAndMainNodeCode
  // 入参: procCode / repairMainNodeCode  (修程编码 + 主节点编码)
  Future<List<Map<String, dynamic>>> getTemplateNodeByProcCodeAndMainNodeCode({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainScheduleTemplate/getTemplateNodeByProcCodeAndMainNodeCode',
        queryParameters: queryParametrs,
      );
      logger.i(r.data['data']);
      final wrapped = r.data is Map ? (r.data as Map) : <String, dynamic>{};
      final d = wrapped['data'];
      final List raw;
      if (d is List) {
        raw = d;
      } else if (d is Map) {
        if (d.containsKey('rows') && d['rows'] is List) {
          raw = d['rows'] as List;
        } else if (d.containsKey('data') && d['data'] is List) {
          raw = d['data'] as List;
        } else if (d.containsKey('list') && d['list'] is List) {
          raw = d['list'] as List;
        } else if (d.containsKey('records') && d['records'] is List) {
          raw = d['records'] as List;
        } else {
          raw = [];
        }
      } else {
        raw = [];
      }
      // 显式逐个 Map<String, dynamic>.from，保证静态类型与 Future 返回类型匹配，避免 List<dynamic> 类型不匹配
      return raw
          .map<Map<String, dynamic>>((dynamic item) {
            if (item is Map<String, dynamic>) return item;
            if (item is Map) return Map<String, dynamic>.from(item);
            return <String, dynamic>{};
          })
          .cast<Map<String, dynamic>>()
          .toList();
    } catch (e, stackTrace) {
      _handleException(e, stackTrace: stackTrace);
      return const <Map<String, dynamic>>[];
    }
  }

  // 获取个人作业包
  // 该接口会返回每个作业包内嵌的作業项/作业内容/数据项，响应体可能达到数 MB。
  // 这里改为先取原始文本，再放到后台 isolate 里 jsonDecode，避免大 JSON 解析卡住 UI 线程；
  // 同时打印耗时与响应字节数，便于现场定位是网络慢还是解析慢。
  Future<dynamic> getPersonalWorkPackage(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      final sw = Stopwatch()..start();
      final r = await AppApi.dio.get(
        '/tasks/taskInstructPackage/getIndividualTaskPackage',
        queryParameters: queryParametrs,
        options: Options(responseType: ResponseType.plain),
      );
      final raw = r.data;
      final networkMs = sw.elapsedMilliseconds;
      dynamic decoded = raw;
      if (raw is String) {
        final text = raw.trim();
        // 网关偶发返回 200 空响应，按空列表处理，避免误弹“未知错误”
        if (text.isEmpty) return <dynamic>[];
        // 小响应直接解析，大响应（>64KB）交给后台 isolate，避免阻塞首帧
        decoded = text.length > 64 * 1024
            ? await Isolate.run<dynamic>(() => jsonDecode(text))
            : jsonDecode(text);
      }
      final dynamic body = decoded is Map ? decoded['data'] : null;
      final dynamic list = body is Map ? body['data'] : body;
      sw.stop();
      logger.i('[个人作业包] 网络=${networkMs}ms 总耗时=${sw.elapsedMilliseconds}ms '
          '字节=${raw is String ? raw.length : -1} '
          '条数=${list is List ? list.length : 0}');
      return list is List ? list : <dynamic>[];
    } catch (e) {
      _handleException(e);
      return <dynamic>[];
    }
  }

  // ===== 工位缺失台账（手持机） =====

  /// 列表数据可能存在的包装字段（按优先级）
  static const List<String> _listWrapperKeys = [
    'data',
    'rows',
    'list',
    'records',
    'items',
    'content',
    'page',
    'result',
  ];

  /// 兼容不同环境的响应结构，提取列表数据。
  /// 线上网关存在把 data/itemList 二次序列化为字符串、或额外包一层的情况，
  /// 这里统一解码并逐层兜底，避免线上解析成空列表。
  List<Map<String, dynamic>> _asListOfMaps(dynamic raw) {
    dynamic v = raw;
    for (var i = 0; i < 6; i++) {
      if (v is String) {
        final text = v.trim();
        if (!text.startsWith('{') && !text.startsWith('[')) break;
        try {
          v = jsonDecode(text);
        } catch (_) {
          break;
        }
        continue;
      }
      if (v is Map) {
        dynamic next;
        for (final key in _listWrapperKeys) {
          final value = v[key];
          if (value == null) continue;
          if (value is Map && value.isEmpty) continue;
          if (value is String && value.trim().isEmpty) continue;
          next = value;
          break;
        }
        if (next == null) break;
        v = next;
        continue;
      }
      break;
    }
    final found = _findListOfMaps(v, 0);
    if (found == null) return const <Map<String, dynamic>>[];
    return found
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  /// 深度查找响应中第一个对象数组，兜底未知的包装层
  List? _findListOfMaps(dynamic value, int depth) {
    if (depth > 5 || value == null) return null;
    if (value is String) {
      final text = value.trim();
      if (!text.startsWith('[') && !text.startsWith('{')) return null;
      try {
        return _findListOfMaps(jsonDecode(text), depth + 1);
      } catch (_) {
        return null;
      }
    }
    if (value is List) {
      if (value.isEmpty) return value;
      if (value.every((e) => e is Map)) return value;
      for (final child in value) {
        final found = _findListOfMaps(child, depth + 1);
        if (found != null) return found;
      }
      return null;
    }
    if (value is Map) {
      for (final key in _listWrapperKeys) {
        final found = _findListOfMaps(value[key], depth + 1);
        if (found != null) return found;
      }
      for (final child in value.values) {
        final found = _findListOfMaps(child, depth + 1);
        if (found != null) return found;
      }
    }
    return null;
  }

  /// 工位卡片列表
  Future<List<Map<String, dynamic>>> getWorkstationMissingWorkstations({
    int? deptId,
    String? keyword,
    bool onlyMissing = false,
  }) async {
    try {
      final params = <String, dynamic>{
        if (deptId != null) 'deptId': deptId,
        if (keyword != null && keyword.trim().isNotEmpty)
          'keyword': keyword.trim(),
        if (onlyMissing) 'onlyMissing': true,
      };
      logger.i(
          '[工位列表] GET /subparts/workstationMissingApp/workstation/list 参数=$params');
      final r = await AppApi.dio.get(
        '/subparts/workstationMissingApp/workstation/list',
        queryParameters: params,
      );
      final list = _asListOfMaps(r.data);
      logger.i('[工位列表] 原始响应=${r.data}');
      logger.i('[工位列表] 解析后条数=${list.length}');
      return list;
    } catch (e) {
      _handleException(e);
      return const <Map<String, dynamic>>[];
    }
  }

  /// 某工位下的缺失台账与作业内容
  Future<List<Map<String, dynamic>>> getWorkstationMissingLedgers({
    required String workstationCode,
    int? ledgerStatus,
    String? typeCode,
    String? repairProcCode,
  }) async {
    const path = '/subparts/workstationMissingApp/ledger/list';
    final params = <String, dynamic>{
      'workstationCode': workstationCode,
      if (ledgerStatus != null) 'ledgerStatus': ledgerStatus,
      if (typeCode != null && typeCode.isNotEmpty) 'typeCode': typeCode,
      if (repairProcCode != null && repairProcCode.isNotEmpty)
        'repairProcCode': repairProcCode,
    };
    final sw = Stopwatch()..start();
    logger.i('[工位提报记录] GET ${F.appBaseURL}${F.apiPrefix}$path 参数=$params');
    try {
      final r = await AppApi.dio.get(path, queryParameters: params);
      logger.i('[工位提报记录] 耗时=${sw.elapsedMilliseconds}ms '
          'statusCode=${r.statusCode} 实际URL=${r.requestOptions.uri}');
      logger.i('[工位提报记录] 原始响应=${_jsonText(r.data)}');
      final list = _asListOfMaps(r.data);
      logger.i('[工位提报记录] 解析后条数=${list.length}');
      if (list.isNotEmpty) {
        logger.i('[工位提报记录] 首条字段=${list.first.keys.toList()}');
      } else if (r.data is Map) {
        final body = r.data as Map;
        final code = body['code'] ?? body['status'];
        if (code != null &&
            code.toString() != '200' &&
            code.toString() != '0' &&
            !code.toString().startsWith('S_')) {
          logger.w('[工位提报记录] 业务码非成功 code=$code '
              'msg=${body['msg'] ?? body['message']}');
        }
        logger.w('[工位提报记录] 未解析到记录，顶层键=${body.keys.toList()}');
      }
      return list;
    } catch (e, st) {
      logger.e(
          '[工位提报记录] 请求失败 path=$path 参数=$params '
          'baseURL=${F.appBaseURL}${F.apiPrefix} 错误=$e',
          e,
          st);
      _handleException(e, stackTrace: st);
      rethrow;
    }
  }

  /// 该工位已配置的作业内容（提报查重参照）
  Future<List<Map<String, dynamic>>> getWorkstationMissingConfigured({
    required String workstationCode,
    String? typeCode,
    String? repairProcCode,
  }) async {
    try {
      final r = await AppApi.dio.get(
        '/subparts/workstationMissingApp/configured/list',
        queryParameters: {
          'workstationCode': workstationCode,
          if (typeCode != null && typeCode.isNotEmpty) 'typeCode': typeCode,
          if (repairProcCode != null && repairProcCode.isNotEmpty)
            'repairProcCode': repairProcCode,
        },
      );
      return _asListOfMaps(r.data);
    } catch (e) {
      _handleException(e);
      return const <Map<String, dynamic>>[];
    }
  }

  /// 范围域作业类型下拉（检修作业类型 T_TECH_ITEM_TYPE）
  /// category：0 机车检修（工位场景一般用它）、1 配件检修；不传返回全部启用项
  Future<List<Map<String, dynamic>>> getWorkstationMissingItemTypes({
    int? category,
  }) async {
    try {
      final r = await AppApi.dio.get(
        '/subparts/workstationMissingApp/itemType/list',
        queryParameters: {
          if (category != null) 'category': category,
        },
      );
      return _asListOfMaps(r.data);
    } catch (e) {
      _handleException(e);
      return const <Map<String, dynamic>>[];
    }
  }

  /// 工艺域工艺类型下拉（T_CRAFT_TYPE）
  /// 主接口：GET /subparts/craftType/selectAll
  /// 兜底：GET /subparts/workstationMissingApp/craftType/list（对接说明 3.7）
  Future<List<Map<String, dynamic>>> getWorkstationCraftTypes({
    String? typeCode,
    String? repairProcCode,
  }) async {
    final params = <String, dynamic>{
      if (typeCode != null && typeCode.isNotEmpty) 'typeCode': typeCode,
      if (repairProcCode != null && repairProcCode.isNotEmpty)
        'repairProcCode': repairProcCode,
    };
    final primary = await _getCraftTypeList(
      '/subparts/craftType/selectAll',
      params,
    );
    if (primary.isNotEmpty) return primary;
    return _getCraftTypeList(
      '/subparts/workstationMissingApp/craftType/list',
      params,
    );
  }

  Future<List<Map<String, dynamic>>> _getCraftTypeList(
    String path,
    Map<String, dynamic> params,
  ) async {
    try {
      logger.i('[工艺类型] GET $path 参数=$params');
      final r = await AppApi.dio.get(path, queryParameters: params);
      final list = _asListOfMaps(r.data);
      logger.i('[工艺类型] $path 解析条数=${list.length} 原始响应=${_jsonText(r.data)}');
      return list;
    } catch (e) {
      logger.w('[工艺类型] $path 请求异常：$e');
      return const <Map<String, dynamic>>[];
    }
  }

  /// 提报工位缺失（新建台账）；业务异常抛出带后端中文提示的 Exception
  Future<Map<String, dynamic>> submitWorkstationMissingReport(
    Map<String, dynamic> data,
  ) async {
    final r = await AppApi.dio.post(
      '/subparts/workstationMissingApp/report/submit',
      data: data,
    );
    final body = r.data;
    if (body is Map) {
      final code = body['code'];
      final ok = code == null || code == 200 || code.toString() == '200';
      if (!ok) {
        final msg = (body['message'] ?? body['msg'] ?? '提报失败').toString();
        throw Exception(msg);
      }
      final d = body['data'];
      final inner = (d is Map && d['data'] is Map) ? d['data'] : d;
      if (inner is Map) {
        return Map<String, dynamic>.from(inner);
      }
    }
    return <String, dynamic>{};
  }

  /// 现场照片上传，返回 MinIO 对象路径
  Future<String?> uploadWorkstationMissingImage(XFile file) async {
    try {
      final fileName = file.name.isNotEmpty
          ? file.name
          : file.path.split(RegExp(r'[\\/]+')).last;
      final bytes = await file.readAsBytes();
      final formData = FormData.fromMap({
        'file': MultipartFile.fromBytes(bytes, filename: fileName),
      });
      final r = await AppApi.dio.post(
        '/fileserver/FileOperation/generalUploadFile',
        queryParameters: {'folderName': 'workstationMissingLedger'},
        data: formData,
      );
      final body = r.data;
      if (body is String) {
        final s = body.trim();
        return s.isEmpty ? null : s;
      }
      if (body is Map) {
        final d = body['data'];
        if (d is String) return d.trim().isEmpty ? null : d.trim();
        if (d is Map) {
          final v = d['url'] ?? d['path'] ?? d['fileName'] ?? d['data'];
          if (v is String && v.trim().isNotEmpty) return v.trim();
        }
        final v = body['url'] ?? body['path'];
        if (v is String && v.trim().isNotEmpty) return v.trim();
      }
      logger.w('[工位提报] 上传返回无法解析: $body');
      return null;
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // ===== 试用反馈（T_TRIAL_OPINION，Web 与手持机共用同一套接口） =====

  /// 解析试用反馈接口响应：业务码在 data.code，提示在 data.message，实体在 data.data
  Map<String, dynamic> _trialOpinionResult(dynamic body) {
    dynamic inner = body;
    if (body is Map && body['data'] is Map) inner = body['data'];
    final code = inner is Map ? (inner['code']?.toString() ?? '') : '';
    final message = inner is Map ? (inner['message']?.toString() ?? '') : '';
    return {
      'ok': code.isEmpty || !code.startsWith('E_'),
      'code': code,
      'message': message,
      'data': inner is Map ? inner['data'] : null,
    };
  }

  /// 试用反馈分页查询，返回 {total, rows}
  Future<Map<String, dynamic>?> getTrialOpinionList({
    int pageNum = 1,
    int pageSize = 50,
    int? status,
    bool mine = false,
    String? keyword,
  }) async {
    try {
      final r = await AppApi.dio.get(
        '/jcjxsystem/trialOpinion/selectAll',
        queryParameters: {
          'pageNum': pageNum,
          'pageSize': pageSize,
          if (status != null) 'status': status,
          if (mine) 'mine': true,
          if (keyword != null && keyword.trim().isNotEmpty)
            'keyword': keyword.trim(),
        },
      );
      final data = _trialOpinionResult(r.data)['data'];
      if (data is Map) {
        return {
          'total': (data['total'] as num?)?.toInt() ?? 0,
          'rows': data['rows'] is List ? data['rows'] : const [],
        };
      }
      logger.w('[试用反馈] 列表未解析到数据: ${jsonEncode(r.data)}');
      return null;
    } catch (e) {
      _handleException(e, silent: true);
      return null;
    }
  }

  /// 试用反馈详情（含附件 trialOpinionFileList、canCompleteReview）
  Future<Map<String, dynamic>?> getTrialOpinionDetail(String id) async {
    try {
      final r = await AppApi.dio.get(
        '/jcjxsystem/trialOpinion/selectOne',
        queryParameters: {'id': id},
      );
      final data = _trialOpinionResult(r.data)['data'];
      return data is Map ? Map<String, dynamic>.from(data) : null;
    } catch (e) {
      _handleException(e, silent: true);
      return null;
    }
  }

  /// 试用反馈提报（服务端强制 status=0，返回体含新主键 code）
  Future<Map<String, dynamic>> saveTrialOpinion(
      Map<String, dynamic> data) async {
    try {
      final r = await AppApi.dio.post(
        '/jcjxsystem/trialOpinion/save',
        data: data,
      );
      logger.i('[试用反馈] 提报结果=${jsonEncode(r.data)}');
      return _trialOpinionResult(r.data);
    } catch (e) {
      _handleException(e);
      return {'ok': false, 'message': '提报失败，请检查网络后重试', 'data': null};
    }
  }

  /// 完成评审（仅提出人可操作，前端以 canCompleteReview 控制按钮）
  Future<Map<String, dynamic>> completeTrialOpinionReview({
    required String code,
    String? reviewComments,
  }) async {
    try {
      final r = await AppApi.dio.post(
        '/jcjxsystem/trialOpinion/completeReview',
        data: {
          'code': code,
          if (reviewComments != null && reviewComments.trim().isNotEmpty)
            'reviewComments': reviewComments.trim(),
        },
      );
      logger.i('[试用反馈] 完成评审结果=${jsonEncode(r.data)}');
      return _trialOpinionResult(r.data);
    } catch (e) {
      _handleException(e);
      return {'ok': false, 'message': '完成评审失败，请检查网络后重试', 'data': null};
    }
  }

  /// 试用反馈附件上传（先 save 拿到主键 fileCode，再上传图片）
  Future<bool> uploadTrialOpinionFiles({
    required String fileCode,
    required List<File> files,
  }) async {
    if (files.isEmpty) return true;
    try {
      final multipartFiles = await Future.wait(files.map((f) async =>
          MultipartFile.fromBytes(await f.readAsBytes(),
              filename: f.uri.pathSegments.last)));
      final r = await AppApi.dio.post(
        '/fileserver/trialOpinionFile/uploadFile',
        data: FormData.fromMap({
          'fileCode': fileCode,
          'multipartFileList': multipartFiles,
        }),
      );
      final body = r.data;
      logger.i('[试用反馈] 附件上传结果=${jsonEncode(body)}');
      return _uploadResultOk(body);
    } catch (e) {
      _handleException(e);
      return false;
    }
  }

  /// 兼容附件上传的各种返回结构：
  /// true / 1 / "true" / {code:200,data:true} / {data:{code:"S_xx",data:true}} 都算成功，
  /// 只有业务码以 E_ 开头或明确 false 才失败
  bool _uploadResultOk(dynamic body) {
    dynamic payload = body;
    if (body is Map && body.containsKey('data')) payload = body['data'];

    if (payload is Map) {
      final code = (payload['code'] ?? '').toString();
      if (code.startsWith('E_')) return false;
      final inner = payload['data'];
      if (inner is bool) return inner;
      if (inner is num) return inner != 0;
      if (inner is String) {
        final s = inner.trim().toLowerCase();
        if (s == 'false' || s == '0') return false;
        return s.isNotEmpty && s != 'null';
      }
      if (inner is Map || inner is List) return true;
      // 只有业务码且不是错误码：视为成功
      return code.isNotEmpty;
    }
    if (payload is bool) return payload;
    if (payload is num) return payload != 0;
    if (payload is List) return payload.isNotEmpty;
    if (payload is String) {
      final s = payload.trim().toLowerCase();
      if (s == 'false' || s == '0' || s == 'null' || s.isEmpty) return false;
      return true;
    }
    return false;
  }

  // 获取作业项 /tasks/taskCertainPackage/selectAll
  Future<dynamic> getTaskCertainPackage(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/taskCertainPackage/selectAll',
        queryParameters: queryParametrs,
      );
      final rows = parseSelectAllRows(r.data);
      if (rows == null) {
        final dynamic data = r.data is Map ? r.data['data'] : null;
        logger.w('[作业项查看][API] selectAll 未解析到数据，data类型=${data.runtimeType} '
            'data字段=${data is Map ? data.keys.toList() : '-'}');
        return RepairPlan();
      }
      logger.i('[作业项查看][API] selectAll 解析成功 '
          '条数=${rows is List ? rows.length : rows.runtimeType}');
      return rows;
    } catch (e) {
      _handleException(e);
      return RepairPlan();
    }
  }

  /// 线上排查用：返回 selectAll 的完整原始响应（不做解析，便于落盘分析）
  Future<dynamic> getTaskCertainPackageRaw(
      {Map<String, dynamic>? queryParametrs}) async {
    final r = await AppApi.dio.get(
      '/tasks/taskCertainPackage/selectAll',
      queryParameters: queryParametrs,
    );
    return r.data;
  }

  /// 兼容不同环境后端的分页结构：data.data.rows / data.rows / data.records / data（List）
  static dynamic parseSelectAllRows(dynamic responseData) {
    final dynamic data =
        responseData is Map ? responseData['data'] : responseData;
    dynamic rows;
    if (data is Map) {
      final dynamic inner = data['data'];
      if (inner is Map) {
        rows = inner['rows'] ?? inner['records'] ?? inner['list'];
      } else if (inner is List) {
        rows = inner;
      }
      rows ??= data['rows'] ?? data['records'] ?? data['list'];
    } else if (data is List) {
      rows = data;
    }
    return rows;
  }

  // 获取作业包 tasks/taskInstructPackage/selectAll
  Future<dynamic> getInstructPackage(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/taskInstructPackage/selectAll',
        queryParameters: queryParametrs,
      );
      logger.i(r.data['data']);
      return WorkPackageList.fromJson(r.data['data']);
    } catch (e) {
      _handleException(e);
    }
  }

  // tasks/taskInstructPackage/getPersonalPackageList
  Future<dynamic> getPersonalPackageList(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/taskInstructPackage/getPersonalPackageList',
        queryParameters: queryParametrs,
      );
      logger.i(r.data['data']);
      return WorkPackageList.fromJson(r.data['data']);
    } catch (e) {
      _handleException(e);
      return WorkPackageList(data: []);
    }
  }

  Future<dynamic> getRepairPlanByTrainNumber(
      {Map<String, dynamic>? queryParametrs}) async {
    var r = await AppApi.dio.post(
      '/plan/repairPlan/getRepairPlanByTrainNum',
      queryParameters: queryParametrs,
    );
    logger.i(r);
    return r;
  }

  //开工
  Future<BizResult> startWork(
    List<Map<String, dynamic>>? queryParametrs,
  ) {
    return _postBizAction(
      '/tasks/taskInstructPackage/startWork',
      queryParametrs,
      tag: '作业包开工',
    );
  }

  Future<BizResult> startCertainPackageWork(
    Map<String, dynamic>? queryParametrs,
  ) {
    return _postBizAction(
      '/tasks/taskCertainPackage/certainPackageStartWork',
      queryParametrs,
      tag: '作业项开工',
    );
  }

  // ===== 专互检：领取 / 取消领取 / 开工（入参为作业项 code 数组） =====

  Future<BizResult> claimMutualInspection(List<String> codes) {
    return _postBizAction(
      '/tasks/taskCertainPackage/claimMutualInspection',
      codes,
      tag: '互检领取',
    );
  }

  Future<BizResult> claimSpecialInspection(List<String> codes) {
    return _postBizAction(
      '/tasks/taskCertainPackage/claimSpecialInspection',
      codes,
      tag: '专检领取',
    );
  }

  Future<BizResult> cancelMutualInspectionClaim(List<String> codes) {
    return _postBizAction(
      '/tasks/taskCertainPackage/cancelMutualInspectionClaim',
      codes,
      tag: '互检取消领取',
    );
  }

  Future<BizResult> cancelSpecialInspectionClaim(List<String> codes) {
    return _postBizAction(
      '/tasks/taskCertainPackage/cancelSpecialInspectionClaim',
      codes,
      tag: '专检取消领取',
    );
  }

  Future<BizResult> mutualInspectionStartWork(List<String> codes) {
    return _postBizAction(
      '/tasks/taskCertainPackage/mutualInspectionStartWork',
      codes,
      tag: '互检开工',
    );
  }

  Future<BizResult> specialInspectionStartWork(List<String> codes) {
    return _postBizAction(
      '/tasks/taskCertainPackage/specialInspectionStartWork',
      codes,
      tag: '专检开工',
    );
  }

  // 查看故障视频及图片 /fileserver/jt28File/getByGroupId
  Future<dynamic> getFaultVideoAndImage(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/fileserver/jt28File/getByGroupId',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  //开工测试
  void startWork2(
    List<Map<String, dynamic>>? queryParametrs,
  ) async {
    try {
      var r = await AppApi.dio.post(
        '/tasks/taskInstructPackage/startWork',
        data: queryParametrs,
      );
      logger.i(r.data['data']);
    } catch (e) {
      _handleException(e);
    }
  }

  // 获取动力类型-车型树
  Future<dynamic> getDynamicAndJcType() async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/jcDynamicType/getDynamicAndJcType',
      );
      // log("getDynamicAndJcType${r.data}");
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // 获取修制-修程
  Future<dynamic> getSysAndProc({Map<String, dynamic>? queryParameters}) async {
    try {
      var r = await AppApi.dio.get('/subparts/repairSys/getSysAndProc',
          queryParameters: queryParameters);
      // log("getSysAndProc${r.data}");
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // /dispatch/trainEntry/getJT9 post
  Future<dynamic> getJT9({Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.post(
        '/dispatch/trainEntry/getJT9',
        data: queryParametrs,
      );
      logger.i({
        'api': '/dispatch/trainEntry/getJT9',
        'method': r.requestOptions.method,
        'url': r.requestOptions.uri.toString(),
        'request': queryParametrs,
        'statusCode': r.statusCode,
        'response': r.data,
      });
      final data = r.data is Map ? r.data as Map : <String, dynamic>{};
      final outer = data['data'];
      if (outer is Map && outer.containsKey('data')) {
        return outer['data'];
      }
      return outer;
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // 机统28查询 tasks/locomotiveMaintenanceLogDO/selectAll
  Future<dynamic> getJt28SelectAll({
    Map<String, dynamic>? queryParametrs,
  }) async {
    try {
      logger.i('[修程通知单JT28] 请求开始 query=$queryParametrs');
      _logLargeTagged('[修程通知单JT28][QUERY]', queryParametrs ?? {});
      var r = await AppApi.dio.get(
        '/tasks/locomotiveMaintenanceLogDO/selectAll',
        queryParameters: queryParametrs,
      );
      final data = r.data is Map ? r.data as Map : <String, dynamic>{};
      final outer = data['data'];
      final inner = outer is Map ? outer['data'] : null;
      final rows = inner is Map ? inner['rows'] : null;
      final rowsCount = rows is List
          ? rows.length
          : (inner is List ? inner.length : (outer is List ? outer.length : 0));
      logger.i(
        '[修程通知单JT28] 请求完成 status=${r.statusCode} rows=$rowsCount url=${r.requestOptions.uri}',
      );
      _logLargeTagged('[修程通知单JT28][RAW_RESPONSE]', r.data);
      logger.i({
        'api': '/tasks/locomotiveMaintenanceLogDO/selectAll',
        'method': r.requestOptions.method,
        'url': r.requestOptions.uri.toString(),
        'request': queryParametrs,
        'statusCode': r.statusCode,
        'response': r.data,
      });
      if (outer is Map && outer.containsKey('data')) {
        return outer['data'];
      }
      return outer;
    } catch (e) {
      logger.e('[修程通知单JT28] 请求失败 error=$e');
      _handleException(e);
      return null;
    }
  }

  Future<dynamic> getJtTypeSelectAll(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/jtType/selectAll',
        queryParameters: queryParametrs,
      );
      final data = r.data is Map ? r.data as Map : <String, dynamic>{};
      final outer = data['data'];
      if (outer is Map && outer.containsKey('data')) {
        final inner = outer['data'];
        if (inner is Map && inner.containsKey('rows')) {
          final rows = inner['rows'];
          if (rows is List) {
            return rows
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
        }
        return inner;
      }
      return outer;
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  Future<dynamic> uploadMasFile({required List<File> uploadFileList}) async {
    try {
      final files = <MultipartFile>[];
      for (final f in uploadFileList) {
        files.add(await MultipartFile.fromFile(f.path));
      }
      final formData = FormData.fromMap({
        'uploadFileList': files,
      });
      final r = await AppApi.dio.post(
        '/fileserver/masFile/uploadFile',
        data: formData,
        options: Options(contentType: 'multipart/form-data'),
      );
      return r.data;
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  Future<dynamic> saveMasSaleInformationAll(
      {required List<dynamic> data}) async {
    try {
      final r = await AppApi.dio.post(
        '/dispatch/masSaleInformation/saveAll',
        data: data,
        options: Options(contentType: Headers.jsonContentType),
      );
      return r.data;
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> uploadViolationFiles({
    required List<File> files,
  }) async {
    try {
      final multipartFiles = <MultipartFile>[];
      for (final f in files) {
        multipartFiles.add(await MultipartFile.fromFile(f.path));
      }
      final formData = FormData.fromMap({
        'file': multipartFiles,
      });
      final r = await AppApi.dio.post(
        '/file/upload',
        data: formData,
        options: Options(
          contentType: 'multipart/form-data',
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 90),
        ),
      );
      final body = r.data;
      final data = body is Map ? body['data'] : null;
      final list = <Map<String, dynamic>>[];
      if (data is List) {
        for (final e in data) {
          if (e is Map) list.add(Map<String, dynamic>.from(e));
        }
      } else if (data is Map) {
        list.add(Map<String, dynamic>.from(data));
      }
      return list;
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  String buildAttachmentString(List<Map<String, dynamic>> uploaded) {
    final list = <Map<String, dynamic>>[];
    for (final e in uploaded) {
      final name = (e['fileName'] ?? e['name'] ?? '').toString();
      final url = (e['url'] ?? '').toString();
      final fileId = (e['fileId'] ?? e['id'] ?? '').toString();
      list.add({'name': name, 'url': url, 'fileId': fileId});
    }
    return jsonEncode(list);
  }

  Future<List<Map<String, dynamic>>> getAssemblyPendingDepartureTrainList({
    Map<String, dynamic>? queryParameters,
  }) async {
    return getReadyToLeaveTrainList(queryParameters: queryParameters);
  }

  Future<List<Map<String, dynamic>>> getReadyToLeaveTrainList({
    Map<String, dynamic>? queryParameters,
  }) async {
    try {
      logger.i({
        'api': '/dispatch/trainEntry/getReadyToLeaveTrainList',
        'query': queryParameters ?? {},
      });
      final r = await AppApi.dio.get(
        '/dispatch/trainEntry/getReadyToLeaveTrainList',
        queryParameters: queryParameters,
      );
      final body = r.data;
      logger.i({
        'api': '/dispatch/trainEntry/getReadyToLeaveTrainList',
        'response': body,
      });
      dynamic rows;
      if (body is Map) {
        final data = body['data'];
        final inner = data is Map ? data['data'] : null;
        if (inner is Map && inner['rows'] is List) {
          rows = inner['rows'];
        } else if (inner is List) {
          rows = inner;
        } else if (data is Map && data['rows'] is List) {
          rows = data['rows'];
        } else if (data is List) {
          rows = data;
        }
      } else if (body is List) {
        rows = body;
      }
      final list = rows is List ? rows : const <dynamic>[];
      final mapped = list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final seen = <String>{};
      final filtered = <Map<String, dynamic>>[];
      for (final m in mapped) {
        final trainEntryCode =
            (m['trainEntryCode'] ?? m['code'] ?? m['id'] ?? '')
                .toString()
                .trim();
        if (trainEntryCode.isEmpty || trainEntryCode == 'null') continue;

        final trainNum =
            (m['trainNum'] ?? m['trainNo'] ?? m['trainNumber'] ?? '')
                .toString()
                .trim();
        if (trainNum.isEmpty || trainNum == 'null') continue;

        final ends = (m['ends'] ?? '').toString().trim();
        final bindingKey = '$trainNum|$ends';
        if (seen.contains(bindingKey)) continue;

        final leaveTime = (m['leavePlatformTime'] ??
                m['leaveDeptTime'] ??
                m['leaveTime'] ??
                '')
            .toString()
            .trim();
        if (leaveTime.isNotEmpty && leaveTime != 'null') continue;

        seen.add(bindingKey);
        filtered.add(m);
      }
      logger.i({
        'api': '/dispatch/trainEntry/getReadyToLeaveTrainList',
        'rawCount': mapped.length,
        'filteredCount': filtered.length,
      });
      return filtered;
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  Future<Map<String, dynamic>?> saveTrainDepartureConfirm({
    required Map<String, dynamic> data,
  }) async {
    final trainEntryCode =
        (data['trainEntryCode'] ?? data['code'] ?? '').toString().trim();
    final repairEndTime = (data['repairEndTime'] ?? '').toString().trim();
    return simulateCompleteTrainEntry(
      trainEntryCode: trainEntryCode,
      repairEndTime: repairEndTime,
    );
  }

  Future<Map<String, dynamic>?> simulateCompleteTrainEntry({
    required String trainEntryCode,
    required String repairEndTime,
  }) async {
    try {
      logger.i({
        'api': '/dispatch/trainEntry/simulateCompleteTrainEntry',
        'trainEntryCode': trainEntryCode,
        'repairEndTime': repairEndTime,
      });
      final r = await AppApi.dio2.get(
        '/dispatch/trainEntry/simulateCompleteTrainEntry',
        queryParameters: {
          'trainEntryCode': trainEntryCode,
          'repairEndTime': repairEndTime,
        },
        options: Options(
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 45),
        ),
      );
      final body = r.data;
      logger.i({
        'api': '/dispatch/trainEntry/simulateCompleteTrainEntry',
        'response': body,
      });
      if (body is Map) {
        return Map<String, dynamic>.from(body);
      }
      return {'data': body};
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  Future<Map<String, dynamic>?> uploadTrainLeavePlatformFile({
    required String trainEntryCode,
    required List<File> uploadFileList,
  }) async {
    try {
      logger.i({
        'api': '/fileserver/trainLeavePlatformFile/uploadFile',
        'trainEntryCode': trainEntryCode,
        'fileCount': uploadFileList.length,
      });
      final files = <MultipartFile>[];
      for (final f in uploadFileList) {
        files.add(await MultipartFile.fromFile(f.path));
      }
      final formData = FormData.fromMap({
        'uploadFileList': files,
      });
      final r = await AppApi.dio.post(
        '/fileserver/trainLeavePlatformFile/uploadFile',
        queryParameters: {
          'trainEntryCode': trainEntryCode,
        },
        data: formData,
        options: Options(
          contentType: 'multipart/form-data',
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 90),
        ),
      );
      final body = r.data;
      logger.i({
        'api': '/fileserver/trainLeavePlatformFile/uploadFile',
        'response': body,
      });
      if (body is Map) {
        return Map<String, dynamic>.from(body);
      }
      return {'data': body};
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // 获取工序节点
  Future<List<Map<String, dynamic>>> getRepairMainNode({
    Map<String, dynamic>? queryParameters,
  }) async {
    try {
      var r = await AppApi.dio.get('/subparts/repairMainNode/selectAll',
          queryParameters: queryParameters);
      logger.i(r.data['data']);
      // 确保返回的数据格式正确
      List<dynamic> rows = r.data['data']['data']['rows'];
      return rows.map((item) => item as Map<String, dynamic>).toList();
    } catch (e) {
      _handleException(e);
      return [];
    }
  }

  //获取第二工位作业包
  Future<SecondPackage> getSecondWorkPackage(
      {Map<String, dynamic>? queryParametrs}) async {
    // try {
    var r = await AppApi.dio.get(
      '/tasks/taskSecondPackage/selectAll',
      queryParameters: queryParametrs,
    );
    logger.i((r.data['data'])['data']);
    return SecondPackage.fromJson((r.data['data'])['data']);
    // } catch (e) {
    //   _handleException(e);
    //   return SecondPackage();
    // }
  }

  // 获取用户列表
  Future<UserList> getUserList(List<int> queryParametrs) async {
    // try {
    var r = await AppApi.dio2.post(
      '/jcjxsystem/sysUser/getUserListByUserIdList',
      data: queryParametrs,
    );
    logger.i(r.data['data']);
    return UserList.fromJson(r.data['data']);
    // } catch (e) {
    //   _handleException(e);
    //   return UserList(data: []);
    // }
  }

  //保存team
  void saveTeam(List<Map<String, dynamic>> queryParametrs) async {
    try {
      var r = await AppApi.dio2.post(
        '/tasks/deptSchedule/save',
        data: queryParametrs,
      );
      logger.i(r.data['data']);
    } catch (e) {
      _handleException(e);
    }
  }

  //保存施修人
  void saveAssociated(List<Map<String, dynamic>> queryParametrs) async {
    try {
      var r = await AppApi.dio2.post(
        '/subparts/workInstructPackageUser/saveOrUpdate',
        data: queryParametrs,
      );
      logger.i(r.data['data']);
    } catch (e) {
      _handleException(e);
    }
  }

  //获取配属段信息
  Future<dynamic> getAssociatedSegment(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      Map<String, dynamic> queryParametrs = {'pageNum': 0, 'pageSize': 0};
      var r = await AppApi.dio.get(
        '/dispatch/jcAssignSegment/selectAll',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  // 查询检修调令 /dispatch/trainRepairDynamics/selectAll 检修详情查询内容
  Future<dynamic> getTrainRepairDynamics(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainRepairDynamics/selectAll',
        queryParameters: queryParametrs,
      );
      logger.i(((r.data['data'])['data'])['rows']);
      return ((r.data['data'])['data'])['rows'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  //保存机车入段信息
  Future<Map<String, dynamic>> trainEntrySave(
      Map<String, dynamic> queryParameters) async {
    try {
      var r = await AppApi.dio2.post(
        '/dispatch/trainEntry/save',
        data: queryParameters,
      );
      final body = r.data;
      if (body is Map) {
        final inner = body['data'];
        if (inner is Map && inner['code'] != null) {
          final data = Map<String, dynamic>.from(inner);
          logger.i(data);
          return data;
        }
        if (body['code'] != null || body['message'] != null) {
          final data = Map<String, dynamic>.from(body);
          logger.i(data);
          return data;
        }
        logger.i(body);
      } else {
        logger.i(body);
      }
      return {};
    } catch (e) {
      _handleException(e);
      return {};
    }
  }

  Future<dynamic> getDeptByParentIdList(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      logger.i(queryParametrs);
      var r = await AppApi.dio.get(
        '/jcjxsystem/dept/getDeptByParentIdList',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
      return null;
    }
  }

  Future<dynamic> getDeptTreeByParentIdList(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/jcjxsystem/dept/getDeptTreeByParentIdList',
        queryParameters: queryParametrs,
      );
      final data = r.data is Map ? r.data as Map : <String, dynamic>{};
      final outer = data['data'];
      final inner = outer is Map ? outer['data'] : null;
      logger.i(inner ?? outer);
      return inner ?? outer;
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
      _handleException(e, stackTrace: stackTrace);
      return null;
    }
  }

  //获取dispatch/jcRepairSegment/selectAll
  Future<dynamic> getJcRepairSegment(
      {Map<String, dynamic>? queryParametrs}) async {
    var r = await AppApi.dio.get(
      '/dispatch/jcRepairSegment/selectAll',
      queryParameters: queryParametrs,
    );
    logger.i(r.data['data']);
    return (r.data['data'])['data'];
  }

  //获取dispatch/jcAssignSegment/selectAll
  Future<dynamic> getJcAssignSegment(
      {Map<String, dynamic>? queryParametrs}) async {
    var r = await AppApi.dio.get(
      '/dispatch/jcAssignSegment/selectAll',
      queryParameters: queryParametrs,
    );
    logger.i(r.data['data']);
    return (r.data['data'])['data'];
  }

  //获取subparts/repairTimes/selectAll
  Future<dynamic> getRepairTimesDynamic(
      {Map<String, dynamic>? queryParametrs}) async {
    var r = await AppApi.dio.get(
      '/subparts/repairTimes/selectAll',
      queryParameters: queryParametrs,
    );
    logger.i((r.data['data'])['data']);
    return (r.data['data'])['data'];
  }

  //获取subparts/jcDynamicType/selectAll
  Future<dynamic> getJcDynamicType(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/jcDynamicType/selectAll',
        queryParameters: queryParametrs,
      );
      final data = r.data is Map ? r.data as Map : <String, dynamic>{};
      final outer = data['data'];
      if (outer is Map) {
        final rows = outer['rows'];
        if (rows != null) {
          logger.i(rows);
          return rows;
        }
        final inner = outer['data'];
        logger.i(inner);
        return inner;
      }
      logger.i(outer);
      return outer;
    } catch (e, stackTrace) {
      logger.e(e.toString(), e, stackTrace);
      _handleException(e, stackTrace: stackTrace);
      return null;
    }
  }

  // 获取dispatch/trainEntry/getRepairingTrainEntryByUserId
  Future<dynamic> getRepairingTrainEntryByUserId(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainEntry/getRepairingTrainEntryByUserId',
        queryParameters: queryParametrs,
      );
      // logger.i((r.data["data"])["data"]);
      return (r.data['data'])['data'];
    } catch (e) {
      return [];
    }
  }

  // 获取dispatch/trainEntry/getRepairingTrainEntryByUserId
  Future<List<Map<String, dynamic>>>
      getRepairingTrainEntryByUserIdAndRepairProcCode(
          {Map<String, dynamic>? queryParametrs}) async {
    logger.i('[检修作业机车][QUERY] ${(queryParametrs ?? {}).toString()}');
    final r = await AppApi.dio.get(
      '/dispatch/trainEntry/getRepairingTrainEntryByUserIdAndRepairProcCode',
      queryParameters: queryParametrs,
    );
    final body = r.data;

    // 逐层解包出 List：兼容 data.data / data.rows / data 直接为 List
    // 最多解包 3 层，避免响应结构小差异就整体失败
    dynamic node = body;
    for (var i = 0; i < 3; i++) {
      if (node is List) break;
      if (node is Map) {
        // 外层业务码非 200 视为业务失败，抛出让调用方走错误处理
        if (i == 0 &&
            node['code'] != null &&
            '${node['code']}' != '200' &&
            '${node['code']}' != 'S_F_S000') {
          throw Exception(node['msg'] ?? node['message'] ?? '查询检修作业机车失败');
        }
        if (node['data'] != null) {
          node = node['data'];
        } else if (node['rows'] != null) {
          node = node['rows'];
        } else {
          break;
        }
      } else {
        break;
      }
    }

    if (node is! List) {
      // 响应结构异常，抛出而不是返回空数组（空数组会被误当成“真的没数据”并缓存）
      throw const FormatException('检修作业机车响应结构异常');
    }
    if (kDebugMode && node.isNotEmpty) {
      _logLargeTagged('[检修作业机车][RAW_FIRST_ITEM]',
          node.first is Map ? jsonEncode(node.first) : node.first);
    }
    return node
        .map((e) =>
            e is Map<String, dynamic> ? e : Map<String, dynamic>.from(e as Map))
        .toList();
  }

  // 获取dispatch/trainEntry/getRepairingAllTrainEntryByRepairProcCode
  Future<List> getRepairingAllTrainEntryByRepairProcCode(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      logger.i('[机车派工接口][QUERY] ${(queryParametrs ?? {}).toString()}');
      var r = await AppApi.dio.get(
        '/dispatch/trainEntry/getRepairingAllTrainEntryByRepairProcCode',
        queryParameters: queryParametrs,
      );
      dynamic raw = r.data;
      try {
        raw = (r.data['data'])['data'];
      } catch (_) {}
      if (kDebugMode) {
        _logLargeTagged('[机车派工接口][RAW_RESPONSE]', raw);
      }
      if (raw is List) {
        logger.i('[机车派工接口][RES] len=${raw.length}');
        if (raw.isNotEmpty) {
          logger.i('[机车派工接口][RAW_FIRST_ITEM] ${jsonEncode(raw.first)}');
        }
        return raw;
      }
      logger.i('[机车派工接口][RES] type=${raw.runtimeType}');
      return [];
      // logger.i((r.data["data"])["data"]);
    } catch (e) {
      logger.e(e);
      return [];
    }
  }

  // 获取tasks/taskInstructPackage/getPackageAndInspectionStatistics
  Future<dynamic> getPackageAndInspectionStatistics(
      {Map<String, dynamic>? queryParametrs}) async {
    final user = Global.profile.permissions?.user;
    final name = (user?.nickName ?? user?.userName ?? '').toString().trim();
    if (name == '田凯') {
      return getAllPackageAndInspectionStatistics(
        queryParametrs: queryParametrs,
      );
    }
    try {
      var r = await AppApi.dio.get(
        '/tasks/taskInstructPackage/getPackageAndInspectionStatistics',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      return [];
    }
  }

  Future<dynamic> getAllPackageAndInspectionStatistics(
      {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/tasks/taskInstructPackage/getAllPackageAndInspectionStatistics',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      return [];
    }
  }

  // 获取tasks/locomotiveMaintenanceLogDO/getTaskDistributionStatus
  Future<dynamic> getTaskDistributionStatus(
      {Map<String, dynamic>? queryParametrs}) async {
    final user = Global.profile.permissions?.user;
    final name = (user?.nickName ?? user?.userName ?? '').toString().trim();
    if (name == '田凯') {
      return getAllPackageAndInspectionStatistics(
        queryParametrs: queryParametrs,
      );
    }
    try {
      var r = await AppApi.dio.get(
        '/tasks/locomotiveMaintenanceLogDO/getTaskDistributionStatus',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      return [];
    }
  }

  // 获取dispatch/trainEntry/getRepairingTrainEntryByUserIdAndRepairProcCode
  Future<dynamic>
      getRepairingTrainEntryByUserIdAndRepairProcCodeAndRepairSegment(
          {Map<String, dynamic>? queryParametrs}) async {
    try {
      var r = await AppApi.dio.get(
        '/dispatch/trainEntry/getRepairingTrainEntryByUserIdAndRepairProcCodeAndRepairSegment',
        queryParameters: queryParametrs,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      return [];
    }
  }

  //获取subparts/jcType/selectAll
  Future<dynamic> getJcTypeInfo({Map<String, dynamic>? queryParametrs}) async {
    var r = await AppApi.dio.get(
      '/subparts/jcType/selectAll',
      queryParameters: queryParametrs,
    );
    logger.i(r.data['data']);
    return (r.data['data'])['data'];
  }

  //获取subparts/stopPosition/selectAll
  Future<dynamic> getStopPosition(
      {Map<String, dynamic>? queryParametrs}) async {
    var r = await AppApi.dio.get(
      '/subparts/stopPosition/selectAll',
      queryParameters: queryParametrs,
    );
    logger.i((r.data['data'])['data']);
    return (r.data['data'])['data'];
  }

  //获取subparts/repairSys/selectAll
  Future<dynamic> getRepairSys({Map<String, dynamic>? queryParametrs}) async {
    var r = await AppApi.dio.get(
      '/subparts/repairSys/selectAll',
      queryParameters: queryParametrs,
    );
    logger.i((r.data['data'])['data']);
    return (r.data['data'])['data'];
  }

  //获取subparts/repairProc/selectAll
  Future<dynamic> getRepairProcMap(
      {Map<String, dynamic>? queryParametrs}) async {
    var r = await AppApi.dio.get(
      '/subparts/repairProc/selectAll',
      queryParameters: queryParametrs,
    );
    logger.i((r.data['data'])['data']);
    return (r.data['data'])['data'];
  }

  Future<dynamic> getDictCode(Map<String, dynamic>? queryParameters) async {
    // try {
    var r = await AppApi.dio.get(
      '/system/dict/data/list',
      queryParameters: queryParameters,
    );
    logger.i(r.data);
    return r.data;
    // } catch (e) {
    //   _handleException(e);
    //   return null;
    // }
  }

  //根据riskLevel查询post
  Future<dynamic> getPostByRiskLevel(
      Map<String, dynamic> queryParameters) async {
    try {
      var r = await AppApi.dio.get(
        '/subparts/riskLevelPost/selectAll',
        queryParameters: queryParameters,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  //getUserListByPostIdList 获取对应的用户信息
  Future<dynamic> getUserListByPostIdList(List<int> postIdList) async {
    try {
      var r = await AppApi.dio2.post(
        '/jcjxsystem/sysPost/getUserListByPostIdList',
        data: postIdList,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      _handleException(e);
      return null;
    }
  }

  //jcjxsystem/dept/getDeptByIdList
  Future<dynamic> getDeptByDeptIdList(
      Map<String, dynamic> queryParameters) async {
    try {
      var r = await AppApi.dio.get(
        '/jcjxsystem/dept/getDeptByIdList',
        queryParameters: queryParameters,
      );
      logger.i((r.data['data'])['data']);
      return (r.data['data'])['data'];
    } catch (e) {
      logger.e(e);
      return null;
    }
  }

  // ===== 机车入段质量信息通知单 technicalNotice (shuntingType=24) =====

  /// 明细/下发前查询
  /// GET /subparts/technicalNotice/selectAll?trainEntryCode=xxx
  Future<dynamic> getTechNoticeByTrainEntryCode(
      {required String trainEntryCode}) async {
    try {
      final r = await AppApi.dio.get(
        '/subparts/technicalNotice/selectAll',
        queryParameters: {'trainEntryCode': trainEntryCode},
      );
      final data = (r.data['data'])['data'];
      _logLargeTagged('[TechNotice selectAll]', data);
      return data;
    } catch (e) {
      logger.e('TechNotice selectAll 失败: $e');
      return null;
    }
  }

  /// 通过通知单编码查询（消息中心进入）
  /// GET /subparts/technicalNotice/selectAll?code=xxx
  Future<dynamic> getTechNoticeByCode({required String code}) async {
    try {
      final r = await AppApi.dio.get(
        '/subparts/technicalNotice/selectAll',
        queryParameters: {'code': code},
      );
      final data = (r.data['data'])['data'];
      _logLargeTagged('[TechNotice selectAll by code]', data);
      return data;
    } catch (e) {
      logger.e('TechNotice selectAll by code 失败: $e');
      return null;
    }
  }

  /// 下发（走检修进度入口，只发调令列表）
  /// POST /subparts/technicalNotice/saveShuntingNoticeList
  /// 后端期望直接接收 ArrayList<ShuntingNotice> 作为 body，不能包在 Map 里
  Future<dynamic> saveTechNoticeShuntingList({
    required List<Map<String, dynamic>> shuntingNoticeList,
  }) async {
    try {
      _logLargeTagged('[TechNotice saveShuntingNoticeList 请求体]', shuntingNoticeList);
      final r = await AppApi.dio.post(
        '/subparts/technicalNotice/saveShuntingNoticeList',
        data: shuntingNoticeList,
      );
      _logLargeTagged('[TechNotice saveShuntingNoticeList]', r.data);
      return r.data;
    } catch (e) {
      logger.e('TechNotice saveShuntingNoticeList 失败: $e');
      return null;
    }
  }

  /// 保存编辑+下发（写分配+签发+置已下发）
  /// POST /subparts/technicalNotice/updateShuntingNoticeListAndJt28
  Future<dynamic> updateTechNoticeAndJt28({
    required List<Map<String, dynamic>> shuntingNoticeList,
    required List<Map<String, dynamic>> locomotiveMaintenanceLogDOList,
    int issued = 1,
  }) async {
    try {
      final r = await AppApi.dio.post(
        '/subparts/technicalNotice/updateShuntingNoticeListAndJt28',
        data: {
          'shuntingNoticeList': shuntingNoticeList,
          'locomotiveMaintenanceLogDOList': locomotiveMaintenanceLogDOList,
          'issued': issued,
        },
      );
      _logLargeTagged('[TechNotice updateShuntingNoticeListAndJt28]', r.data);
      return r.data;
    } catch (e) {
      logger.e('TechNotice update 失败: $e');
      return null;
    }
  }

  /// 签收组查询（类型=24）
  /// GET /dispatch/shuntingRole/selectAll?shuntingType=24
  /// 复用已有的 getShuntingRoleList

  /// 签收组下拉
  Future<dynamic> getShuntingGroupForTechNotice() async {
    try {
      final r = await AppApi.dio.get(
        '/dispatch/shuntingReceiveGroup/selectAll',
        queryParameters: {'shuntingType': 24, 'pageNum': 0, 'pageSize': 0},
      );
      // 和 getShuntingReceiveGroup 一样拆三层 data 再找 rows
      final outer = r.data;
      final d1 = outer is Map ? outer['data'] : null;
      final d2 = d1 is Map ? d1['data'] : null;
      final d3 = d2 is Map ? d2['data'] : null;
      List rows = [];
      if (d3 is Map && d3['rows'] is List) {
        rows = d3['rows'];
      } else if (d2 is Map && d2['rows'] is List) {
        rows = d2['rows'];
      } else if (d1 is Map && d1['rows'] is List) {
        rows = d1['rows'];
      } else if (outer is Map && outer['rows'] is List) {
        rows = outer['rows'];
      }
      _logLargeTagged('[TechNotice shuntingReceiveGroup rows]', rows);
      return rows;
    } catch (e) {
      logger.e('TechNotice shuntingReceiveGroup 失败: $e');
      return [];
    }
  }

  // ========== Jt28 实际派工缺失接口 ==========

  // 后端响应双层嵌套：{code, data:{code, data:{真正数据}}}
  // 循环解包 data，直到不再是带 data 字段的 Map（对齐 Web 端 request.js 响应拦截器）
  dynamic _unwrapData(dynamic v) {
    while (v is Map && v.containsKey('data') && v['data'] != null) {
      v = v['data'];
    }
    return v;
  }

  // 角色列表 GET /jcjxsystem/role/selectAll
  Future<dynamic> listAllRole({Map<String, dynamic>? queryParametrs}) async {
    try {
      final params = queryParametrs ?? {'pageNum': 0, 'pageSize': 0};
      logger.i('[EditNotice] GET /jcjxsystem/role/selectAll  query=$params');
      final r = await AppApi.dio.get(
        '/jcjxsystem/role/selectAll',
        queryParameters: params,
      );
      final outer = r.data;
      // 循环解包外层 data 嵌套，拿到真正的业务数据
      final inner = _unwrapData(outer is Map ? outer['data'] : outer);
      logger.i('[EditNotice] listAllRole 解包后类型=${inner.runtimeType} '
          'keys=${inner is Map ? inner.keys.toList() : (inner is List ? 'len=${inner.length}' : '')}');
      if (inner is Map && inner['rows'] is List) return inner['rows'];
      if (inner is List) return inner;
      if (inner is Map) {
        // 兜底：Map 但没 rows，取第一个 List 类型的 value
        for (final v in inner.values) {
          if (v is List) return v;
        }
      }
      return [];
    } catch (e) {
      logger.e('listAllRole 失败: $e');
      return [];
    }
  }

  // 按角色取人 POST /jcjxsystem/sysUser/getUserListByRoleIdList
  // deptId: 可选，传机统28行的责任车间 id，让后端只返回该车间范围内的人
  Future<Map<String, dynamic>> getUserListByRoleIdList(
    List<dynamic> roleIds, {
    int? deptId,
  }) async {
    try {
      logger.i('[EditNotice] POST /jcjxsystem/sysUser/getUserListByRoleIdList  '
          'body=$roleIds (runtimeType=${roleIds.runtimeType}) deptId=$deptId');
      final r = await AppApi.dio.post(
        '/jcjxsystem/sysUser/getUserListByRoleIdList',
        data: roleIds,
        queryParameters: deptId != null ? {'deptId': deptId} : null,
        options: Options(contentType: Headers.jsonContentType),
      );
      logger.i('[EditNotice] getUserListByRoleIdList 请求信息: '
          'uri=${r.requestOptions.uri} '
          'method=${r.requestOptions.method} '
          'contentType=${r.requestOptions.contentType} '
          'sentData=${r.requestOptions.data}');
      final outer = r.data;
      // 打印完整响应体
      try {
        logger.i('[EditNotice] getUserListByRoleIdList 完整响应:\n'
            '${const JsonEncoder.withIndent('  ').convert(outer)}');
      } catch (_) {
        logger.i('[EditNotice] getUserListByRoleIdList outer=$outer');
      }
      logger.i('[EditNotice] getUserListByRoleIdList 原始outer '
          'keys=${outer is Map ? outer.keys.toList() : outer.runtimeType}');
      // 循环解包外层 data 嵌套，拿到真正的业务数据
      // 后端可能多层嵌套：{code,data:{code,data:{rows:{484:[...]}}}}
      dynamic realData = outer;
      int step = 0;
      while (realData is Map && realData.containsKey('data') && realData['data'] != null) {
        step++;
        realData = realData['data'];
        logger.i('[EditNotice]   解包第$step层后 keys=${(realData as Map).keys.toList()}');
      }
      // 再取 rows（结构可能是 {rows:{484:[...]}} 或直接 {484:[...]}）
      if (realData is Map && realData['rows'] != null) {
        realData = realData['rows'];
        logger.i('[EditNotice]   取rows后 keys=${realData is Map ? realData.keys.toList() : realData.runtimeType}');
      }
      logger.i('[EditNotice] getUserListByRoleIdList 最终类型=${realData.runtimeType} '
          'keys=${realData is Map ? realData.keys.toList() : ''}');
      if (realData is Map) return Map<String, dynamic>.from(realData);
      return {};
    } catch (e) {
      logger.e('getUserListByRoleIdList 失败: $e');
      return {};
    }
  }

  // 施修人模板 GET /tasks/jt28PreDispatchTemplate/selectAll
  Future<dynamic> selectPreDispatchTemplate({Map<String, dynamic>? queryParametrs}) async {
    try {
      final r = await AppApi.dio.get(
        '/tasks/jt28PreDispatchTemplate/selectAll',
        queryParameters: queryParametrs,
      );
      // 响应可能多层 data 嵌套：{code, data:{code, data:{total, rows}}}
      final inner = _unwrapData(r.data);
      logger.i('[EditNotice] selectPreDispatchTemplate 解包后 keys='
          '${inner is Map ? inner.keys.toList() : inner.runtimeType}');
      if (inner is Map && inner['rows'] is List) return inner['rows'];
      if (inner is List) return inner;
      return [];
    } catch (e) {
      logger.e('selectPreDispatchTemplate 失败: $e');
      return [];
    }
  }

  // 批量更新派工 POST /tasks/locomotiveMaintenanceLogDO/updateBatch
  Future<dynamic> updateBatchJt28(List<dynamic> list) async {
    try {
      final r = await AppApi.dio.post(
        '/tasks/locomotiveMaintenanceLogDO/updateBatch',
        data: list,
      );
      final outer = r.data;
      if (outer is Map && outer['data'] != null) return outer['data'];
      return outer;
    } catch (e) {
      logger.e('updateBatchJt28 失败: $e');
      return null;
    }
  }

  // ===== 轮径修改回执 wheelModifyReceipt =====

  /// 轮径修改回执分页列表
  /// GET /dispatch/wheelModifyReceipt/selectAll
  /// 返回 {total, rows}。query 参数：pageNum/pageSize/missionNo/wheelModifyEncode/
  /// trainName/ends(A|B)/hasRemark(bool)/startTime/endTime(yyyy-MM-dd)。
  /// 禁止调用 POST /dispatch/wheelModifyReceipt/receive（对方免登录回调，响应契约不同）。
  Future<dynamic> getWheelModifyReceiptList({
    Map<String, dynamic>? queryParametrs,
  }) async {
    const path = '/dispatch/wheelModifyReceipt/selectAll';
    final sw = Stopwatch()..start();
    try {
      logger.i('[轮径回执列表][REQ] path=$path params=${_jsonText(queryParametrs)}');
      final r = await AppApi.dio.get(path, queryParameters: queryParametrs);
      sw.stop();
      logger.i('[轮径回执列表][RESP] ${sw.elapsedMilliseconds}ms '
          'status=${r.statusCode}');
      _logLargeTagged('[轮径回执列表][RAW]', r.data);
      // 兼容网关双层 data 包装：{code,data:{code,data:{total,rows}}} 或 {code,data:{total,rows}}
      final inner = _unwrapData(r.data is Map ? r.data['data'] : r.data);
      final total = inner is Map ? inner['total'] : 0;
      final rows = (inner is Map && inner['rows'] is List)
          ? inner['rows']
          : const [];
      logger.i('[轮径回执列表][PARSED] total=$total '
          'count=${rows is List ? rows.length : 0}');
      return {'total': total ?? 0, 'rows': rows};
    } catch (e, stackTrace) {
      sw.stop();
      _handleException(e, stackTrace: stackTrace);
      return {'total': 0, 'rows': const []};
    }
  }

  /// 轮径修改通知单详情（含 receipts 回执数组）——二期「跳通知单详情」用，一期预留
  /// GET /dispatch/wheelModifyShunting/selectOne?id={通知单主键}
  Future<dynamic> getWheelModifyShuntingDetail(String id) async {
    const path = '/dispatch/wheelModifyShunting/selectOne';
    final sw = Stopwatch()..start();
    try {
      logger.i('[轮径通知单详情][REQ] path=$path id=$id');
      final r =
          await AppApi.dio.get(path, queryParameters: {'id': id});
      sw.stop();
      logger.i('[轮径通知单详情][RESP] ${sw.elapsedMilliseconds}ms '
          'status=${r.statusCode}');
      _logLargeTagged('[轮径通知单详情][RAW]', r.data);
      return _unwrapData(r.data is Map ? r.data['data'] : r.data);
    } catch (e, stackTrace) {
      sw.stop();
      _handleException(e, stackTrace: stackTrace);
      return null;
    }
  }
}
