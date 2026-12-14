import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 统一日志落盘出口。
///
/// 背景：接口日志只打调试控制台时，排查问题必须人工从控制台复制内容。
/// 这里把同样的内容同时写进设备目录 `Android/data/<包名>/files/logs/`，
/// 再用 `tools/pull_logs.ps1` 一条命令拉到项目 `tmp/logs/`，
/// 即可按标签（如 `[机统28车号查询接口][RAW_RESPONSE]`）或字段名直接检索。
class AppLogSink {
  AppLogSink._();

  /// 单文件上限，超过后按时间新建文件
  static const int _maxFileBytes = 4 * 1024 * 1024;

  /// 日志目录总上限，超过后删除最旧文件
  static const int _maxTotalBytes = 30 * 1024 * 1024;

  /// 日志保留天数
  static const int _retainDays = 5;

  static Directory? _dir;
  static IOSink? _sink;
  static String? _currentPath;
  static int _currentBytes = 0;
  static Future<void> _chain = Future<void>.value();
  static bool _ready = false;
  static int _writesSinceCleanup = 0;
  static String _lastTag = '';

  /// 最近一条日志的标签，异常上报时用于还原用户最后在做什么
  static String get lastTag => _lastTag;

  /// 日志目录绝对路径，初始化成功后才有值
  static String? get logDirectoryPath => _dir?.path;

  /// 初始化日志目录，失败时静默降级为仅控制台日志
  static Future<void> init() async {
    if (_ready) return;
    try {
      Directory? base;
      try {
        base = await getExternalStorageDirectory();
      } catch (_) {
        base = null;
      }
      base ??= await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/logs');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _dir = dir;
      await _cleanup(dir);
      _ready = true;
      debugPrint('[AppLogSink] 日志目录: ${dir.path}');
    } catch (e) {
      debugPrint('[AppLogSink] 初始化失败，仅保留控制台日志: $e');
    }
  }

  /// 接口日志统一出口：控制台分块打印（保持原有观感）+ 同时落盘
  static void logTagged(String tag, dynamic value) {
    _lastTag = tag;
    final text = _stringify(value);
    _printChunked(tag, text);
    write(tag, text);
  }

  /// 读取当前日志文件尾部若干行，用于异常现场快照/手动上报
  static Future<String> tailLines({int maxLines = 200}) async {
    final path = _currentPath;
    if (path == null) return '';
    try {
      await flush();
      final file = File(path);
      if (!await file.exists()) return '';
      const maxBytes = 256 * 1024;
      final raf = await file.open(mode: FileMode.read);
      try {
        final length = await raf.length();
        final start = length > maxBytes ? length - maxBytes : 0;
        await raf.setPosition(start);
        final bytes = await raf.read(length - start);
        final text = utf8.decode(bytes, allowMalformed: true);
        final lines =
            const LineSplitter().convert(text).where((l) => l.isNotEmpty).toList();
        if (lines.length <= maxLines) return lines.join('\n');
        return lines.sublist(lines.length - maxLines).join('\n');
      } finally {
        await raf.close();
      }
    } catch (_) {
      return '';
    }
  }

  /// 写入一条日志，[level] 用于区分 INFO/WARN/ERROR
  static void write(String tag, String text, {String level = 'INFO'}) {
    if (!_ready) return;
    final now = DateTime.now();
    _chain = _chain.then((_) async {
      try {
        await _writeNow(now, level, tag, text);
      } catch (_) {
        // 落盘失败不能影响业务流程
      }
    });
  }

  /// 异常日志：错误信息 + 堆栈
  static void error(String tag, Object error, [StackTrace? stack]) {
    write(tag, ['$error', if (stack != null) '$stack'].join('\n'), level: 'ERROR');
  }

  /// 等待队列中的日志全部写完
  static Future<void> flush() => _chain;

  static Future<void> _writeNow(
      DateTime time, String level, String tag, String text) async {
    final dir = _dir;
    if (dir == null) return;
    await _ensureSink(time);
    final sink = _sink;
    if (sink == null) return;
    final entry = StringBuffer()
      ..writeln('===== $level ${_stamp(time)} $tag =====')
      ..writeln(text)
      ..writeln('===== END =====');
    final data = entry.toString();
    sink.write(data);
    await sink.flush();
    _currentBytes += utf8.encode(data).length;
    if (_currentBytes > _maxFileBytes) {
      await _rotate();
    }
    _writesSinceCleanup++;
    if (_writesSinceCleanup >= 200) {
      _writesSinceCleanup = 0;
      await _cleanup(dir);
    }
  }

  static Future<void> _ensureSink(DateTime now) async {
    final dir = _dir;
    if (dir == null) return;
    final dayTag = _dayTag(now);
    if (_sink != null && (_currentPath?.contains('app_$dayTag') ?? false)) {
      return;
    }
    await _closeSink();
    var file = File('${dir.path}/app_$dayTag.log');
    var size = await file.exists() ? await file.length() : 0;
    if (size >= _maxFileBytes) {
      file = File(
          '${dir.path}/app_$dayTag${_clockTag(now)}.log');
      size = await file.exists() ? await file.length() : 0;
    }
    _openSink(file, size);
  }

  static Future<void> _rotate() async {
    final dir = _dir;
    if (dir == null) return;
    await _closeSink();
    final now = DateTime.now();
    final baseName = 'app_${_dayTag(now)}${_clockTag(now)}';
    var file = File('${dir.path}/$baseName.log');
    var index = 1;
    while (await file.exists() && await file.length() >= _maxFileBytes) {
      index++;
      file = File('${dir.path}/${baseName}_$index.log');
    }
    final size = await file.exists() ? await file.length() : 0;
    _openSink(file, size);
  }

  static void _openSink(File file, int size) {
    _currentPath = file.path;
    _currentBytes = size;
    _sink = file.openWrite(mode: FileMode.append);
  }

  static Future<void> _closeSink() async {
    final sink = _sink;
    _sink = null;
    _currentPath = null;
    _currentBytes = 0;
    if (sink == null) return;
    try {
      await sink.flush();
      await sink.close();
    } catch (_) {}
  }

  /// 按保留天数与总大小清理旧日志
  static Future<void> _cleanup(Directory dir) async {
    try {
      final entries = <MapEntry<File, FileStat>>[];
      await for (final entity in dir.list()) {
        if (entity is! File || !entity.path.toLowerCase().endsWith('.log')) {
          continue;
        }
        try {
          entries.add(MapEntry(entity, await entity.stat()));
        } catch (_) {}
      }
      if (entries.isEmpty) return;
      entries.sort((a, b) => b.value.modified.compareTo(a.value.modified));
      final deadline = DateTime.now().subtract(const Duration(days: _retainDays));
      var total = 0;
      for (final entry in entries) {
        final file = entry.key;
        final stat = entry.value;
        if (_currentPath != null && file.path == _currentPath) continue;
        total += stat.size;
        final expired = stat.modified.isBefore(deadline);
        final overflow = total > _maxTotalBytes;
        if (expired || overflow) {
          try {
            await file.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  static String _stringify(dynamic value) {
    try {
      if (value is String) return value;
      return const JsonEncoder.withIndent('  ').convert(value);
    } catch (_) {
      return value?.toString() ?? 'null';
    }
  }

  /// 与改造前完全一致的控制台分块输出，避免长日志被 logcat 截断
  static void _printChunked(String tag, String text) {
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

  static String _dayTag(DateTime t) =>
      '${t.year}${_pad(t.month)}${_pad(t.day)}';

  static String _clockTag(DateTime t) =>
      '_${_pad(t.hour)}${_pad(t.minute)}${_pad(t.second)}';

  static String _stamp(DateTime t) =>
      '${t.year}-${_pad(t.month)}-${_pad(t.day)} '
      '${_pad(t.hour)}:${_pad(t.minute)}:${_pad(t.second)}.'
      '${t.millisecond.toString().padLeft(3, '0')}';

  static String _pad(int value) => value.toString().padLeft(2, '0');
}
