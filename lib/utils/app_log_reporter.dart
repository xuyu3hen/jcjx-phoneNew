import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/app_api.dart';
import '../common/global.dart';
import '../flavors.dart';
import 'app_log_sink.dart';

/// 运行日志上报（生产方案：全静默、无用户感知、不影响业务）。
///
/// 设计要点：
/// 1. 全程后台执行，不弹任何提示、不阻塞页面、不等待上传结果；
/// 2. 异常先写本机待上报文件，延迟 20 秒再上传，避免和业务请求/启动抢网络；
/// 3. 上传失败进入 10 分钟退避，不会反复重试放大问题；
/// 4. 网络超时、鉴权失效、404 等"部署或网络波动"类问题只记轻量摘要，不搬运日志切片；
/// 5. 后端接口未上线（404）时本会话自动停用上传，只保留本地文件。
class AppLogReporter {
  AppLogReporter._();

  /// 后端日志上报接口（需后端按 doc/日志上报接口约定.md 实现）
  static const String _reportPath = '/jcjxsystem/appLog/report';

  /// 单次批量上限
  static const int _batchSize = 30;

  /// 会话内自动上报上限
  static const int _autoLimit = 20;

  /// 现场日志切片最大字符数（只留关键行，避免提交整段响应体）
  static const int _recentMaxChars = 2000;

  /// 现场日志切片最多保留行数
  static const int _recentMaxLines = 40;

  /// 单行最大字符数，超出截断
  static const int _recentLineMaxChars = 200;

  /// 异常后延迟上报，避开业务高峰
  static const Duration _sendDelay = Duration(seconds: 20);

  /// 上传失败后的退避时间
  static const Duration _retryBackoff = Duration(minutes: 10);

  static final Map<String, DateTime> _lastSentByFingerprint = {};
  static int _autoSent = 0;
  static bool _ready = false;
  static bool _disabled = false;
  static bool _sending = false;
  static Timer? _flushTimer;
  static DateTime _nextAttemptAt = DateTime.fromMillisecondsSinceEpoch(0);

  static String _deviceId = '';
  static String _deviceModel = '';
  static String _osVersion = '';

  static bool get enabled => _ready && !_disabled;

  static Future<void> init() async {
    if (_ready) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      var id = prefs.getString('app_device_id');
      if (id == null || id.isEmpty) {
        id = 'D${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'
            '${Random().nextInt(0xFFFFFF).toRadixString(36)}';
        await prefs.setString('app_device_id', id);
      }
      _deviceId = id;

      final info = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final a = await info.androidInfo;
        _deviceModel = '${a.brand} ${a.model}';
        _osVersion = 'Android ${a.version.release}';
      } else if (Platform.isIOS) {
        final i = await info.iosInfo;
        _deviceModel = i.utsname.machine;
        _osVersion = 'iOS ${i.systemVersion}';
      }
      _ready = true;
    } catch (e) {
      // 设备信息取不到也要能上报，只是少几个字段
      _ready = true;
      debugPrint('[AppLogReporter] 设备信息获取失败: $e');
    }
  }

  /// 异常自动上报（Flutter 异常、接口异常、提交失败都走这里）
  ///
  /// 调用方无需 await，也不会有任何界面反馈。
  static void reportError({
    required String tag,
    required Object error,
    StackTrace? stack,
    String? extra,
  }) {
    if (!enabled) return;
    if (_autoSent >= _autoLimit) return;

    // 部署/网络波动类问题只留轻量摘要，避免刷数据量
    if (_isTransient(error)) {
      if (!_allowFingerprint('WARN|$tag|$error')) return;
      _queue(_buildRecord(
        level: 'WARN',
        tag: tag,
        message: '$error',
        stack: stack?.toString(),
        extra: extra,
        recentLogs: null,
      ));
      return;
    }

    if (!_allowFingerprint('ERROR|$tag|$error')) return;
    unawaited(() async {
      try {
        final recent = await AppLogSink.tailLines(maxLines: 80);
        await _appendPending(_buildRecord(
          level: 'ERROR',
          tag: tag,
          message: '$error',
          stack: stack?.toString(),
          extra: extra,
          recentLogs: recent,
        ));
        _scheduleFlush();
      } catch (_) {}
    }());
  }

  /// 把本地待上报记录提交（启动/登录后调用，静默执行）
  static Future<bool> flushPending() async {
    if (_disabled) return false;
    if (_sending) return false;
    final file = await _pendingFile();
    if (file == null || !await file.exists()) return true;

    _sending = true;
    try {
      final lines = const LineSplitter().convert(await file.readAsString());
      final items = <Map<String, dynamic>>[];
      for (final line in lines) {
        if (line.trim().isEmpty) continue;
        try {
          final decoded = jsonDecode(line);
          if (decoded is Map) {
            items.add(Map<String, dynamic>.from(decoded));
          }
        } catch (_) {}
      }
      if (items.isEmpty) {
        await file.delete();
        return true;
      }

      final batch = items.take(_batchSize).toList();
      final r = await AppApi.dio.post(
        _reportPath,
        data: {'list': batch},
        options: Options(
          contentType: Headers.jsonContentType,
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      if (!_isOk(r.data)) {
        _nextAttemptAt = DateTime.now().add(_retryBackoff);
        return false;
      }

      final rest = items.skip(batch.length).toList();
      if (rest.isEmpty) {
        await file.delete();
      } else {
        await file.writeAsString(rest.map(jsonEncode).join('\n'));
      }
    } catch (e) {
      if (e is DioException && e.response?.statusCode == 404) {
        _disabled = true;
        debugPrint('[AppLogReporter] 后端暂无日志上报接口，本次运行仅本地记录');
      }
      _nextAttemptAt = DateTime.now().add(_retryBackoff);
      return false;
    } finally {
      _sending = false;
    }
    return flushPending();
  }

  /// 延迟排队发送：同一时间只保留一个定时器
  static void _scheduleFlush({Duration delay = _sendDelay}) {
    if (!enabled || _flushTimer != null) return;
    var wait = delay;
    final backoffWait = _nextAttemptAt.difference(DateTime.now());
    if (backoffWait > wait) wait = backoffWait;
    _flushTimer = Timer(wait, () {
      _flushTimer = null;
      unawaited(flushPending());
    });
  }

  static void _queue(Map<String, dynamic> record) {
    unawaited(() async {
      try {
        await _appendPending(record);
        _scheduleFlush();
      } catch (_) {}
    }());
  }

  /// 同一问题每小时最多一次，且受会话总量限制
  static bool _allowFingerprint(String key) {
    final fingerprint = key.length > 200 ? key.substring(0, 200) : key;
    final last = _lastSentByFingerprint[fingerprint];
    if (last != null &&
        DateTime.now().difference(last) < const Duration(hours: 1)) {
      return false;
    }
    _lastSentByFingerprint[fingerprint] = DateTime.now();
    _autoSent++;
    return true;
  }

  static bool _isTransient(Object e) {
    if (e is! DioException) return false;
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
        return true;
      case DioExceptionType.badResponse:
        final status = e.response?.statusCode ?? 0;
        return status == 401 || status == 403 || status == 404;
      default:
        return false;
    }
  }

  static Map<String, dynamic> _buildRecord({
    required String level,
    required String tag,
    required String message,
    String? stack,
    String? extra,
    String? recentLogs,
  }) {
    final user = Global.profile.permissions?.user;
    final dept = user?.dept;
    final deptName = [dept?.parentName, dept?.deptName]
        .where((e) => (e ?? '').trim().isNotEmpty)
        .join(' - ');
    final recent = _compactLogs(recentLogs);
    return {
      'deviceId': _deviceId,
      'deviceModel': _deviceModel,
      'osVersion': _osVersion,
      'appVersion': F.version,
      'buildNumber': F.buildNumber,
      'env': F.name,
      'userId': user?.userId,
      'userName': user?.nickName ?? user?.userName,
      'deptName': deptName,
      'lastTag': AppLogSink.lastTag,
      'level': level,
      'tag': tag,
      'message': message,
      'stack': stack,
      'extra': extra,
      'recentLogs': recent,
      'occurredAt': _stamp(DateTime.now()),
    };
  }

  /// 现场切片只保留关键行：限制行数与单行长度，避免把整段响应体搬进数据库
  static String _compactLogs(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final lines = const LineSplitter()
        .convert(raw)
        .where((l) => l.trim().isNotEmpty)
        .toList();
    final picked = lines.length > _recentMaxLines
        ? lines.sublist(lines.length - _recentMaxLines)
        : lines;
    final buffer = StringBuffer();
    for (final line in picked) {
      buffer.writeln(line.length > _recentLineMaxChars
          ? '${line.substring(0, _recentLineMaxChars)}…'
          : line);
    }
    var text = buffer.toString();
    if (text.length > _recentMaxChars) {
      text = text.substring(text.length - _recentMaxChars);
    }
    return text;
  }

  static Future<File?> _pendingFile() async {
    final dirPath = AppLogSink.logDirectoryPath;
    if (dirPath == null) return null;
    return File('$dirPath/pending_reports.jsonl');
  }

  static Future<void> _appendPending(Map<String, dynamic> record) async {
    try {
      final file = await _pendingFile();
      if (file == null) return;
      await file.writeAsString('${jsonEncode(record)}\n',
          mode: FileMode.append, flush: true);
      // 控制在 1MB 内，超了只保留最近 150 条
      if (await file.length() > 1024 * 1024) {
        final lines = const LineSplitter()
            .convert(await file.readAsString())
            .where((l) => l.trim().isNotEmpty)
            .toList();
        final keep =
            lines.length > 150 ? lines.sublist(lines.length - 150) : lines;
        await file.writeAsString(keep.join('\n'));
      }
    } catch (_) {}
  }

  static bool _isOk(dynamic body) {
    if (body is Map) {
      final outer = body['code']?.toString();
      if (outer != null && outer != '200' && outer != '0') return false;
      final inner = body['data'];
      if (inner is Map) {
        final code = inner['code']?.toString() ?? '';
        if (code.startsWith('E_')) return false;
      }
    }
    return true;
  }

  static String _stamp(DateTime t) =>
      '${t.year}-${_pad(t.month)}-${_pad(t.day)} '
      '${_pad(t.hour)}:${_pad(t.minute)}:${_pad(t.second)}';

  static String _pad(int v) => v.toString().padLeft(2, '0');
}
