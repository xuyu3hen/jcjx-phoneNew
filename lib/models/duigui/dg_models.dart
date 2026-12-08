import 'package:intl/intl.dart';

/// 对规手持端通用常量与字段兼容访问器
///
/// 后端返回的数值字段可能是数字或空字符串，统一用这里的取值方法，避免强类型反序列化抛异常。
class DgResult {
  static const String fit = '1'; // 符合
  static const String partial = '2'; // 部分符合
  static const String unfit = '3'; // 不符合

  static const Map<String, String> labels = {
    '1': '符合',
    '2': '部分符合',
    '3': '不符合',
  };

  static String labelOf(String? value) => labels[value] ?? '';
}

class DgPhase {
  static const String todo = 'todo';
  static const String doing = 'doing';
  static const String done = 'done';

  static const Map<String, String> labels = {
    'todo': '待检查',
    'doing': '检查中',
    'done': '已完成',
  };

  static String labelOf(String? value) => labels[value] ?? '';
}

class DgPushStatus {
  static const String pushed = '1'; // 已推（待接收）
  static const String received = '2'; // 已接收
}

class DgPlanStatus {
  static const Map<String, String> labels = {
    '0': '未发布',
    '1': '已发布',
    '2': '已派工',
    '3': '执行中',
    '4': '已完成',
    '5': '已归档',
  };

  static String labelOf(String? value) => labels[value] ?? '';
}

class DgProblemStatus {
  static const Map<String, String> labels = {
    '0': '待整改',
    '1': '整改中',
    '2': '已验证',
  };

  static String labelOf(String? value) => labels[value] ?? '';
}

class DgProblemLevel {
  static const Map<String, String> labels = {
    'RED': '红牌',
    'SERIOUS': '严重',
    'NORMAL': '一般',
    'SLIGHT': '轻微',
  };

  static String labelOf(String? value) => labels[value] ?? (value ?? '');
}

String dgText(Map<String, dynamic>? map, List<String> keys,
    {String fallback = ''}) {
  if (map == null) return fallback;
  for (final key in keys) {
    final v = map[key];
    if (v == null) continue;
    final s = v.toString().trim();
    if (s.isNotEmpty && s != 'null' && s != 'undefined') return s;
  }
  return fallback;
}

double? dgNum(Map<String, dynamic>? map, List<String> keys) {
  if (map == null) return null;
  for (final key in keys) {
    final v = map[key];
    if (v == null) continue;
    if (v is num) return v.toDouble();
    final parsed = double.tryParse(v.toString().trim());
    if (parsed != null) return parsed;
  }
  return null;
}

int? dgInt(Map<String, dynamic>? map, List<String> keys) {
  return dgNum(map, keys)?.toInt();
}

bool dgBool(dynamic value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value != 0;
  final s = value.toString().trim().toLowerCase();
  return s == 'true' || s == '1' || s == 'y' || s == 'yes';
}

List<Map<String, dynamic>> dgMapList(dynamic value) {
  if (value is List) {
    return value
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  return const [];
}

/// 拼接“已上传 N 张照片”文案
String dgPhotoCountText(int? count) {
  if (count == null || count <= 0) return '暂无照片';
  return '已上传 $count 张照片';
}

/// 解析后端时间字段
///
/// 兼容：10 位秒级时间戳、13 位毫秒级时间戳、`yyyy-MM-dd HH:mm:ss` 等日期字符串。
/// 解析失败返回 null。
DateTime? dgParseTime(dynamic value) {
  final s = value?.toString().trim() ?? '';
  if (s.isEmpty || s == 'null' || s == 'undefined') return null;
  final n = num.tryParse(s);
  if (n != null) {
    var ms = n.toInt();
    if (ms <= 0) return null;
    // 秒级时间戳（10 位）转毫秒
    if (ms.abs() < 100000000000) ms *= 1000;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  return DateTime.tryParse(s);
}

/// 日期时间展示，默认 `yyyy-MM-dd HH:mm`
String dgDateTimeText(dynamic value, {String pattern = 'yyyy-MM-dd HH:mm'}) {
  final dt = dgParseTime(value);
  if (dt != null) return DateFormat(pattern).format(dt);
  final s = value?.toString().trim() ?? '';
  if (s.isEmpty || s == 'null' || s == 'undefined' || num.tryParse(s) != null) {
    return '—';
  }
  return s;
}

/// 日期时间展示（精确到秒）
String dgTimeText(dynamic value) =>
    dgDateTimeText(value, pattern: 'yyyy-MM-dd HH:mm:ss');

/// 只取日期部分展示
String dgDateText(dynamic value) {
  final dt = dgParseTime(value);
  if (dt != null) return DateFormat('yyyy-MM-dd').format(dt);
  final s = value?.toString().trim() ?? '';
  if (s.isEmpty ||
      s == 'null' ||
      s == 'undefined' ||
      num.tryParse(s) != null) {
    return '—';
  }
  return s.length >= 10 ? s.substring(0, 10) : s;
}
