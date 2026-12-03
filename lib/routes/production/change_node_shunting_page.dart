import 'package:intl/intl.dart';
import 'package:jcjx_phone/index.dart';
import 'package:jcjx_phone/models/progress.dart';

/// 下发转序通知单（shuntingType = 8）
///
/// 新增下发。布局对齐 Web 单据样式：
/// 车辆信息 → 当前节点/转入节点 → 计划时间 → 签收组/签收人。
/// 当前工序/排程节点优先取 trainRepairScheduleReal，其次 stateDetailList，
/// 与检修进度列表卡片展示口径保持一致。
class ChangeNodeShuntingPage extends StatefulWidget {
  final RepairItem item;
  final String repairProcCode;

  const ChangeNodeShuntingPage({
    super.key,
    required this.item,
    this.repairProcCode = '',
  });

  @override
  State<ChangeNodeShuntingPage> createState() => _ChangeNodeShuntingPageState();
}

class _ChangeNodeShuntingPageState extends State<ChangeNodeShuntingPage> {
  static const _primary = Color(0xFF2563EB);
  static const _red = Color(0xFFE53935);
  static const _bg = Color(0xFFF7F8FA);
  static const _text = Color(0xFF1F2937);
  static const _subText = Color(0xFF6B7280);
  static const _border = Color(0xFFE5E7EB);
  static const _fieldBg = Color(0xFFF5F6F8);

  final _logger = AppLogger.logger;

  bool _booting = true;
  bool _submitting = false;

  bool _nodesLoading = false;
  bool _nodesError = false;
  List<Map<String, dynamic>> _nextMainNodeOptions = [];
  Map<String, dynamic>? _nextMainNodeSelected;

  bool _scheduleLoading = false;
  List<Map<String, dynamic>> _scheduleOptions = [];
  Map<String, dynamic>? _scheduleSelected;
  // 保存排程编辑接口返回的原始行，提交时反查选中节点的真实字段
  List<Map<String, dynamic>> _scheduleRawRows = [];

  bool _currentNodeComplete = false;
  DateTime _planStartTime = DateTime.now();

  bool _loadingGroups = false;
  List<Map<String, dynamic>> _groupOptions = [];
  Map<String, dynamic>? _selectedGroup;

  bool _loadingSignees = false;
  final List<Map<String, dynamic>> _signeeList = [
    {'signDept': null, 'signTeam': null, 'signUsers': <Map<String, dynamic>>[]}
  ];

  List<Map<String, dynamic>> _deptList = [];
  bool _loadingDept = false;
  final Map<int, List<Map<String, dynamic>>> _teamsByDeptId = {};
  final Map<int, List<Map<String, dynamic>>> _usersByDeptId = {};

  // 停留位置字典：/subparts/stopPosition/selectAll，code → areaName
  List<Map<String, dynamic>> _locationOptions = [];

  Future<void> _loadLocations() async {
    try {
      final res = await ProductApi()
          .getstopLocation({'pageNum': 0, 'pageSize': 0});
      final rows = res.toMapList();
      _logger.i('[转序通知单][RES] 停留位置字典 ${rows.length} 条');
      if (!mounted) return;
      setState(() => _locationOptions = rows);
    } catch (e, st) {
      _logger.e('[转序通知单] 停留位置字典加载失败', e, st);
    }
  }

  // getRepairingTrainStatus → stateDetailList（Web 同源判定数据）
  List<Map<String, dynamic>> _trainStateDetails = [];
  String _statusCurrentMainCode = '';
  String _statusCurrentMainName = '';
  String _statusCurrentScheduleCode = '';
  String _statusCurrentScheduleName = '';
  final Set<String> _statusCompletedMainCodes = <String>{};
  final Set<String> _statusCompletedMainNames = <String>{};

  Future<void> _loadTrainStatus() async {
    if (_trainEntryCode.isEmpty) return;
    try {
      _logger.i('[转序通知单][REQ] /dispatch/trainEntry/getRepairingTrainStatus '
          '[$_trainEntryCode]');
      final res =
          await ProductApi().getRepairingTrainStatus([_trainEntryCode]);
      _logger.i('[转序通知单][RAW] getRepairingTrainStatus 返回类型=${res.runtimeType} '
          '值=${res.toString().substring(0, res.toString().length > 500 ? 500 : res.toString().length)}');

      // 解包：API 可能返回 {code, message, data: [...]} 完整响应，也可能直接返回 List
      dynamic listData;
      if (res is Map && res.containsKey('data') && res['data'] is List) {
        // 完整响应体，取 data 字段
        listData = res['data'] as List;
        _logger.i('[转序通知单] res 是完整响应体，取 data 字段 长度=${listData.length}');
      } else if (res is List) {
        listData = res;
      } else {
        _logger.w('[转序通知单] res 无法解包，既不是 List 也没有 data List');
        return;
      }

      dynamic target;
      if (listData.isNotEmpty) {
        target = listData.firstWhere(
          (e) => e is Map && (e['trainEntryCode']?.toString() == _trainEntryCode ||
              e['code']?.toString() == _trainEntryCode),
          orElse: () => listData.first,
        );
      } else {
        _logger.w('[转序通知单] listData 为空');
        return;
      }

      _logger.i('[转序通知单][target] 类型=${target.runtimeType} '
          'keys=${target is Map ? target.keys.toList() : 'N/A'}');
      final details = target is Map ? target['stateDetailList'] : null;
      if (details is! List) {
        // 可能后端字段名不一样，兜底搜一下所有 List 类型的 value
        if (target is Map) {
          for (final entry in target.entries) {
            if (entry.value is List) {
              _logger.w('[转序通知单] 未找到 stateDetailList，但发现 List 字段: '
                  '${entry.key} 长度=${(entry.value as List).length}');
            }
          }
        }
        _logger.w('[转序通知单] getRepairingTrainStatus 未返回 stateDetailList');
        return;
      }
      final list = <Map<String, dynamic>>[];
      for (final d in details) {
        if (d is Map) list.add(Map<String, dynamic>.from(d));
      }

      final completedCodes = <String>{};
      final completedNames = <String>{};
      String curMainCode = '';
      String curMainName = '';
      String curScheduleCode = '';
      String curScheduleName = '';

      for (final node in list) {
        final nodeCode = (node['repairMainNodeCode'] ?? '').toString().trim();
        final nodeName = (node['repairMainNodeName'] ?? '').toString().trim();
        // 说明：工序节点 state === '2' 表示已完成
        if ((node['state'] ?? '').toString().trim() == '2') {
          if (nodeCode.isNotEmpty) completedCodes.add(nodeCode);
          if (nodeName.isNotEmpty) completedNames.add(nodeName);
        }
        final realList = node['trainRepairScheduleRealList'];
        if (realList is List) {
          for (final r in realList) {
            if (r is! Map) continue;
            final isCurrent = r['currentNode'] == true ||
                r['currentNode']?.toString().toLowerCase() == 'true';
            if (!isCurrent) continue;
            curMainCode =
                (r['repairMainNodeCode'] ?? nodeCode).toString().trim();
            curMainName =
                (r['repairMainNodeName'] ?? nodeName).toString().trim();
            curScheduleCode = (r['scheduleNodeCode'] ?? '').toString().trim();
            curScheduleName = (r['scheduleNodeName'] ?? '').toString().trim();
          }
        }
      }

      _logger.i('[转序通知单][RES] stateDetailList=${list.length} '
          '已完成工序=${completedCodes.length} '
          '当前工序=$curMainName 当前排程=$curScheduleName');

      if (!mounted) return;
      setState(() {
        _trainStateDetails = list;
        _statusCompletedMainCodes
          ..clear()
          ..addAll(completedCodes);
        _statusCompletedMainNames
          ..clear()
          ..addAll(completedNames);
        _statusCurrentMainCode = curMainCode;
        _statusCurrentMainName = curMainName;
        _statusCurrentScheduleCode = curScheduleCode;
        _statusCurrentScheduleName = curScheduleName;
      });
    } catch (e, st) {
      _logger.e('[转序通知单] getRepairingTrainStatus 失败，使用本地机车数据兜底', e, st);
    }
  }

  // ===== 当前节点（与检修进度列表同口径） =====

  StateDetail? get _activeState {
    final list = widget.item.stateDetailList ?? const <StateDetail>[];
    if (list.isEmpty) return null;
    for (final s in list) {
      final st = (s.state ?? '').toString().trim();
      if (st == '进行中' || st == '已开工' || st == '作业中') return s;
    }
    return list.last;
  }

  String get _currentMainNodeName {
    if (_statusCurrentMainName.isNotEmpty) return _statusCurrentMainName;
    final nested = (widget.item.trainRepairScheduleReal?.repairMainNodeName ?? '')
        .toString()
        .trim();
    if (nested.isNotEmpty) return nested;
    final direct = (widget.item.repairMainNodeName ?? '').toString().trim();
    if (direct.isNotEmpty) return direct;
    final active = (_activeState?.repairMainNodeName ?? '').toString().trim();
    return active.isEmpty ? '未分工序' : active;
  }

  String get _currentMainNodeCode {
    if (_statusCurrentMainCode.isNotEmpty) return _statusCurrentMainCode;
    final nested = (widget.item.trainRepairScheduleReal?.repairMainNodeCode ?? '')
        .toString()
        .trim();
    if (nested.isNotEmpty) return nested;
    final direct = (widget.item.repairMainNodeCode ?? '').toString().trim();
    if (direct.isNotEmpty) return direct;
    return (_activeState?.repairMainNodeCode ?? '').toString().trim();
  }

  String get _currentScheduleNodeName {
    if (_statusCurrentScheduleName.isNotEmpty) {
      return _statusCurrentScheduleName;
    }
    final name = (widget.item.trainRepairScheduleReal?.scheduleNodeName ??
            widget.item.scheduleNodeName ??
            widget.item.currentScheduleNodeName ??
            '')
        .toString()
        .trim();
    return name.isEmpty ? '未排程' : name;
  }

  String get _currentScheduleNodeCode {
    if (_statusCurrentScheduleCode.isNotEmpty) {
      return _statusCurrentScheduleCode;
    }
    return (widget.item.trainRepairScheduleReal?.scheduleNodeCode ??
            widget.item.scheduleNodeCode ??
            '')
        .toString()
        .trim();
  }

  /// 已完成的工序节点：以后端 getRepairingTrainStatus 的 state === '2' 为准
  Set<String> get _completedMainNodeCodes {
    return {..._statusCompletedMainCodes};
  }

  /// 修程编码：页面入参 → 机车数据 → 按修程名称匹配全局修程字典
  String get _repairProcCode {
    final passed = widget.repairProcCode.trim();
    if (passed.isNotEmpty) return passed;
    final direct = (widget.item.repairProcCode ?? '').trim();
    if (direct.isNotEmpty) return direct;
    final procName = (widget.item.repairProcName ?? '').trim();
    if (procName.isNotEmpty) {
      for (final m in Global.repairProcInfo) {
        final name = (m['name'] ?? '').toString().trim();
        if (name == procName) return (m['code'] ?? '').toString().trim();
      }
    }
    return '';
  }

  String get _userName {
    final user = Global.profile.permissions?.user;
    return (user?.nickName ?? user?.userName ?? '').toString().trim();
  }

  dynamic get _userId => Global.profile.permissions?.user.userId;

  String get _trainEntryCode => (widget.item.code ?? '').toString().trim();

  String get _trainNumText {
    final text = formatTrainNumWithEnds(widget.item.trainNum, widget.item.ends);
    if (text.trim().isNotEmpty) return text.trim();
    return (widget.item.trainNum ?? '').toString().trim();
  }

  String get _typeName => (widget.item.typeName ?? '').toString().trim();

  String get _repairProcName =>
      (widget.item.repairProcName ?? '').toString().trim();

  String get _repairTimes => (widget.item.repairTimes ?? '').toString().trim();

  String get _repairLocation =>
      (widget.item.repairLocation ?? '').toString().trim();

  /// 停留位置：接口返回的是位置编码，需用停留位置字典转换成名称
  String get _stopLocationDisplay {
    final stopping = (widget.item.stoppingPlace ?? '').toString().trim();
    final raw = stopping.isNotEmpty ? stopping : _repairLocation;
    if (raw.isEmpty) return '';

    for (final row in _locationOptions) {
      final code = (row['code'] ?? '').toString().trim();
      if (code == raw) {
        final name = (row['areaName'] ?? row['deptName'] ?? '')
            .toString()
            .trim();
        if (name.isNotEmpty) return name;
      }
    }
    // 兼容 direct 传股道号的情况
    for (final row in _locationOptions) {
      final track = (row['trackNum'] ?? '').toString().trim();
      if (track.isNotEmpty && track == raw) {
        final name = (row['areaName'] ?? row['deptName'] ?? '')
            .toString()
            .trim();
        if (name.isNotEmpty) return name;
      }
    }
    return raw;
  }

  String get _trackNum => (widget.item.trackNum ?? '').toString().trim();

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    await _loadTrainStatus();
    await Future.wait([
      _loadMainNodes(),
      _loadGroups(),
      _loadLocations(),
    ]);
    if (!mounted) return;
    setState(() => _booting = false);
  }

  // ===== 工序 / 排程节点 =====

  Future<List<Map<String, dynamic>>> _queryMainNodes(
      Map<String, dynamic> query) async {
    // 与 Web 一致：优先使用 getRepairingTrainStatus 返回的 stateDetailList
    if (_trainStateDetails.isNotEmpty) {
      final flat = <Map<String, dynamic>>[];
      final seen = <String>{};
      final states = <String>[];
      final skipped = <String>[];
      _logger.i('[转序通知单][分支A] _currentMainNodeCode=$_currentMainNodeCode '
          '_currentMainNodeName=$_statusCurrentMainName '
          '原始 stateDetailList 长度=${_trainStateDetails.length}');
      for (final node in _trainStateDetails) {
        final code = (node['repairMainNodeCode'] ?? '').toString().trim();
        final name = (node['repairMainNodeName'] ?? '').toString().trim();
        final stateRaw = (node['state'] ?? node['nodeState'] ?? node['status'] ?? '')
            .toString()
            .trim();
        states.add('$name(state=$stateRaw)');
        if (code.isEmpty) { skipped.add('$name(空code)'); continue; }
        if (!seen.add(code)) { skipped.add('$name(重复)'); continue; }
        // state='2' 已完成 → 禁用；其余都可选
        final stateVal = stateRaw;
        final disabled = stateVal == '2' ||
            stateVal.contains('完成') ||
            stateVal.contains('完工') ||
            _statusCompletedMainCodes.contains(code) ||
            _statusCompletedMainNames.contains(name);
        flat.add({
          'code': code,
          'name': name,
          'displayName': disabled ? '$name(已完成)' : name,
          'disabled': disabled,
          'sort': node['sort'] ?? node['sortIndex'] ?? node['orderNum'] ?? 0,
        });
      }
      _logger.i('[转序通知单][分支A] 最终=${flat.length} '
          '跳过=[${skipped.join(', ')}] '
          '原始顺序=[${states.join(' → ')}]');
      // 保持 stateDetailList 后端原有顺序（按 sort 字段，缺失则按出现顺序）
      flat.sort((a, b) => (a['sort'] ?? 0).compareTo(b['sort'] ?? 0));
      return flat;
    }

    _logger.i('[转序通知单][分支B] _trainStateDetails 为空！走全量接口 fallback');

    _logger.i('[转序通知单][REQ] /subparts/repairMainNode/selectAll $query');
    final rows = await ProductApi().getRepairMainNode(queryParameters: query);
    _logger.i('[转序通知单][RES] 工序节点 rows=${rows.length}'
        '${rows.isNotEmpty ? ' keys=${rows.first.keys.toList()}' : ''}');

    final completedCodes = _completedMainNodeCodes;
    final flat = <Map<String, dynamic>>[];
    final seen = <String>{};

    void walk(dynamic raw) {
      Map<String, dynamic>? map;
      if (raw is Map) {
        map = Map<String, dynamic>.from(raw);
      } else {
        try {
          final dynamic fn = raw.toJson;
          if (fn is Function) {
            final dynamic data = fn();
            if (data is Map) map = Map<String, dynamic>.from(data);
          }
        } catch (_) {}
      }
      if (map == null) return;
      final code = (map['code'] ?? '').toString().trim();
      final name = (map['name'] ?? '').toString().trim();
      final deleted = map['deleted'] == true;
      if (!deleted && code.isNotEmpty && code != _currentMainNodeCode) {
        final disabled = _isNodeCompleted(map, code, completedCodes);
        if (seen.add(code)) {
          flat.add({
            'code': code,
            'name': name,
            'displayName': disabled ? '$name-已完成' : name,
            'disabled': disabled,
          });
        }
      }
      final children = map['childList'] ?? map['children'];
      if (children is List) {
        for (final child in children) {
          walk(child);
        }
      }
    }

    for (final row in rows) {
      walk(row);
    }
    return flat;
  }

  bool _isNodeCompleted(
      Map<String, dynamic> row, String code, Set<String> completedCodes) {
    if (completedCodes.contains(code)) return true;
    final name = (row['name'] ?? '').toString().trim();
    if (name.isNotEmpty && _statusCompletedMainNames.contains(name)) return true;
    final state =
        (row['state'] ?? row['nodeState'] ?? row['statusName'] ?? '').toString();
    if (state.trim() == '2' ||
        state.contains('完成') ||
        state.contains('完工')) {
      return true;
    }
    return false;
  }

  Future<void> _loadMainNodes() async {
    setState(() {
      _nodesLoading = true;
      _nodesError = false;
      _nextMainNodeOptions = [];
      _nextMainNodeSelected = null;
    });
    try {
      final procCode = _repairProcCode;
      final query = <String, dynamic>{
        'pageNum': 0,
        'pageSize': 0,
        'trainEntryCode': _trainEntryCode,
      };
      if (procCode.isNotEmpty) query['repairProcCode'] = procCode;
      var list = await _queryMainNodes(query);
      if (list.isEmpty && procCode.isNotEmpty && _trainStateDetails.isEmpty) {
        _logger.w('[转序通知单] 按修程 $procCode 未查到工序节点，改为全量查询');
        list = await _queryMainNodes({
          'pageNum': 0,
          'pageSize': 0,
          'trainEntryCode': _trainEntryCode,
        });
      }
      // 不再按 name 字母序乱排，保持后端原始工序先后顺序
      if (!mounted) return;
      setState(() {
        _nextMainNodeOptions = list;
        _nodesLoading = false;
        _nodesError = false;
      });
    } catch (e, st) {
      _logger.e('[转序通知单] 工序节点加载失败', e, st);
      if (!mounted) return;
      setState(() {
        _nodesLoading = false;
        _nodesError = true;
      });
    }
  }

  Future<void> _loadScheduleNodes(String mainNodeCode) async {
    setState(() {
      _scheduleLoading = true;
      _scheduleOptions = [];
      _scheduleSelected = null;
    });
    try {
      // 只用排程编辑接口（带 trainEntryCode），返回的是该机车真实的排程实例
      // 模板接口 / 主节点接口返回的是工序定义模板，后端查不到，会导致 save 报"目标排程节点不存在"
      var list = <Map<String, dynamic>>[];
      _logger.i('[转序通知单][REQ] getScheduleEditAndCompleteStatusByRepairMainNodeCode '
          '{repairMainNodeCode: $mainNodeCode, trainEntryCode: $_trainEntryCode}');
      final rows = await ProductApi()
          .getScheduleEditAndCompleteStatusByRepairMainNodeCode(
        queryParametrs: {
          'repairMainNodeCode': mainNodeCode,
          'trainEntryCode': _trainEntryCode,
        },
      );
      _logger.i('[转序通知单][RAWROWS] 排程编辑接口返回 ${rows.length} 条');
      // 保存原始行，提交时反查选中节点真实字段
      _scheduleRawRows = rows;
      for (var i = 0; i < rows.length && i < 2; i++) {
        final row = rows[i];
        _logger.i('[转序通知单][RAWROWS#$i] keys=${row.keys.toList()}');
        _logger.i('[转序通知单][RAWROWS#$i] 全部=${row.map((k, v) => MapEntry(k.toString(), v?.toString()))}');
      }
      list = _normalizeScheduleRows(rows);
      _logger.i('[转序通知单][RES] 排程节点(排程编辑) ${list.length} 个');

      list.sort((a, b) {
        final sa = a['sort'] is num ? (a['sort'] as num).toInt() : 0;
        final sb = b['sort'] is num ? (b['sort'] as num).toInt() : 0;
        return sa.compareTo(sb);
      });
      if (!mounted) return;
      final enabled = list.where((e) => e['disabled'] != true).toList();
      setState(() {
        _scheduleOptions = list;
        _scheduleSelected = enabled.length == 1 ? enabled.first : null;
        _scheduleLoading = false;
      });
      if (list.isEmpty) {
        showToast('该工序节点下暂无可转入的排程节点');
      } else if (enabled.isEmpty) {
        showToast('该工序节点下的排程节点均已完成，无可转入项');
      }
    } catch (e, st) {
      _logger.e('[转序通知单] 排程节点加载失败', e, st);
      if (!mounted) return;
      setState(() => _scheduleLoading = false);
    }
  }

  List<Map<String, dynamic>> _normalizeScheduleRows(dynamic raw) {
    dynamic data = raw;
    if (data is Map) {
      data = data['rows'] ??
          data['records'] ??
          data['data'] ??
          data['list'] ??
          data;
      if (data is Map) {
        final lists = data.values.whereType<List>().toList();
        if (lists.length == 1) data = lists.first;
      }
    }
    if (data is! List) return [];
    final list = <Map<String, dynamic>>[];
    final seen = <String>{};
    // 诊断：32 位十六进制 code 的正则，找出每行里所有像 code 的字段
    final codeRe = RegExp(r'^[0-9a-fA-F]{32}$');
    for (final e in data) {
      if (e is! Map) continue;
      final row = Map<String, dynamic>.from(e);
      // 诊断：打印这一行里所有值为 32 位 code 的字段（字段名=值）
      final codeFields = <String>[];
      row.forEach((k, v) {
        final s = v?.toString() ?? '';
        if (codeRe.hasMatch(s)) codeFields.add('$k=$s');
      });
      _logger.i('[转序通知单][字段诊断] 节点「${row['scheduleNodeName'] ?? row['name'] ?? '?'}」 '
          '32位code字段=[${codeFields.join(', ')}]');
      final code = (row['nodeCode'] ??
              row['scheduleNodeCode'] ??
              row['schedleNodeCode'] ??
              row['mainNodeScheduleNodeCode'] ??
              row['mainNodeSchedleNodeCode'] ??
              row['code'] ??
              '')
          .toString()
          .trim();
      final name = (row['scheduleNodeName'] ??
              row['schedleNodeName'] ??
              row['mainNodeSchedleNodeName'] ??
              row['nodeName'] ??
              row['name'] ??
              '')
          .toString()
          .trim();
      if (code.isEmpty || name.isEmpty || !seen.add(code)) continue;
      final start = (row['planStartTime'] ??
              row['theoreticStartTime'] ??
              row['startTime'] ??
              '')
          .toString();
      final end = (row['planEndTime'] ??
              row['theoreticEndTime'] ??
              row['endTime'] ??
              '')
          .toString();
      final timeText = _timeRangeText(start, end);
      final sortRaw = row['sort'] ?? row['orderNum'] ?? row['seq'];
      // 说明：排程节点 realNodeStatus === 1 表示已完成，不可转入
      final statusRaw = row['realNodeStatus'];
      final disabled = statusRaw == 1 || statusRaw?.toString() == '1';
      list.add({
        'code': code,
        'displayName': disabled ? '$name-已完成' : name,
        'scheduleNodeName': name,
        'timeText': timeText,
        'disabled': disabled,
        'realNodeStatus': statusRaw,
        'sort': sortRaw is num
            ? sortRaw.toInt()
            : int.tryParse(sortRaw?.toString() ?? '') ?? 0,
        // 保留接口原始 code / nodeCode，便于日志确认取的是哪个
        'instanceCode': (row['code'] ?? '').toString(),
        'nodeCode': (row['nodeCode'] ?? '').toString(),
        // 保留接口原始返回的所有字段，便于定位 scheduleNodeCode 真实来源
        '_raw': row.map((k, v) => MapEntry(k.toString(), v?.toString())),
      });
    }
    return list;
  }

  String _timeRangeText(String startRaw, String endRaw) {
    String fmt(String v) {
      final raw = v.trim();
      if (raw.isEmpty || raw == 'null') return '';
      try {
        final dt = DateTime.parse(raw);
        return DateFormat('MM-dd HH:mm').format(dt);
      } catch (_) {
        return raw;
      }
    }

    final start = fmt(startRaw);
    final end = fmt(endRaw);
    if (start.isEmpty) return end;
    if (end.isEmpty) return start;
    return '$start ~ $end';
  }

  // ===== 签收组 / 签收人 =====

  Future<void> _loadGroups() async {
    setState(() => _loadingGroups = true);
    try {
      final raw = await ProductApi().getShuntingReceiveGroup(queryParametrs: {
        'shuntingType': 8,
        'pageNum': 0,
        'pageSize': 0,
      });
      final rows = raw is List ? raw : const [];
      final options = <Map<String, dynamic>>[];
      for (final r in rows) {
        if (r is! Map) continue;
        final row = Map<String, dynamic>.from(r);
        String name = '';
        for (final k in [
          'name',
          'displayText',
          'groupName',
          'receiveGroupName',
          'shuntingGroupName'
        ]) {
          final v = row[k];
          if (v != null && v.toString().trim().isNotEmpty) {
            name = v.toString().trim();
            break;
          }
        }
        if (name.isEmpty) continue;
        row['displayText'] = name;
        options.add(row);
      }
      _logger.i('[转序通知单][RES] 签收组 ${options.length} 个');
      if (!mounted) return;
      setState(() {
        _groupOptions = options;
        _loadingGroups = false;
      });
    } catch (e, st) {
      _logger.e('[转序通知单] 签收组加载失败', e, st);
      if (!mounted) return;
      setState(() {
        _groupOptions = [];
        _loadingGroups = false;
      });
    }
  }

  int? _toId(dynamic v) => int.tryParse(v?.toString().trim() ?? '');

  String _toText(dynamic v) => v == null ? '' : v.toString().trim();

  /// 角色用户的 deptId 可能挂在「班组」节点上，而页面把签收信息拆成
  /// 车间（部门）+ 班组两个下拉框。这里按部门树把用户所属节点还原成
  /// 对应的车间和班组，避免班组名称显示在车间框里、班组框为空。
  Future<Map<String, dynamic>?> _resolveSigneeDeptTeam(
    Map<String, dynamic> user,
  ) async {
    if (_deptList.isEmpty) await _loadDepts();
    final userDeptId = _toId(user['deptId']);

    // 1. 直接命中车间节点
    if (userDeptId != null) {
      for (final dept in _deptList) {
        if (_toId(dept['deptId']) == userDeptId) {
          return {
            'signDept': Map<String, dynamic>.from(dept),
            'signTeam': null,
          };
        }
      }
      // 2. 命中某个车间下的班组节点 → 车间取父级，班组取该节点
      for (final dept in _deptList) {
        final deptId = _toId(dept['deptId']);
        if (deptId == null) continue;
        await _loadTeamsForDept(deptId);
        final teams = _teamsByDeptId[deptId] ?? const <Map<String, dynamic>>[];
        for (final team in teams) {
          if (_toId(team['deptId']) == userDeptId) {
            return {
              'signDept': Map<String, dynamic>.from(dept),
              'signTeam': Map<String, dynamic>.from(team),
            };
          }
        }
      }
    }

    // 3. 兜底：部门树未匹配到 deptId 时，用部门全名的层级做名称匹配
    final fullName = _toText(user['deptFullName']).isNotEmpty
        ? _toText(user['deptFullName'])
        : _toText(user['deptName']);
    final parts = fullName
        .split('/')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.isEmpty) return null;

    final teamName = parts.last;
    final deptName = parts.length >= 2 ? parts[parts.length - 2] : '';
    Map<String, dynamic>? dept;
    for (final d in _deptList) {
      if ((deptName.isNotEmpty && _toText(d['deptName']) == deptName) ||
          _toId(d['deptId']) == userDeptId) {
        dept = Map<String, dynamic>.from(d);
        break;
      }
    }
    if (dept == null) return null;

    Map<String, dynamic>? team;
    final deptId = _toId(dept['deptId']);
    if (deptId != null && teamName != _toText(dept['deptName'])) {
      await _loadTeamsForDept(deptId);
      final teams = _teamsByDeptId[deptId] ?? const <Map<String, dynamic>>[];
      for (final t in teams) {
        if (_toText(t['deptName']) == teamName ||
            _toId(t['deptId']) == userDeptId) {
          team = Map<String, dynamic>.from(t);
          break;
        }
      }
    }
    return {'signDept': dept, 'signTeam': team};
  }

  Future<void> _applyGroupsToSignees(List<Map<String, dynamic>> groups) async {
    // 合并所有选中签收组的明细，再统一查询人员并按用户去重回填
    final allItems = <dynamic>[];
    for (final g in groups) {
      final items = g['shuntingReceiveGroupItemList'];
      if (items is List) allItems.addAll(items);
    }
    if (allItems.isEmpty) {
      if (!mounted) return;
      setState(() {
        _signeeList
          ..clear()
          ..add({
            'signDept': null,
            'signTeam': null,
            'signUsers': <Map<String, dynamic>>[]
          });
      });
      showToast('该签收组未配置签收角色，请手动选择');
      return;
    }
    setState(() => _loadingSignees = true);
    try {
      final roleIdSet = <int>{};
      final items = allItems;
      for (final item in items) {
        if (item is! Map) continue;
        for (final key in const ['roleId', 'id']) {
          final id = int.tryParse((item[key] ?? '').toString());
          if (id != null) roleIdSet.add(id);
        }
      }
      if (roleIdSet.isEmpty) {
        setState(() => _loadingSignees = false);
        showToast('签收组未配置有效的签收角色');
        return;
      }
      final res = await ProductApi()
          .getVUserRolePostDetailListByRoleIdList(roleIdSet.toList());
      _logger.i('[转序通知单][RES] 签收角色用户 keys='
          '${res is Map ? res.keys.toList() : res.runtimeType}');
      if (_deptList.isEmpty) await _loadDepts();

      final nextRows = <Map<String, dynamic>>[];
      final seenUserIds = <String>{};
      for (final item in items) {
        if (item is! Map) continue;
        // 兼容签收组明细里 id / roleId 两种角色标识
        final ids = <int>{};
        for (final key in const ['roleId', 'id']) {
          final id = int.tryParse((item[key] ?? '').toString());
          if (id != null) ids.add(id);
        }
        final roleUsers = <dynamic>[];
        for (final roleId in ids) {
          dynamic users;
          if (res is Map) {
            users = res[roleId] ?? res['$roleId'];
          } else if (res is List) {
            users = res
                .whereType<Map>()
                .where((u) => u['roleId']?.toString() == '$roleId')
                .toList();
          }
          if (users is List) roleUsers.addAll(users);
        }
        for (final u in roleUsers) {
          if (u is! Map) continue;
          final user = Map<String, dynamic>.from(u);
          final uid = (user['userId'] ?? user['id'] ?? '').toString();
          if (uid.isNotEmpty && seenUserIds.contains(uid)) continue;
          if (uid.isNotEmpty) seenUserIds.add(uid);
          final relation = await _resolveSigneeDeptTeam(user);
          Map<String, dynamic>? signDept;
          Map<String, dynamic>? signTeam;
          if (relation != null) {
            signDept = relation['signDept'] as Map<String, dynamic>?;
            signTeam = relation['signTeam'] as Map<String, dynamic>?;
          } else {
            // 部门树匹配不到时退回用户自带部门信息，保证签收人仍可提交
            final deptId = user['deptId'];
            final deptName =
                (user['deptName'] ?? user['deptFullName'] ?? '').toString();
            signDept = deptId == null
                ? null
                : {'deptId': deptId, 'deptName': deptName};
          }
          _logger.i('[转序通知单] 签收回填 userId=$uid deptId=${user['deptId']} '
              'deptName=${_toText(user['deptName'])} '
              'deptFullName=${_toText(user['deptFullName'])} => '
              '车间=${_toText(signDept?['deptName'])}(id=${_toId(signDept?['deptId'])}) '
              '班组=${_toText(signTeam?['deptName'])}(id=${_toId(signTeam?['deptId'])})');
          nextRows.add({
            'signDept': signDept,
            'signTeam': signTeam,
            'signUsers': <Map<String, dynamic>>[user],
          });
        }
      }
      if (!mounted) return;
      setState(() {
        if (nextRows.isNotEmpty) {
          _signeeList
            ..clear()
            ..addAll(nextRows);
        } else {
          _signeeList
            ..clear()
            ..add({
              'signDept': null,
              'signTeam': null,
              'signUsers': <Map<String, dynamic>>[]
            });
        }
        _loadingSignees = false;
      });
      if (nextRows.isEmpty) {
        showToast('该签收组下未查询到签收人，请手动选择');
      }
    } catch (e, st) {
      _logger.e('[转序通知单] 签收人生成失败', e, st);
      if (!mounted) return;
      setState(() => _loadingSignees = false);
    }
  }

  Future<void> _loadDepts() async {
    if (_loadingDept || _deptList.isNotEmpty) return;
    setState(() => _loadingDept = true);
    try {
      final res = await ProductApi().getDeptTreeByParentIdList(
        queryParametrs: {'parentIdList': 101},
      );
      final list = <Map<String, dynamic>>[];
      if (res is List && res.isNotEmpty) {
        final children = res.first['children'];
        if (children is List) {
          for (final e in children) {
            if (e is Map) list.add(Map<String, dynamic>.from(e));
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _deptList = list;
        _loadingDept = false;
      });
    } catch (e, st) {
      _logger.e('[转序通知单] 部门加载失败', e, st);
      if (!mounted) return;
      setState(() => _loadingDept = false);
    }
  }

  Future<void> _loadTeamsForDept(int deptId) async {
    if (_teamsByDeptId.containsKey(deptId)) return;
    try {
      final res = await ProductApi().getDeptTreeByParentIdList(
        queryParametrs: {'parentIdList': deptId},
      );
      final teams = <Map<String, dynamic>>[];
      if (res is List && res.isNotEmpty) {
        final children = res.first['children'];
        if (children is List) {
          for (final e in children) {
            if (e is Map) teams.add(Map<String, dynamic>.from(e));
          }
        }
      }
      if (!mounted) return;
      setState(() => _teamsByDeptId[deptId] = teams);
    } catch (e) {
      _logger.e('[转序通知单] 班组加载失败: $e');
    }
  }

  Future<void> _loadUsersForDept(int deptId) async {
    if (_usersByDeptId.containsKey(deptId)) return;
    try {
      final res = await ProductApi()
          .getUserListByDeptId(queryParametrs: {'deptId': deptId});
      final users = <Map<String, dynamic>>[];
      if (res is Map && res['rows'] is List) {
        for (final u in res['rows']) {
          if (u is Map) users.add(Map<String, dynamic>.from(u));
        }
      } else if (res is List) {
        for (final u in res) {
          if (u is Map) users.add(Map<String, dynamic>.from(u));
        }
      }
      if (!mounted) return;
      setState(() => _usersByDeptId[deptId] = users);
    } catch (e) {
      _logger.e('[转序通知单] 用户加载失败: $e');
    }
  }

  // ===== 选择器 =====

  Future<Map<String, dynamic>?> _picker({
    required String title,
    required List<Map<String, dynamic>> items,
    required String labelKey,
    String? selectedValue,
    String? selectedKey,
  }) async {
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        String query = '';
        return Container(
          height: MediaQuery.of(ctx).size.height * 0.72,
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          ),
          child: StatefulBuilder(
            builder: (context, setSheetState) {
              final filtered = items.where((e) {
                final label = (e[labelKey] ?? '').toString();
                return label.toLowerCase().contains(query.toLowerCase());
              }).toList();
              return Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD1D5DB),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: _text,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close, size: 20),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: '搜索',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        isDense: true,
                        filled: true,
                        fillColor: _fieldBg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (v) => setSheetState(() => query = v),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text('暂无可选项',
                                style: TextStyle(color: _subText)),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 4),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const Divider(
                                height: 1, color: Color(0xFFF3F4F6)),
                            itemBuilder: (context, index) {
                              final item = filtered[index];
                              final disabled = item['disabled'] == true;
                              final isSelected = !disabled &&
                                  selectedValue != null &&
                                  (selectedKey == null
                                      ? item['code']?.toString() ==
                                          selectedValue
                                      : item[selectedKey]?.toString() ==
                                          selectedValue);
                              return ListTile(
                                dense: true,
                                enabled: !disabled,
                                title: Text(
                                  (item[labelKey] ?? '').toString(),
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: disabled
                                        ? const Color(0xFFB0B7C3)
                                        : isSelected
                                            ? _primary
                                            : _text,
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                                trailing: disabled
                                    ? const Text(
                                        '不可选择',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFFB0B7C3)),
                                      )
                                    : isSelected
                                        ? const Icon(Icons.check_circle,
                                            color: _primary, size: 20)
                                        : null,
                                onTap: disabled
                                    ? () => showToast('该节点已完成，不可选择')
                                    : () => Navigator.pop(context, item),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  String _groupKey(Map<String, dynamic> g) =>
      (g['id'] ?? g['code'] ?? g['groupId'] ?? g['displayText'] ?? '')
          .toString();

  // 多选搜索弹窗：可搜索查询、勾选增加 / 取消减少，确定后回填
  Future<List<Map<String, dynamic>>?> _multiPicker({
    required String title,
    required List<Map<String, dynamic>> items,
    required String labelKey,
    required Set<String> selectedKeys,
  }) async {
    return showModalBottomSheet<List<Map<String, dynamic>>>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        String query = '';
        final tempSelected = Set<String>.from(selectedKeys);
        return Container(
          height: MediaQuery.of(ctx).size.height * 0.78,
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          ),
          child: StatefulBuilder(
            builder: (context, setSheetState) {
              final filtered = items.where((e) {
                final label = (e[labelKey] ?? '').toString();
                return label.toLowerCase().contains(query.toLowerCase());
              }).toList();
              return Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD1D5DB),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: _text,
                            ),
                          ),
                        ),
                        Text(
                          '已选 ${tempSelected.length} 项',
                          style: const TextStyle(
                              fontSize: 12, color: _primary),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close, size: 20),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: '搜索',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        isDense: true,
                        filled: true,
                        fillColor: _fieldBg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (v) => setSheetState(() => query = v),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text('暂无可选项',
                                style: TextStyle(color: _subText)),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const Divider(
                                height: 1, color: Color(0xFFF3F4F6)),
                            itemBuilder: (context, index) {
                              final item = filtered[index];
                              final key = _groupKey(item);
                              final checked = tempSelected.contains(key);
                              return CheckboxListTile(
                                dense: true,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                value: checked,
                                activeColor: _primary,
                                title: Text(
                                  (item[labelKey] ?? '').toString(),
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: checked ? _primary : _text,
                                    fontWeight: checked
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                                onChanged: (v) {
                                  setSheetState(() {
                                    if (v == true) {
                                      tempSelected.add(key);
                                    } else {
                                      tempSelected.remove(key);
                                    }
                                  });
                                },
                              );
                            },
                          ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(
                          top: BorderSide(color: Color(0xFFF0F0F0))),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('取消'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _primary,
                            ),
                            onPressed: () {
                              final picked = items
                                  .where((e) =>
                                      tempSelected.contains(_groupKey(e)))
                                  .toList();
                              Navigator.pop(ctx, picked);
                            },
                            child: const Text('确定'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _pickGroup() async {
    if (_loadingGroups) return;
    if (_groupOptions.isEmpty) {
      showToast('暂无签收组可选');
      return;
    }
    final picked = await _picker(
      title: '选择签收组',
      items: _groupOptions,
      labelKey: 'displayText',
      selectedKey: 'code',
      selectedValue: (_selectedGroup?['code'] ?? '').toString(),
    );
    if (picked == null || !mounted) return;
    setState(() => _selectedGroup = picked);
    await _applyGroupsToSignees([picked]);
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _planStartTime.isBefore(now) ? now : _planStartTime,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
      locale: const Locale('zh', 'CN'),
      helpText: '选择计划转入日期',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_planStartTime),
      helpText: '选择计划转入时间',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (time == null || !mounted) return;
    setState(() {
      _planStartTime =
          DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  // ===== 提交 =====

  Future<void> _confirmSubmit() async {
    if (!_validate()) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Text('确认下发转序通知单'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              _confirmLine('车型', _typeName, '车号', _trainNumText),
              _confirmLine('修程', _repairProcName, '修次', _repairTimes),
              _confirmLine('停留位置', _stopLocationDisplay, '股道号', _trackNum),
              const SizedBox(height: 10),
              _confirmLine('当前工序', _currentMainNodeName, '', ''),
              _confirmLine(
                  '转入工序',
                  (_nextMainNodeSelected?['displayName'] ?? '').toString(),
                  '转入排程',
                  (_scheduleSelected?['scheduleNodeName'] ?? '').toString()),
              _confirmLine(
                  '计划转入时间',
                  DateFormat('yyyy-MM-dd HH:mm').format(_planStartTime),
                  '',
                  ''),
              const SizedBox(height: 10),
              const Text('签收人',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _text)),
              const SizedBox(height: 6),
              ..._signeeList.map((row) {
                final dept = (row['signDept'] as Map?)?['deptName'] ?? '';
                final team = (row['signTeam'] as Map?)?['deptName'] ?? '';
                final users = (row['signUsers'] as List?)
                        ?.whereType<Map>()
                        .map((u) =>
                            (u['nickName'] ?? u['userName'] ?? '').toString())
                        .join('、') ??
                    '';
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    '${dept.isEmpty ? '' : '$dept'}${team.isEmpty ? '' : ' / $team'}$users',
                    style: const TextStyle(fontSize: 12.5, color: _subText),
                  ),
                );
              }),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消', style: TextStyle(color: _subText)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认下发',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await _submit();
  }

  Widget _confirmLine(String k1, String v1, String k2, String v2) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _confirmCell(k1, v1),
          if (k2.isNotEmpty) ...[
            const SizedBox(width: 16),
            _confirmCell(k2, v2),
          ],
        ],
      ),
    );
  }

  Widget _confirmCell(String k, String v) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k,
              style: const TextStyle(
                  fontSize: 11.5, color: _subText, height: 1.3)),
          const SizedBox(height: 1),
          Text(v.isEmpty ? '-' : v,
              style: const TextStyle(
                  fontSize: 13, color: _text, fontWeight: FontWeight.w500),
              maxLines: 2,
              overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }

  bool _validate() {
    if (_trainEntryCode.isEmpty) {
      showToast('缺少机车入段编码');
      return false;
    }
    if (_currentMainNodeCode.isEmpty) {
      showToast('未获取到当前工序节点，请确认该机车已在检修进度中分工序');
      return false;
    }
    if (_nextMainNodeSelected == null) {
      showToast('请选择转入工序节点');
      return false;
    }
    if (_nextMainNodeSelected?['disabled'] == true) {
      showToast('该工序节点已完成，不可转入');
      return false;
    }
    if (_scheduleSelected == null) {
      showToast('请选择转入排程节点');
      return false;
    }
    if (_scheduleSelected?['disabled'] == true) {
      showToast('该排程节点已完成，不可转入');
      return false;
    }
    for (int i = 0; i < _signeeList.length; i++) {
      final users = (_signeeList[i]['signUsers'] as List?) ?? const [];
      if (users.isEmpty) {
        showToast('第${i + 1}行签收人未选择');
        return false;
      }
    }
    return true;
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      final nextMainName =
          (_nextMainNodeSelected?['name'] ?? '').toString().trim();
      final scheduleName =
          (_scheduleSelected?['scheduleNodeName'] ?? '').toString().trim();

      final noticeList = <Map<String, dynamic>>[];
      final seenKeys = <String>{};
      for (final row in _signeeList) {
        final dept = row['signDept'] as Map?;
        final team = row['signTeam'] as Map?;
        final users =
            (row['signUsers'] as List?)?.whereType<Map>().toList() ?? [];
        for (final user in users) {
          final uid = user['userId'] ?? user['id'];
          final uname =
              (user['nickName'] ?? user['userName'] ?? user['name'] ?? '')
                  .toString();
          final key = '${uid}_$uname';
          if (!seenKeys.add(key)) continue;
          noticeList.add({
            'applyUserId': _userId,
            'applyUserName': _userName,
            'auditDeptId': dept?['deptId'],
            'auditDeptName': dept?['deptName'],
            'auditTeamId': team?['deptId'],
            'auditTeamName': team?['deptName'],
            'auditUserId': uid,
            'auditUserName': uname,
            'shuntingType': 8,
            'status': 0,
          });
        }
      }

      final payload = <String, dynamic>{
        'trainEntryCode': _trainEntryCode,
        'ends': widget.item.ends ?? '',
        'currentMainNodeCode': _currentMainNodeCode,
        'currentMainNodeName': _currentMainNodeName,
        'currentScheduleNodeCode': _currentScheduleNodeCode,
        'currentScheduleNodeName': _currentScheduleNodeName,
        'currentScheduleNodeComplete': _currentNodeComplete,
        'nextMainNodeCode': _nextMainNodeSelected?['code'],
        'nextMainNodeName': nextMainName,
        'scheduleNodeCode': _scheduleSelected?['code'],
        'scheduleNodeName': scheduleName,
        'changeType': '$nextMainName作业通知单',
        'planStartTime':
            DateFormat('yyyy-MM-dd HH:mm:ss').format(_planStartTime),
        'reportUserId': _userId,
        'reportUserName': _userName,
        // 对齐 Web 端：补齐机车/机型字段
        'trainCode': widget.item.trainNumCode ?? '',
        'trainName': widget.item.trainNum ?? '',
        'trainNum': widget.item.trainNum ?? '',
        'trainNumCode': widget.item.trainNumCode ?? '',
        'typeCode': widget.item.typeCode ?? '',
        'typeName': widget.item.typeName ?? '',
        'shuntingNoticeList': noticeList,
      };

      // 诊断：打印 scheduleSelected 原始 Map 所有键值
      _logger.i('[转序通知单][提交诊断] _scheduleSelected 原始Map='
          '${_scheduleSelected?.map((k, v) => MapEntry(k.toString(), v?.toString()))}');
      // 诊断：打印该排程节点接口返回的全部原始字段（找 scheduleNodeCode 真实来源）
      // 优先用 _scheduleSelected 里自带的 _raw，没有就从 _scheduleRawRows 反查
      dynamic raw = _scheduleSelected?['_raw'];
      if (raw == null) {
        final selCode = _scheduleSelected?['code']?.toString();
        final hit = _scheduleRawRows.firstWhere(
          (r) => r.values.any((v) => v?.toString() == selCode),
          orElse: () => <String, dynamic>{},
        );
        raw = hit.map((k, v) => MapEntry(k.toString(), v?.toString()));
      }
      _logger.i('[转序通知单][提交诊断] 排程节点接口原始字段=$raw');
      // 诊断：选中节点的 32 位 code 候选字段
      if (raw is Map) {
        final cands = <String>[];
        final re = RegExp(r'^[0-9a-fA-F]{32}$');
        raw.forEach((k, v) {
          if (re.hasMatch(v?.toString() ?? '')) cands.add('$k=$v');
        });
        _logger.i('[转序通知单][提交诊断] 选中节点32位code候选=[${cands.join(', ')}]');
      }
      _logger.i('[转序通知单][REQ] /dispatch/changeMainNodeShunting/save');
      // 逐字段打印，每一行都带 [转序通知单] 前缀，方便控制台搜索，和 Web 端截图逐行比对
      _logger.i('[转序通知单][payload] trainEntryCode=${payload['trainEntryCode']}');
      _logger.i('[转序通知单][payload] ends=${payload['ends']}');
      _logger.i('[转序通知单][payload] currentMainNodeCode=${payload['currentMainNodeCode']}');
      _logger.i('[转序通知单][payload] currentMainNodeName=${payload['currentMainNodeName']}');
      _logger.i('[转序通知单][payload] currentScheduleNodeCode=${payload['currentScheduleNodeCode']}');
      _logger.i('[转序通知单][payload] currentScheduleNodeName=${payload['currentScheduleNodeName']}');
      _logger.i('[转序通知单][payload] currentScheduleNodeComplete=${payload['currentScheduleNodeComplete']}');
      _logger.i('[转序通知单][payload] nextMainNodeCode=${payload['nextMainNodeCode']}');
      _logger.i('[转序通知单][payload] nextMainNodeName=${payload['nextMainNodeName']}');
      _logger.i('[转序通知单][payload] scheduleNodeCode=${payload['scheduleNodeCode']}');
      _logger.i('[转序通知单][payload] scheduleNodeName=${payload['scheduleNodeName']}');
      _logger.i('[转序通知单][payload] changeType=${payload['changeType']}');
      _logger.i('[转序通知单][payload] planStartTime=${payload['planStartTime']}');
      _logger.i('[转序通知单][payload] reportUserId=${payload['reportUserId']}');
      _logger.i('[转序通知单][payload] reportUserName=${payload['reportUserName']}');
      _logger.i('[转序通知单][payload] trainCode=${payload['trainCode']}');
      _logger.i('[转序通知单][payload] trainName=${payload['trainName']}');
      _logger.i('[转序通知单][payload] trainNum=${payload['trainNum']}');
      _logger.i('[转序通知单][payload] trainNumCode=${payload['trainNumCode']}');
      _logger.i('[转序通知单][payload] typeCode=${payload['typeCode']}');
      _logger.i('[转序通知单][payload] typeName=${payload['typeName']}');
      _logger.i('[转序通知单][payload] shuntingNoticeList=${noticeList.length} 人');

      final res = await ProductApi()
          .saveChangeMainNodeShunting(queryParametrs: payload);
      if (!mounted) return;
      if (!_isSuccess(res)) {
        showToast('下发失败: ${_errorText(res)}');
        return;
      }
      // 先 pop 页面再弹 toast，避免 toast 的动画更新落在即将被 dispose 的 overlay 上
      // （SmartDialog 挂在根 overlay，pop 后 toast 仍会显示在上一页）
      Navigator.pop(context, true);
      showToast('转序通知单已下发');
    } catch (e, st) {
      _logger.e('[转序通知单] 下发异常', e, st);
      if (mounted) showToast('下发异常: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  bool _isSuccess(dynamic res) {
    if (res == true) return true;
    if (res is! Map) return false;
    final outerCode = res['code']?.toString() ?? '';
    final inner = res['data'];
    if (inner is Map) {
      final c = inner['code']?.toString() ?? '';
      // 后端编码规则：S_ 前缀=成功，E_ 前缀=失败
      if (c.isEmpty || c == '200' || c.startsWith('S_')) return true;
      if (inner['data'] == true) return true;
      return false;
    }
    if (inner == true) return true;
    return outerCode.isEmpty || outerCode == '200';
  }

  String _errorText(dynamic res) {
    if (res is Map) {
      final inner = res['data'];
      if (inner is Map) {
        final msg = inner['message'] ?? inner['msg'];
        if (msg != null && msg.toString().trim().isNotEmpty) {
          return msg.toString();
        }
      }
      final msg = res['message'] ?? res['msg'];
      if (msg != null && msg.toString().trim().isNotEmpty) return msg.toString();
    }
    return '未知错误';
  }

  // ===== UI =====

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18, color: _text),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          '下发转序通知单',
          style: TextStyle(
              fontSize: 17, fontWeight: FontWeight.w600, color: _text),
        ),
      ),
      body: _booting
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                _buildMainForm(),
              ],
            ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildMainForm() {
    final groupTotal = _signeeList.fold<int>(
      0,
      (sum, row) => sum + ((row['signUsers'] as List?)?.length ?? 0),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionCard(
          title: '车辆信息',
          icon: Icons.train_outlined,
          children: [
            _infoRow('车型', _typeName, '车号', _trainNumText),
            const SizedBox(height: 12),
            _infoRow('修程', _repairProcName, '修次', _repairTimes),
            const SizedBox(height: 12),
            _infoCell('停留位置', _stopLocationDisplay),
            const SizedBox(height: 12),
            _infoCell('股道号', _trackNum),
          ],
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: '转序节点',
          icon: Icons.route_outlined,
          children: [
            _nodeInfoRow('当前工序节点', _currentMainNodeName),
            const SizedBox(height: 10),
            _nodeInfoRow('当前排程节点', _currentScheduleNodeName),
            const SizedBox(height: 4),
            _switchRow(
              '当前节点已完成',
              _currentNodeComplete,
              (v) => setState(() => _currentNodeComplete = v),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(height: 1, color: _border),
            ),
            _fieldColumn(
              '转入工序节点',
              _selectBox(
                text: _nextMainNodeSelected == null
                    ? null
                    : (_nextMainNodeSelected!['displayName'] ?? '').toString(),
                hint: _nodesLoading ? '加载中...' : '请选择转入的目标工序节点',
                loading: _nodesLoading,
                onTap: _pickNextMainNode,
              ),
            ),
            const SizedBox(height: 12),
            _fieldColumn(
              '转入排程节点',
              _selectBox(
                text: _scheduleSelected == null
                    ? null
                    : (_scheduleSelected!['scheduleNodeName'] ?? '').toString(),
                hint: _scheduleLoading ? '加载中...' : '请选择转入的目标排程节点',
                loading: _scheduleLoading,
                onTap: _pickScheduleNode,
              ),
            ),
            if (_nodesError) ...[
              const SizedBox(height: 8),
              _buildErrorBanner(),
            ],
            const SizedBox(height: 12),
            _fieldColumn(
              '计划转入时间',
              _selectBox(
                text: DateFormat('yyyy-MM-dd HH:mm').format(_planStartTime),
                hint: '请选择时间',
                prefixIcon: Icons.access_time,
                onTap: _pickDateTime,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: '签收信息',
          icon: Icons.groups_2_outlined,
          trailing: _pill(groupTotal == 0 ? '未选择' : '$groupTotal 人'),
          children: [
            _fieldColumn(
              '签收组',
              _selectBox(
                text: (_selectedGroup?['displayText'] ?? '').toString(),
                hint: _loadingGroups ? '加载中...' : '请选择签收组',
                loading: _loadingGroups,
                onTap: _pickGroup,
              ),
            ),
            const SizedBox(height: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('签收人',
                    style: TextStyle(fontSize: 12.5, color: _subText)),
                const SizedBox(height: 6),
                if (_loadingSignees)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else
                  ..._signeeList.asMap().entries.map((entry) {
                    return _buildSigneeRow(entry.key, entry.value);
                  }),
                if (!_loadingSignees)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () {
                        setState(() {
                          _signeeList.add({
                            'signDept': null,
                            'signTeam': null,
                            'signUsers': <Map<String, dynamic>>[],
                          });
                        });
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: _primary,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.add_circle, size: 18),
                      label: const Text('添加签收人',
                          style: TextStyle(fontSize: 12.5)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSigneeRow(int index, Map<String, dynamic> signee) {
    final dept = signee['signDept'] as Map?;
    final team = signee['signTeam'] as Map?;
    final users =
        (signee['signUsers'] as List?)?.whereType<Map>().toList() ?? <Map>[];
    final userText = users
        .map((u) => (u['nickName'] ?? u['userName'] ?? '').toString())
        .where((e) => e.isNotEmpty)
        .join('、');
    final deptId = int.tryParse(dept?['deptId']?.toString() ?? '');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '签收人 ${index + 1}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: _subText,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (_signeeList.length > 1)
                GestureDetector(
                  onTap: () => setState(() => _signeeList.removeAt(index)),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      children: [
                        Icon(Icons.remove_circle_outline,
                            size: 15, color: _red),
                        SizedBox(width: 2),
                        Text('删除',
                            style: TextStyle(fontSize: 11, color: _red)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: _compactSelect(
                  text: (dept?['deptName'] ?? '').toString(),
                  hint: '部门',
                  onTap: () async {
                    await _loadDepts();
                    if (!mounted) return;
                    if (_deptList.isEmpty) {
                      showToast('暂无部门数据');
                      return;
                    }
                    final selected = await _picker(
                      title: '选择部门',
                      items: _deptList,
                      labelKey: 'deptName',
                      selectedValue: dept?['deptId']?.toString(),
                      selectedKey: 'deptId',
                    );
                    if (selected == null || !mounted) return;
                    setState(() {
                      signee['signDept'] = selected;
                      signee['signTeam'] = null;
                      signee['signUsers'] = <Map<String, dynamic>>[];
                    });
                    final id =
                        int.tryParse(selected['deptId']?.toString() ?? '');
                    if (id != null) await _loadTeamsForDept(id);
                  },
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _compactSelect(
                  text: (team?['deptName'] ?? '').toString(),
                  hint: '班组',
                  onTap: () async {
                    if (deptId == null) {
                      showToast('请先选择部门');
                      return;
                    }
                    await _loadTeamsForDept(deptId);
                    if (!mounted) return;
                    final teams = _teamsByDeptId[deptId] ?? [];
                    if (teams.isEmpty) {
                      showToast('该部门下暂无班组');
                      return;
                    }
                    final selected = await _picker(
                      title: '选择班组',
                      items: teams,
                      labelKey: 'deptName',
                      selectedValue: team?['deptId']?.toString(),
                      selectedKey: 'deptId',
                    );
                    if (selected == null || !mounted) return;
                    setState(() {
                      signee['signTeam'] = selected;
                      signee['signUsers'] = <Map<String, dynamic>>[];
                    });
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _compactSelect(
            text: userText,
            hint: '签收人',
            onTap: () async {
              final targetDeptId =
                  int.tryParse(team?['deptId']?.toString() ?? '') ?? deptId;
              if (targetDeptId == null) {
                showToast('请先选择部门或班组');
                return;
              }
              await _loadUsersForDept(targetDeptId);
              if (!mounted) return;
              final options = _usersByDeptId[targetDeptId] ?? [];
              if (options.isEmpty) {
                showToast('该部门下暂无用户');
                return;
              }
              final selected = await _picker(
                title: '选择签收人',
                items: options,
                labelKey: 'nickName',
                selectedValue:
                    users.isEmpty ? null : users.first['userId']?.toString(),
                selectedKey: 'userId',
              );
              if (selected == null || !mounted) return;
              setState(() {
                signee['signUsers'] = [selected];
              });
            },
          ),
        ],
      ),
    );
  }

  Future<void> _pickNextMainNode() async {
    if (_nodesLoading) return;
    if (_nextMainNodeOptions.isEmpty) {
      showToast(_nodesError ? '工序节点加载失败，请重试' : '无可转入的工序节点');
      return;
    }
    final selected = await _picker(
      title: '选择转入工序节点',
      items: _nextMainNodeOptions,
      labelKey: 'displayName',
      selectedValue: _nextMainNodeSelected?['code']?.toString(),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _nextMainNodeSelected = selected;
      _scheduleSelected = null;
      _scheduleOptions = [];
    });
    await _loadScheduleNodes((selected['code'] ?? '').toString());
  }

  Future<void> _pickScheduleNode() async {
    if (_scheduleLoading) return;
    if (_nextMainNodeSelected == null) {
      showToast('请先选择转入工序节点');
      return;
    }
    if (_scheduleOptions.isEmpty) {
      showToast('无可转入的排程节点');
      return;
    }
    final selected = await _picker(
      title: '选择转入排程节点',
      items: _scheduleOptions,
      labelKey: 'displayName',
      selectedValue: _scheduleSelected?['code']?.toString(),
    );
    if (selected == null || !mounted) return;
    setState(() => _scheduleSelected = selected);
  }

  Widget _buildBottomBar() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              SizedBox(
                width: 92,
                height: 40,
                child: ElevatedButton(
                  onPressed:
                      _submitting ? null : () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _red,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(5)),
                  ),
                  child: const Text('取消', style: TextStyle(fontSize: 14)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: ElevatedButton(
                    onPressed: _submitting ? null : _confirmSubmit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: const Color(0xFF93C5FD),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(5)),
                    ),
                    child: Text(
                      _submitting ? '下发中...' : '确认',
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoRow(String l1, String v1, String l2, String v2) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _infoCell(l1, v1)),
        const SizedBox(width: 10),
        Expanded(child: _infoCell(l2, v2)),
      ],
    );
  }

  Widget _infoCell(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 9),
          child: SizedBox(
            width: 76,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: _subText),
            ),
          ),
        ),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 36),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              color: _fieldBg,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: _border),
            ),
            child: Text(
              value.isEmpty ? '—' : value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: _text, height: 1.35),
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionCard({
    required String title,
    required IconData icon,
    required List<Widget> children,
    Widget? trailing,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 12,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 15,
                decoration: BoxDecoration(
                  color: _primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 7),
              Icon(icon, size: 16, color: _primary),
              const SizedBox(width: 5),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: _text,
                ),
              ),
              const Spacer(),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  Widget _nodeInfoRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: SizedBox(
            width: 92,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: _subText),
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            softWrap: true,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: _text,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }

  Widget _switchRow(
      String label, bool value, ValueChanged<bool> onChanged) {
    return Row(
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, color: _subText),
          ),
        ),
        Text(
          value ? '是' : '否',
          style: const TextStyle(fontSize: 13, color: _text),
        ),
        Switch(
          value: value,
          onChanged: onChanged,
          activeColor: _primary,
        ),
      ],
    );
  }

  Widget _pill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, color: _primary),
      ),
    );
  }

  Widget _fieldColumn(String label, Widget child) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12.5, color: _subText),
        ),
        const SizedBox(height: 5),
        child,
      ],
    );
  }

  Widget _selectBox({
    required String? text,
    required String hint,
    required VoidCallback onTap,
    bool loading = false,
    IconData? prefixIcon,
  }) {
    final empty = text == null || text.trim().isEmpty;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        constraints: const BoxConstraints(minHeight: 38),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        decoration: BoxDecoration(
          color: _fieldBg,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: _border),
        ),
        child: Row(
          children: [
            if (prefixIcon != null) ...[
              Icon(prefixIcon, size: 15, color: _subText),
              const SizedBox(width: 5),
            ],
            Expanded(
              child: Text(
                empty ? hint : text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: empty ? const Color(0xFFA3AAB5) : _text,
                ),
              ),
            ),
            const SizedBox(width: 4),
            if (loading)
              const SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              const Icon(Icons.keyboard_arrow_down,
                  size: 18, color: Color(0xFF9CA3AF)),
          ],
        ),
      ),
    );
  }

  Widget _compactSelect({
    required String text,
    required String hint,
    required VoidCallback onTap,
  }) {
    final empty = text.trim().isEmpty;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: _fieldBg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: _border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                empty ? hint : text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: empty ? const Color(0xFFA3AAB5) : _text,
                ),
              ),
            ),
            const Icon(Icons.keyboard_arrow_down,
                size: 15, color: Color(0xFF9CA3AF)),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, size: 15, color: Color(0xFFDC2626)),
          const SizedBox(width: 6),
          const Expanded(
            child: Text(
              '工序节点加载失败',
              style: TextStyle(fontSize: 12, color: Color(0xFFDC2626)),
            ),
          ),
          TextButton(
            onPressed: _nodesLoading ? null : _loadMainNodes,
            style: TextButton.styleFrom(
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('重试', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
