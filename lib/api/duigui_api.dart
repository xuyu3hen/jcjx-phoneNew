import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../index.dart';

/// 对规业务异常：后端校验文案需要原样透出到页面
class DgBizException implements Exception {
  DgBizException(this.message, {this.code});

  final String message;
  final int? code;

  @override
  String toString() => message;
}

/// 对规管理系统手持端接口封装
///
/// 公共前缀：`/duigui/duiguiApp`（release 环境由 AppApi 拦截器再补 `/jcjx-prod-api`）
/// 响应经过全局 ResponseAdvice，可能是单层或双层 `{code,message,data}`，统一用 [_deepData] 解包。
class DuiguiApi extends AppApi {
  static const String _prefix = '/duigui/duiguiApp';

  final _logger = AppLogger.logger;

  void _logLargeTagged(String tag, dynamic value) {
    String text;
    try {
      if (value is String) {
        text = value;
      } else {
        text = const JsonEncoder.withIndent('  ').convert(value);
      }
    } catch (_) {
      text = value?.toString() ?? 'null';
    }
    debugPrintSynchronously('$tag ===== BEGIN =====');
    const chunkSize = 700;
    final lines = const LineSplitter().convert(text);
    for (final line in lines) {
      if (line.isEmpty) {
        debugPrintSynchronously(tag);
        continue;
      }
      for (var i = 0; i < line.length; i += chunkSize) {
        final end = (i + chunkSize < line.length) ? i + chunkSize : line.length;
        final prefix = i == 0 ? '$tag ' : '$tag > ';
        debugPrintSynchronously('$prefix${line.substring(i, end)}');
      }
    }
    debugPrintSynchronously('$tag ===== END =====');
  }

  /// 逐层解包，兼容全局 ResponseAdvice 的两层包装
  dynamic _deepData(dynamic body) {
    var v = body;
    for (var i = 0; i < 3; i++) {
      if (v is! Map) return v;
      final code = int.tryParse('${v['code'] ?? 200}') ?? 200;
      if (code != 200 && code != 0) {
        throw DgBizException(
          '${v['msg'] ?? v['message'] ?? '操作失败'}',
          code: code,
        );
      }
      if (!v.containsKey('data')) return v;
      v = v['data'];
    }
    return v;
  }

  List<Map<String, dynamic>> _asMapList(dynamic data) {
    if (data is List) {
      return data
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (data is Map) {
      for (final key in const ['rows', 'list', 'records', 'data']) {
        final v = data[key];
        if (v is List) {
          return v
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
    }
    return const [];
  }

  Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    return <String, dynamic>{};
  }

  Future<dynamic> _get(String path, {Map<String, dynamic>? query}) async {
    try {
      final r = await AppApi.dio.get('$_prefix$path', queryParameters: query);
      _logLargeTagged('[对规][$path][resp]', r.data);
      return _deepData(r.data);
    } on DgBizException {
      rethrow;
    } catch (e) {
      _logger.e('[对规][$path] $e');
      rethrow;
    }
  }

  Future<dynamic> _post(
    String path, {
    dynamic data,
    Map<String, dynamic>? query,
  }) async {
    try {
      _logLargeTagged('[对规][$path][req]', {'query': query, 'body': data});
      final r = await AppApi.dio.post(
        '$_prefix$path',
        data: data,
        queryParameters: query,
        // List<String> 无法被 Dio 推断 content-type，显式按 JSON 发送
        options: Options(contentType: Headers.jsonContentType),
      );
      _logLargeTagged('[对规][$path][resp]', r.data);
      return _deepData(r.data);
    } on DgBizException {
      rethrow;
    } catch (e) {
      _logger.e('[对规][$path] $e');
      rethrow;
    }
  }

  // ========================= 任务（检查人） =========================

  /// 我的任务列表（只读，不再自动回写接收状态）
  Future<List<Map<String, dynamic>>> taskList({String? status}) async {
    final data = await _get('/task/list', query: {
      if (status != null && status.isNotEmpty) 'status': status,
    });
    return _asMapList(data);
  }

  /// 显式接收任务
  Future<Map<String, dynamic>> taskReceive(String planId) async {
    return _asMap(await _post('/task/receive', query: {'planId': planId}));
  }

  /// 计划概览
  Future<Map<String, dynamic>> taskOverview(String planId) async {
    return _asMap(await _get('/task/overview', query: {'planId': planId}));
  }

  /// 项点/工艺内容清单
  Future<List<Map<String, dynamic>>> taskItems({
    required String planId,
    String? status,
  }) async {
    final data = await _get('/task/items', query: {
      'planId': planId,
      if (status != null && status.isNotEmpty) 'status': status,
    });
    return _asMapList(data);
  }

  /// 项点详情（含 craftItemList、problems）
  Future<Map<String, dynamic>> taskItem(String planItemId) async {
    return _asMap(await _get('/task/item', query: {'planItemId': planItemId}));
  }

  /// 我的工艺目录进度（工艺写实）
  Future<List<Map<String, dynamic>>> taskCraftList(String planId) async {
    return _asMapList(await _get('/task/craftList', query: {'planId': planId}));
  }

  /// 完成我的检查
  Future<Map<String, dynamic>> taskComplete(String planId) async {
    return _asMap(await _post('/task/complete', query: {'planId': planId}));
  }

  // ========================= 派工 =========================

  Future<List<Map<String, dynamic>>> assignProgress(String planId) async {
    return _asMapList(await _get('/assign/progress', query: {'planId': planId}));
  }

  Future<List<Map<String, dynamic>>> assignCraftList(String planId) async {
    return _asMapList(
      await _get('/assign/craftList', query: {'planId': planId}),
    );
  }

  Future<Map<String, dynamic>> assignCraftSave({
    required String planId,
    required List<Map<String, dynamic>> assigns,
  }) async {
    return _asMap(await _post('/assign/craftSave', data: {
      'planId': planId,
      'assigns': assigns,
    }));
  }

  Future<Map<String, dynamic>> assignSave({
    required String planId,
    required List<Map<String, dynamic>> assigns,
  }) async {
    return _asMap(await _post('/assign/save', data: {
      'planId': planId,
      'assigns': assigns,
    }));
  }

  // ========================= 填报 =========================

  /// 暂存（与提交同一 DTO，服务端只校验 planItemId + 派工归属）
  Future<Map<String, dynamic>> checkDraft(Map<String, dynamic> payload) async {
    return _asMap(await _post('/check/draft', data: payload));
  }

  /// 提交
  Future<Map<String, dynamic>> checkSubmit(Map<String, dynamic> payload) async {
    return _asMap(await _post('/check/submit', data: payload));
  }

  /// 离线批量同步
  Future<Map<String, dynamic>> checkSync({
    bool submit = true,
    required List<Map<String, dynamic>> items,
  }) async {
    return _asMap(await _post('/check/sync', data: {
      'submit': submit,
      'items': items,
    }));
  }

  /// 拉取当前用户记录（换机/重装恢复）
  Future<List<Map<String, dynamic>>> checkPull(String planId) async {
    return _asMapList(await _get('/check/pull', query: {'planId': planId}));
  }

  // ========================= 现场照片 =========================

  /// 上传现场照片：单文件用 file，多文件用同名键 files（后端合并处理）
  Future<List<Map<String, dynamic>>> uploadFiles({
    required List<File> files,
    String bizType = 'CHECK',
    String bizCode = 'TEMP',
    String? planId,
    String? itemId,
  }) async {
    final mfList = <MultipartFile>[];
    for (final f in files) {
      mfList.add(await MultipartFile.fromFile(f.path));
    }
    final form = FormData.fromMap({
      if (mfList.length == 1) 'file': mfList.first,
      if (mfList.length > 1) 'files': mfList,
      'bizType': bizType,
      'bizCode': bizCode.isEmpty ? 'TEMP' : bizCode,
      if (planId != null && planId.isNotEmpty) 'planId': planId,
      if (itemId != null && itemId.isNotEmpty) 'itemId': itemId,
    });
    try {
      _logLargeTagged('[对规][/file/upload][req]', {
        'count': files.length,
        'bizType': bizType,
        'bizCode': bizCode,
        'planId': planId,
        'itemId': itemId,
      });
      final r = await AppApi.dio.post(
        '$_prefix/file/upload',
        data: form,
        options: Options(contentType: 'multipart/form-data'),
      );
      _logLargeTagged('[对规][/file/upload][resp]', r.data);
      return _asMapList(_deepData(r.data));
    } on DgBizException {
      rethrow;
    } catch (e) {
      _logger.e('[对规][/file/upload] $e');
      rethrow;
    }
  }

  // ========================= 问题整改 =========================

  Future<List<Map<String, dynamic>>> problemList() async {
    return _asMapList(await _get('/problem/list'));
  }

  Future<List<Map<String, dynamic>>> problemItem(String planItemId) async {
    return _asMapList(
      await _get('/problem/item', query: {'planItemId': planItemId}),
    );
  }

  Future<List<Map<String, dynamic>>> problemByPlan(String planId) async {
    return _asMapList(await _get('/problem/byPlan', query: {'planId': planId}));
  }

  /// 整改反馈：code/content 在 query，照片 fileCodes 在 body
  Future<Map<String, dynamic>> problemFeedback({
    required String code,
    required String content,
    List<String> fileCodes = const [],
  }) async {
    return _asMap(await _post(
      '/problem/feedback',
      query: {'code': code, 'content': content},
      data: fileCodes,
    ));
  }
}
