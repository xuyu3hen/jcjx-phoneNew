/// 统一动作接口返回结果。
///
/// 后端所有接口由 ResponseAdvice 包一层，外层 code 恒为 200，
/// 真正的业务码/提示/数据在 data 中：
/// { code: 200, message: '操作成功', data: { code: 'S_/E_', message: '', data: ... } }
class BizResult {
  /// 业务是否成功
  final bool ok;

  /// 业务码（data.code），如 S_T_S003 / E_T_S007
  final String code;

  /// 业务提示（data.message 或 data.msg）
  final String message;

  /// 业务数据（data.data），可能为 bool / null / String / Map / List
  final dynamic data;

  /// HTTP 状态码
  final int? statusCode;

  /// 原始响应，便于排查
  final dynamic raw;

  const BizResult({
    required this.ok,
    required this.code,
    required this.message,
    this.data,
    this.statusCode,
    this.raw,
  });

  /// 可直接展示给现场人员的提示。
  /// 作业包领活/取消领取的 StateResult 把提示放在 data.data
  /// （“选择成功” / “已被其他人选择” / “取消成功”）。
  String get toastText {
    if (data is String) {
      final text = (data as String).trim();
      if (text.isNotEmpty && text != 'null') return text;
    }
    if (message.isNotEmpty) return message;
    return code.isNotEmpty ? code : '操作失败，请重试';
  }

  /// 解析两层包装的响应。
  factory BizResult.fromResponse(dynamic body, {int? statusCode}) {
    dynamic inner = body;
    if (body is Map && body['data'] is Map) {
      inner = body['data'];
    }

    final String code =
        inner is Map ? (inner['code'] ?? '').toString() : '';
    final String message = inner is Map
        ? (inner['message'] ?? inner['msg'] ?? '').toString()
        : (body is Map
            ? (body['message'] ?? body['msg'] ?? '').toString()
            : '');
    final dynamic data = inner is Map ? inner['data'] : null;

    // HTTP 非 2xx、业务码 E_、数字型非 200、明确 false/0 均判失败。
    final bool httpOk =
        statusCode == null || (statusCode >= 200 && statusCode < 300);
    final bool codeOk = _isSuccessBizCode(code);
    final bool explicitFail = data == false ||
        data == 0 ||
        (data is String &&
            const ['false', '0'].contains(data.trim().toLowerCase()));

    return BizResult(
      ok: httpOk && codeOk && !explicitFail,
      code: code,
      message: message,
      data: data,
      statusCode: statusCode,
      raw: body,
    );
  }

  factory BizResult.failure(
    String message, {
    int? statusCode,
    dynamic raw,
  }) =>
      BizResult(
        ok: false,
        code: '',
        message: message,
        statusCode: statusCode,
        raw: raw,
      );
}

/// 业务码是否成功：空 / S_ 开头 / 数字型小于 400 视为成功；
/// E_ 开头或数字型 400 及以上视为失败。
bool _isSuccessBizCode(String code) {
  if (code.isEmpty) return true;
  if (code.startsWith('E_')) return false;
  if (code.startsWith('S_')) return true;
  final numeric = int.tryParse(code);
  if (numeric != null) return numeric < 400;
  return true;
}
