import 'package:flutter/material.dart';
import '../../index.dart';

import 'jt28_stage_dialogs.dart';

/// 机统28实际派工页面
/// 入口：消息中心调令列表 shuntingType=20（Jt28提报单），点击"查看"后跳转至此
class Jt28ActualDispatchPage extends StatefulWidget {
  final String code;
  final String trainEntryCode;
  /// 只读详情模式（机统28查询页进入时使用）：隐藏派工/编辑施修方案操作
  final bool readOnly;

  const Jt28ActualDispatchPage({
    Key? key,
    required this.code,
    required this.trainEntryCode,
    this.readOnly = false,
  }) : super(key: key);

  @override
  State<Jt28ActualDispatchPage> createState() => _Jt28ActualDispatchPageState();
}

class _Jt28ActualDispatchPageState extends State<Jt28ActualDispatchPage> {
  final _logger = AppLogger.logger;

  bool _loading = true;
  List<Map<String, dynamic>> _rows = [];
  final ScrollController _scrollController = ScrollController();

  // 车间树（用于弹窗里找班组）
  final List<Map<String, dynamic>> _deptTree = [];

  // ===== 细化状态 dispatchStatus（10-95，新口径）=====
  static const Map<int, String> _dispatchStatusMap = {
    10: '待技术科修程',
    20: '待安指派工',
    30: '待技术员修程',
    40: '待车间派工',
    50: '待领活',
    60: '待开工',
    65: '已开工',
    70: '待互检',
    80: '待专检',
    90: '已完成',
    95: '已放行',
  };

  // 配色：深饱和色 + 白字（避开亮黄 Accent，保证对比度）
  static const Map<int, Color> _dispatchStatusColor = {
    // 待处理（还没进车间）
    10: Color(0xFFD97706), // 琥珀深
    20: Color(0xFFB45309), // 琥珀更深
    30: Color(0xFFEA580C), // 橘红
    // 待派工/待领活（替代原亮黄）
    40: Color(0xFF0D9488), // 青绿
    50: Color(0xFF14B8A6), // 青绿稍浅
    // 待开工
    60: Color(0xFFC2410C), // 深橘
    // 执行中
    65: Color(0xFF2563EB), // 蓝
    70: Color(0xFF7C3AED), // 紫
    80: Color(0xFFDB2777), // 玫红
    // 终态
    90: Color(0xFF16A34A), // 深绿
    95: Color(0xFF059669), // 翠绿
  };

  // 状态只使用 dispatchStatus

  static const Map<int, String> _dispatchModeMap = {
    0: '车间派工',
    1: '安指派工',
    2: '自检自修',
    3: '车间派工',
  };

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _init();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    setState(() => _loading = true);
    await Future.wait([
      _loadDeptTree(),
      _loadList(),
    ]);
  }

  Future<void> _loadDeptTree() async {
    if (_deptTree.isNotEmpty) return;
    try {
      final res = await ProductApi().getDeptTreeByParentIdList(
        queryParametrs: {
          // 与 Web 端 deptList 一致：227,229~237 共 10 个车间
          'parentIdList': '227,229,230,231,232,233,234,235,236,237'
        },
      );
      if (res is List) {
        for (final e in res) {
          if (e is Map) _deptTree.add(Map<String, dynamic>.from(e));
        }
      }
      _logger.i('[EditNotice] deptTree 加载根节点数=${_deptTree.length} '
          '首个keys=${_deptTree.isNotEmpty ? _deptTree.first.keys.toList() : []} '
          '首个子节点数=${_deptTree.isNotEmpty && _deptTree.first['children'] is List ? (_deptTree.first['children'] as List).length : 0}');
    } catch (e) {
      debugPrint('_loadDeptTree fail: $e');
    }
  }

  Future<void> _loadList() async {
    try {
      setState(() => _loading = true);
      final res = await ProductApi().selectNotCompletedJt28(
        queryParametrs: {
          'code': widget.code,
          'trainEntryCode': widget.trainEntryCode,
          'pageNum': 1,
          'pageSize': 50,
        },
      );
      _logger.i('[Jt28ActualDispatch] 返回: $res');
      List<Map<String, dynamic>> rows = [];
      if (res is Map) {
        final rawRows = res['rows'];
        if (rawRows is List) {
          rows = rawRows
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
      // ===== 调试: 打印权限和每行 dispatchStatus =====
      final perms = Global.profile.permissions?.permissions ?? [];
      _logger.i('[Jt28ActualDispatch] 当前账号权限列表: $perms');
      for (var i = 0; i < rows.length; i++) {
        final r = rows[i];
        _logger.i('[Jt28ActualDispatch] 行$i dispatchStatus='
            '${r['dispatchStatus']}(${r['dispatchStatus']?.runtimeType}) '
            'dispatchStatusName=${r['dispatchStatusName']} '
            'deptId=${r['deptId']} team=${r['team']}');
      }
      // ==============================================
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e, st) {
      _logger.e('[Jt28ActualDispatch] 加载失败: $e', e, st);
      if (!mounted) return;
      setState(() => _loading = false);
      showToast('加载失败');
    }
  }

  void _onScroll() {
    // 暂不分页，一次全查
  }

  // ========== 弹窗入口 ==========

  bool _hasPerm(String perm) {
    final perms = Global.profile.permissions?.permissions;
    if (perms == null || perms.isEmpty) return false;
    return perms.contains(perm) || perms.contains('*:*:*');
  }

  /// 当前账号是否就是该记录的施修人（自检自修由本人派互检专检）
  bool _isSelfWorker(Map<String, dynamic> item) {
    final user = Global.profile.permissions?.user;
    final uid = '${user?.userId ?? ''}';
    final nick = user?.nickName ?? '';
    bool hit(dynamic raw, String target) {
      if (raw == null || target.isEmpty) return false;
      return '$raw'
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .contains(target);
    }

    return hit(item['repairPersonnel'], uid) ||
        hit(item['repairName'], nick);
  }

  /// 自检自修：派互检 / 专检
  void _openInspectionAssign(Map<String, dynamic> row) {
    if (widget.readOnly) return;
    showDialog(
      context: context,
      builder: (_) => Jt28InspectionAssignDialog(
        row: row,
        onSaved: () => _loadList(),
      ),
    );
  }

  /// 技术科填写技术方案（10 待技术科修程）
  void _openTechScheme(Map<String, dynamic> row) {
    if (widget.readOnly) return;
    showDialog(
      context: context,
      builder: (_) => Jt28TechSchemeDialog(
        row: row,
        onSaved: () => _loadList(),
      ),
    );
  }

  /// 安指派定责任车间（20 待安指派工）
  void _openAnzhi(Map<String, dynamic> row) {
    if (widget.readOnly) return;
    showDialog(
      context: context,
      builder: (_) => Jt28AnzhiDialog(
        row: row,
        onSaved: () => _loadList(),
      ),
    );
  }

  /// 派工弹窗
  void _openDispatchDialog(Map<String, dynamic> row) {
    if (widget.readOnly) return;
    showDialog(
      context: context,
      builder: (_) => Jt28DispatchDialog(
        row: row,
        deptTree: _deptTree,
        onSaved: () => _loadList(),
      ),
    );
  }

  /// 编辑施修方案弹窗
  void _openEditNoticeDialog(Map<String, dynamic> row) {
    if (widget.readOnly) return;
    showDialog(
      context: context,
      builder: (_) => _EditNoticeDialog(
        row: row,
        deptTree: _deptTree,
        onSaved: () => _loadList(),
      ),
    );
  }

  // ========== UI ==========

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.readOnly ? '机统28详情' : '机统28实际派工'),
        actions: [
          TextButton.icon(
            onPressed: _loadList,
            icon: const Icon(Icons.refresh, size: 18, color: Colors.black87),
            label: const Text('刷新', style: TextStyle(color: Colors.black87)),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _rows.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.inbox, size: 64, color: Colors.grey.shade300),
                      const SizedBox(height: 12),
                      Text('暂无数据',
                          style: TextStyle(fontSize: 16, color: Colors.grey.shade600)),
                    ],
                  ),
                )
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.all(8),
                  itemCount: _rows.length,
                  itemBuilder: (_, i) => _buildItemCard(_rows[i]),
                ),
    );
  }

  Widget _buildItemCard(Map<String, dynamic> item) {
    final trainType = item['trainType']?.toString() ?? '';
    final trainNum = item['trainNum']?.toString() ?? '';
    final ends = item['ends']?.toString() ?? '';
    final faultDesc = item['faultDescription']?.toString() ?? '';
    final jcNodeName = item['jcNodeName']?.toString() ?? '';
    final maintenanceNotice = item['maintenanceNotice']?.toString() ?? '';
    final deptName = item['deptName']?.toString() ?? '';
    final teamName = item['teamName']?.toString() ?? '';
    final riskLevel = item['riskLevel']?.toString() ?? '';
    final processMainNode = item['processMainNode']?.toString() ?? '';
    final scheduleNodeName = item['scheduleNodeName']?.toString() ?? '';
    final candidateUserNameList =
        item['candidateUserNameList']?.toString() ?? '';
    final mutualName = item['mutualName']?.toString() ?? '';
    final specialName = item['specialName']?.toString() ?? '';
    final repairNames = item['repairName']?.toString() ??
        item['repairUserName']?.toString() ??
        '';
    final assistantNames = item['assistantName']?.toString() ??
        item['assistName']?.toString() ??
        '';
    final reportTime = item['reportDate']?.toString() ??
        item['reportShowDate']?.toString() ??
        item['createdTime']?.toString() ??
        '';

    // 状态
    final dispatchStatusName = item['dispatchStatusName']?.toString() ?? '';
    final ds = item['dispatchStatus'];
    final dispatchStatus = ds is num
        ? ds.toInt()
        : int.tryParse(ds?.toString() ?? '') ?? -1;
    // 状态展示只取 dispatchStatus
    final statusLabel = dispatchStatusName.isNotEmpty
        ? dispatchStatusName
        : (_dispatchStatusMap[dispatchStatus] ?? '未知');
    final statusColor = _dispatchStatusColor[dispatchStatus] ?? Colors.grey;

    // 派工方式
    final dm = item['dispatchMode'];
    final dispatchMode = dm is num
        ? dm.toInt()
        : int.tryParse(dm?.toString() ?? '') ?? -1;
    final dispatchModeName = item['dispatchModeName']?.toString() ?? '';
    final modeLabel = dispatchModeName.isNotEmpty
        ? dispatchModeName
        : _dispatchModeMap[dispatchMode] ?? '';

    // 派工在 40 待车间派工、60 待开工 时可操作；50 待领活 不允许再派工
    final canDispatch = dispatchStatus == 40 || dispatchStatus == 60;
    // 编辑施修方案只在 30 待技术员修程 时显示
    final canEditNotice = dispatchStatus == 30;
    // 技术科填技术方案（安指派工路径的 10 待技术科修程）
    final canTechScheme = dispatchStatus == 10 &&
        (_hasPerm('jt28Dispatch:tech') || _hasPerm('jt28Dispatch:edit2'));
    // 安指派定责任车间（20 待安指派工）
    final canAnzhi = dispatchStatus == 20 &&
        (_hasPerm('jt28Dispatch:anzhi') || _hasPerm('jt28Dispatch:edit'));
    // 自检自修（待开工）：施修人本人可派互检/专检，无需车间派工权限
    final canAssignInspection = dispatchMode == 2 &&
        dispatchStatus == 60 &&
        (_hasPerm('jt28Dispatch:edit') || _isSelfWorker(item));

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$trainType $trainNum${ends.isNotEmpty ? ends : ''}',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: statusColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      statusLabel,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            if (modeLabel.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('派工方式: $modeLabel',
                    style: TextStyle(
                        fontSize: 12, color: Colors.grey.shade600)),
              ),
            const SizedBox(height: 8),
            if (faultDesc.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 70,
                      child: Text('故障现象:',
                          style: TextStyle(
                              fontSize: 13, color: Colors.grey.shade600)),
                    ),
                    Expanded(child: Text(faultDesc, style: const TextStyle(fontSize: 13))),
                  ],
                ),
              ),
            if (jcNodeName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 70,
                      child: Text('故障零部件:',
                          style: TextStyle(
                              fontSize: 13, color: Colors.grey.shade600)),
                    ),
                    Expanded(child: Text(jcNodeName, style: const TextStyle(fontSize: 13))),
                  ],
                ),
              ),
            if (maintenanceNotice.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 70,
                      child: Text('施修方案:',
                          style: TextStyle(
                              fontSize: 13, color: Colors.grey.shade600)),
                    ),
                    Expanded(
                        child: Text(maintenanceNotice,
                            style: const TextStyle(fontSize: 13))),
                  ],
                ),
              ),
            if (reportTime.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 70,
                      child: Text('提报时间:',
                          style: TextStyle(
                              fontSize: 13, color: Colors.grey.shade600)),
                    ),
                    Expanded(
                        child: Text(reportTime,
                            style: const TextStyle(fontSize: 13))),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _tag('工序节点', processMainNode),
                if (scheduleNodeName.isNotEmpty) _tag('排程节点', scheduleNodeName),
                _tag('责任车间', deptName),
                if (teamName.isNotEmpty) _tag('班组', teamName),
                if (riskLevel.isNotEmpty) _tag('风险等级', riskLevel),
                if (candidateUserNameList.isNotEmpty)
                  _tag('施修人参考', candidateUserNameList),
                if (mutualName.isNotEmpty) _tag('互检', mutualName),
                if (specialName.isNotEmpty) _tag('专检', specialName),
                if (repairNames.isNotEmpty) _tag('施修人', repairNames),
                if (assistantNames.isNotEmpty) _tag('协助人', assistantNames),
              ],
            ),
            if (!widget.readOnly) ...[
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (canTechScheme) ...[
                    SizedBox(
                      height: 34,
                      child: ElevatedButton.icon(
                        onPressed: () => _openTechScheme(item),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.deepPurple,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        icon: const Icon(Icons.edit_note, size: 16),
                        label: const Text('填写技术方案'),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (canAnzhi) ...[
                    SizedBox(
                      height: 34,
                      child: ElevatedButton.icon(
                        onPressed: () => _openAnzhi(item),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.teal,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        icon: const Icon(Icons.account_tree, size: 16),
                        label: const Text('安指派工'),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (canEditNotice && _hasPerm('jt28Dispatch:edit2')) ...[
                    SizedBox(
                      height: 34,
                      child: ElevatedButton.icon(
                        onPressed: () => _openEditNoticeDialog(item),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.orange,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        icon: const Icon(Icons.edit_note, size: 16),
                        label: const Text('编辑施修方案'),
                      ),
                    ),
                    if (_hasPerm('jt28Dispatch:edit')) const SizedBox(width: 8),
                  ],
                  if (canAssignInspection) ...[
                    SizedBox(
                      height: 34,
                      child: ElevatedButton.icon(
                        onPressed: () => _openInspectionAssign(item),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F766E),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        icon: const Icon(Icons.fact_check, size: 16),
                        label: const Text('派互检/专检'),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (canDispatch && _hasPerm('jt28Dispatch:edit'))
                    SizedBox(
                      height: 34,
                      child: ElevatedButton.icon(
                        onPressed: () => _openDispatchDialog(item),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                        ),
                        icon: const Icon(Icons.assignment, size: 16),
                        label: const Text('派工'),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tag(String label, String value) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.grey.shade300!),
      ),
      child: Text('$label: $value',
          style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
    );
  }
}

// ========== 派工弹窗（同时供机统28派工子页复用） ==========

class Jt28DispatchDialog extends StatefulWidget {
  final Map<String, dynamic> row;
  final List<Map<String, dynamic>> deptTree;
  final VoidCallback onSaved;

  const Jt28DispatchDialog({
    super.key,
    required this.row,
    required this.deptTree,
    required this.onSaved,
  });

  @override
  State<Jt28DispatchDialog> createState() => _Jt28DispatchDialogState();
}

class _Jt28DispatchDialogState extends State<Jt28DispatchDialog> {
  final _logger = AppLogger.logger;

  // 只读基础信息
  late final String _deptName = widget.row['deptName']?.toString() ?? '';
  late final int? _deptId = int.tryParse(widget.row['deptId']?.toString() ?? '');
  late final String _trainNum = widget.row['trainNum']?.toString() ?? '';
  late final String _ends = widget.row['ends']?.toString() ?? '';
  late final dynamic _dispatchMode = widget.row['dispatchMode'];

  // 表单
  Map<String, dynamic>? _selectedTeam;       // 班组 { deptId, deptName }
  final List<Map<String, dynamic>> _candidateUsers = []; // 施修人候选 [{ userId, nickName }]
  final List<Map<String, dynamic>> _selectedCandidates = []; // 已选施修人
  Map<String, dynamic>? _mutualPerson;       // 互检 { userId, nickName }
  final List<Map<String, dynamic>> _mutualCandidates = [];
  Map<String, dynamic>? _specialPerson;      // 专检 { userId, nickName }
  final List<Map<String, dynamic>> _specialCandidates = [];

  // 签收人多行：每行为 { roleId, roleName, peopleList, peopleSelected }
  final List<Map<String, dynamic>> _auditRows = [];
  final List<Map<String, dynamic>> _allRoles = [];

  // 完成工序节点 / 排程节点
  final List<Map<String, dynamic>> _mainNodeList = [];
  Map<String, dynamic>? _selectedMainNode;
  final List<Map<String, dynamic>> _scheduleNodeList = [];
  Map<String, dynamic>? _selectedScheduleNode;

  bool _loading = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    setState(() => _loading = true);

    // 1. 初始化已有班组
    final existingTeamId = widget.row['team'];
    final existingTeamName = widget.row['teamName']?.toString() ?? '';
    if (existingTeamId != null) {
      final idStr = existingTeamId.toString();
      final idNum = int.tryParse(idStr);
      if (idNum != null) {
        _selectedTeam = {'deptId': idNum, 'deptName': existingTeamName};
      }
    }

    // 2. 回填施修人
    final cids = widget.row['candidateUserIdList']?.toString() ?? '';
    final cnames = widget.row['candidateUserNameList']?.toString() ?? '';
    if (cids.isNotEmpty && cnames.isNotEmpty) {
      final idList = cids.split(',');
      final nameList = cnames.split(',');
      for (var i = 0; i < idList.length; i++) {
        if (i < nameList.length) {
          final uid = int.tryParse(idList[i].trim()) ?? idList[i].trim();
          _selectedCandidates.add({'userId': uid, 'nickName': nameList[i].trim()});
        }
      }
    }

    // 3. 回填互检
    final mId = widget.row['mutualInspectionPersonnel'];
    final mName = widget.row['mutualName']?.toString() ?? '';
    if (mId != null && mName.isNotEmpty) {
      final idNum = mId is num ? mId.toInt() : int.tryParse(mId.toString());
      if (idNum != null) _mutualPerson = {'userId': idNum, 'nickName': mName};
    }

    // 4. 回填专检
    final sId = widget.row['specialInspectionPersonnel'];
    final sName = widget.row['specialName']?.toString() ?? '';
    if (sId != null && sName.isNotEmpty) {
      final idNum = sId is num ? sId.toInt() : int.tryParse(sId.toString());
      if (idNum != null) _specialPerson = {'userId': idNum, 'nickName': sName};
    }

    // 5. 回填完成工序节点 / 排程节点
    final mainCode = widget.row['mainProcessPoint']?.toString() ?? '';
    final mainName = widget.row['processMainNode']?.toString() ?? '';
    if (mainName.isNotEmpty || mainCode.isNotEmpty) {
      _selectedMainNode = {'code': mainCode, 'name': mainName};
    }
    final schedCode = widget.row['scheduleNodeCode']?.toString() ?? '';
    final schedName = widget.row['scheduleNodeName']?.toString() ?? '';
    if (schedName.isNotEmpty || schedCode.isNotEmpty) {
      _selectedScheduleNode = {'code': schedCode, 'name': schedName};
    }

    // 6. 并发加载候选
    await Future.wait([
      _loadTeamCandidates(),       // 班组下拉
      if (_selectedTeam != null) _loadWorkerCandidates(), // 班组成员
      _loadMutualCandidates(),     // 互检专检候选
      _loadAuditRows(),            // 签收人
      _loadMainNodes(),            // 完成工序节点
      _loadScheduleNodes(
          mainNodeCode: _selectedMainNode?['code']?.toString() ?? ''),
    ]);

    if (!mounted) return;
    setState(() => _loading = false);
  }

  // ---------- 候选加载 ----------

  Future<void> _loadTeamCandidates() async {
    // 找 _deptId 对应的车间节点，取其 children
    if (_deptId == null) return;
    final dept = _findDept(_deptId!);
    if (dept == null) return;
    final children = dept['children'];
    if (children is List) {
      // 回填 _selectedTeam 可能需要 deptId 为 int
      if (_selectedTeam != null) {
        // 保持已选
      }
      // 暂存：直接存在 _deptTree 里，buildTeamPicker 会从 _findDept.children 取
    }
  }

  Map<String, dynamic>? _findDept(int deptId) {
    for (final d in widget.deptTree) {
      if (int.tryParse(d['deptId']?.toString() ?? '') == deptId) return d;
      final children = d['children'];
      if (children is List) {
        for (final c in children) {
          if (c is Map<String, dynamic> &&
              int.tryParse(c['deptId']?.toString() ?? '') == deptId) {
            return c;
          }
        }
      }
    }
    return null;
  }

  Future<void> _loadWorkerCandidates() async {
    if (_selectedTeam == null) return;
    final teamId = _selectedTeam!['deptId'];
    if (teamId == null) return;
    try {
      final res = await ProductApi().getTeamUser(
        queryParametrs: {
          'pageNum': 0,
          'pageSize': 0,
          'deptId': teamId,
        },
      );
      _candidateUsers.clear();
      if (res is List) {
        for (final e in res) {
          if (e is Map) {
            final uid = e['userId'] is num
                ? (e['userId'] as num).toInt()
                : int.tryParse(e['userId']?.toString() ?? '') ?? e['userId'];
            _candidateUsers.add({
              'userId': uid,
              'nickName': e['nickName']?.toString() ?? '',
            });
          }
        }
      }
      // 合并已选值（可能不在候选里）
      for (final s in _selectedCandidates) {
        if (!_candidateUsers.any((c) => '${c['userId']}' == '${s['userId']}')) {
          _candidateUsers.add(s);
        }
      }
      if (mounted) setState(() {});
    } catch (e) {
      _logger.e('_loadWorkerCandidates fail: $e');
    }
  }

  Future<void> _loadMutualCandidates() async {
    final riskLevel = widget.row['riskLevel']?.toString() ?? '';
    if (riskLevel.isEmpty || _deptId == null) return;
    try {
      await Future.wait([
        _fetchPersonList(isSpecialCheck: true, target: _specialCandidates),
        _fetchPersonList(isSpecialCheck: false, target: _mutualCandidates),
      ]);
      if (mounted) setState(() {});
    } catch (e) {
      _logger.e('_loadMutualCandidates fail: $e');
    }
  }

  Future<void> _fetchPersonList({
    required bool isSpecialCheck,
    required List<Map<String, dynamic>> target,
  }) async {
    final riskLevel = widget.row['riskLevel']?.toString() ?? '';
    final res = await ProductApi().getUserListByPostAndDeptId(
      queryParametrs: {
        'riskLevel': riskLevel,
        'deptId': _deptId,
        'isSpecialCheck': isSpecialCheck,
      },
    );
    target.clear();
    final list = res is List ? res : (res is Map && res['rows'] is List ? res['rows'] : []);
    for (final e in list) {
      if (e is Map) {
        final uid = e['userId'] is num
            ? (e['userId'] as num).toInt()
            : int.tryParse(e['userId']?.toString() ?? '') ?? e['userId'];
        target.add({
          'userId': uid,
          'nickName': e['nickName']?.toString() ?? '',
        });
      }
    }
  }

  Future<void> _loadAuditRows() async {
    try {
      final roles = await ProductApi().listAllRole();
      _allRoles.clear();
      for (final r in roles) {
        if (r is Map) {
          _allRoles.add({
            'roleId': r['roleId']?.toString() ?? '',
            'roleName': r['roleName']?.toString() ?? '',
          });
        }
      }
      // 签收人固定四类：工长、副工长（施修班组）；责任车间主任、生产副主任（责任车间）
      const auditConfigs = [
        {'roleName': '工长', 'scope': 'team'},
        {'roleName': '副工长', 'scope': 'team'},
        {'roleName': '车间主任', 'scope': 'dept'},
        {'roleName': '生产副主任', 'scope': 'dept'},
      ];
      _auditRows.clear();
      for (final cfg in auditConfigs) {
        final roleName = cfg['roleName']!;
        final role = _matchRole(roleName);
        _auditRows.add({
          'roleId': role['roleId'] ?? '',
          'roleName': roleName,
          'scope': cfg['scope'],
          'targetDeptId': null,
          'peopleList': <Map<String, dynamic>>[],
          'peopleSelected': <Map<String, dynamic>>[],
        });
        if (role['roleId']?.toString().isNotEmpty == true) {
          await _loadAuditRowPeople(_auditRows.last);
        }
      }
      if (mounted) setState(() {});
    } catch (e) {
      _logger.e('_loadAuditRows fail: $e');
    }
  }

  /// 角色名归一化：去掉括号后缀（如「车间主任（总成）」→「车间主任」）与空格
  String _normalizeRoleName(String name) => name
      .replaceAll(RegExp(r'[（(][^）)]*[）)]'), '')
      .replaceAll(' ', '')
      .trim();

  /// 取角色括号后缀（如「车间主任（总成）」→「总成」）
  String _roleSuffix(String name) {
    final m = RegExp(r'[（(]([^）)]*)[）)]').firstMatch(name);
    return (m?.group(1) ?? '').trim();
  }

  /// 匹配角色：同名角色有多个车间后缀时（车间主任（总成）/（安指）…），
  /// 优先选择后缀与责任车间名匹配的那个（总成车间 → 车间主任（总成））
  Map<String, dynamic> _matchRole(String roleName) {
    final target = _normalizeRoleName(roleName);
    final deptName = _deptName;
    Map<String, dynamic>? exactWithDept;
    Map<String, dynamic>? exact;
    Map<String, dynamic>? fuzzyWithDept;
    Map<String, dynamic>? fuzzy;
    for (final r in _allRoles) {
      final raw = (r['roleName'] ?? '').toString().trim();
      if (raw.isEmpty) continue;
      final base = _normalizeRoleName(raw);
      if (base.isEmpty) continue;
      final isBaseMatch = base == target;
      final isFuzzy =
          !isBaseMatch && (base.contains(target) || target.contains(base));
      if (!isBaseMatch && !isFuzzy) continue;
      final suffix = _roleSuffix(raw);
      final suffixMatch = suffix.isNotEmpty &&
          deptName.isNotEmpty &&
          (deptName.contains(suffix) || suffix.contains(deptName));
      if (isBaseMatch) {
        if (suffixMatch) {
          exactWithDept ??= r;
        } else {
          exact ??= r;
        }
      } else {
        if (suffixMatch) {
          fuzzyWithDept ??= r;
        } else {
          fuzzy ??= r;
        }
      }
    }
    final matched =
        exactWithDept ?? exact ?? fuzzyWithDept ?? fuzzy ?? <String, dynamic>{};
    _logger.i('[派工签收人] 角色匹配: 目标=$roleName 归一化=$target '
        '责任车间=$deptName 命中=${matched['roleName']} roleId=${matched['roleId']}');
    return matched;
  }

  Future<void> _loadAuditRowPeople(Map<String, dynamic> row) async {
    final roleIdObj = row['roleId'];
    final roleIdInt = roleIdObj is int
        ? roleIdObj
        : int.tryParse(roleIdObj?.toString() ?? '') ?? -1;
    if (roleIdInt <= 0) return;
    try {
      // 工长/副工长取施修班组；车间主任/生产副主任取责任车间
      final teamId = int.tryParse(_selectedTeam?['deptId']?.toString() ?? '');
      final scope = row['scope']?.toString() ?? 'team';
      final targetDeptId = scope == 'team' ? (teamId ?? _deptId) : _deptId;
      row['targetDeptId'] = targetDeptId;
      // 车间主任/生产副主任的部门可能是「总成车间/车间办公室」，按 deptId 精确过滤会漏，
      // 因此 dept 范围不传 deptId，改为客户端按 deptId + 部门全名过滤
      final queryDeptId = scope == 'team' ? targetDeptId : null;
      _logger.i('[派工签收人] ${row['roleName']} roleId=$roleIdInt '
          'scope=$scope 班组=$teamId 目标deptId=$targetDeptId 查询deptId=$queryDeptId');
      final result = await ProductApi()
          .getUserListByRoleIdList(<int>[roleIdInt], deptId: queryDeptId);
      // 返回 Map 的 key 可能是 "123"(String) 或 123(int)，两边都查
      final list = result['$roleIdInt'] ?? result[roleIdInt] ?? [];
      final all = <Map<String, dynamic>>[];
      for (final e in list) {
        if (e is Map) {
          final uid = e['userId'] is num
              ? (e['userId'] as num).toInt()
              : int.tryParse(e['userId']?.toString() ?? '') ?? e['userId'];
          final deptObj = e['dept'];
          var deptFull = e['deptFullName']?.toString() ?? '';
          if (deptFull.isEmpty) deptFull = e['deptName']?.toString() ?? '';
          if (deptFull.isEmpty && deptObj is Map) {
            deptFull = deptObj['deptName']?.toString() ??
                deptObj['fullName']?.toString() ??
                '';
          }
          all.add({
            'userId': uid,
            'nickName': e['nickName']?.toString() ?? '',
            'deptId': int.tryParse(e['deptId']?.toString() ?? ''),
            'deptFullName': deptFull,
          });
        }
      }
      // 过滤优先级：目标部门 deptId → 部门全名包含责任车间名 → 后端返回全部
      List<Map<String, dynamic>> byDept(int? deptId) =>
          all.where((p) => p['deptId'] == deptId).toList();
      var people = <Map<String, dynamic>>[];
      if (targetDeptId != null) people = byDept(targetDeptId);
      if (people.isEmpty && _deptName.isNotEmpty) {
        people = all
            .where((p) =>
                (p['deptFullName']?.toString() ?? '').contains(_deptName))
            .toList();
      }
      if (people.isEmpty) people = all;
      _logger.i('[派工签收人] 最终人数=${people.length} '
          '名单=${people.map((p) => '${p['userId']}/${p['nickName']}/${p['deptFullName']}').toList()}');
      row['peopleList'] = people;
      row['peopleSelected'] = List<Map<String, dynamic>>.from(people);
      if (mounted) setState(() {});
    } catch (e) {
      _logger.e('_loadAuditRowPeople fail: $e');
    }
  }

  // ---------- 联动 ----------

  Future<void> _onTeamChanged(Map<String, dynamic>? team) async {
    _logger.i('[派工联动] 班组变更: ${team?['deptName']}(${team?['deptId']})');
    setState(() {
      _selectedTeam = team;
      _selectedCandidates.clear();
      _candidateUsers.clear();
    });
    if (team == null) return;
    // 加载班组成员
    await _loadWorkerCandidates();
    // 加载模板
    await _loadTeamTemplate();
    // 重签签收人：只重载工长/副工长（施修班组范围）
    for (final r in _auditRows) {
      if ((r['scope']?.toString() ?? 'team') != 'team') continue;
      r['peopleSelected'] = <Map<String, dynamic>>[];
      if (r['roleId']?.toString().isNotEmpty == true) {
        await _loadAuditRowPeople(r);
      }
    }
  }

  Future<void> _loadTeamTemplate() async {
    _logger.i('[派工模板] 进入 _loadTeamTemplate: 班组=${_selectedTeam?['deptName']}'
        '(${_selectedTeam?['deptId']}) 责任车间deptId=$_deptId '
        '工序节点=${widget.row['processMainNode']}');
    if (_selectedTeam == null || _deptId == null) {
      _logger.i('[派工模板] 提前返回: _selectedTeam=${_selectedTeam != null} _deptId=$_deptId');
      return;
    }
    try {
      final params = <String, dynamic>{
        'deptId': _deptId,
        'teamId': _selectedTeam!['deptId'],
        'pageNum': 0,
        'pageSize': 0,
      };
      // 工序节点为空时不要传该参数（对齐 Web 端，空串会被后端当作过滤条件导致查不到）
      final nodeName = _selectedMainNode?['name']?.toString() ??
          widget.row['processMainNode']?.toString() ??
          '';
      if (nodeName.isNotEmpty) {
        params['repairMainNodeName'] = nodeName;
      }
      _logger.i('[派工模板] 请求参数=$params');
      final list = await ProductApi().selectPreDispatchTemplate(
        queryParametrs: params,
      );
      _logger.i('[派工模板] 返回条数=${list is List ? list.length : list.runtimeType} '
          '首条=${list is List && list.isNotEmpty ? list.first : null}');
      if (list is List && list.isNotEmpty) {
        final tpl = list.first;
        if (tpl is Map) {
          final eids = tpl['executorIdList']?.toString() ?? '';
          final enames = tpl['executorNameList']?.toString() ?? '';
          _selectedCandidates.clear();
          if (eids.isNotEmpty && enames.isNotEmpty) {
            final ids = eids.split(',');
            final names = enames.split(',');
            for (var i = 0; i < ids.length && i < names.length; i++) {
              final uid = int.tryParse(ids[i].trim()) ?? ids[i].trim();
              _selectedCandidates.add({'userId': uid, 'nickName': names[i].trim()});
            }
          }
          _logger.i('[派工模板] 施修人=${_selectedCandidates.map((e) => '${e['userId']}/${e['nickName']}').toList()}');
          // 模板施修人若不在班组候选里，补进候选，保证下拉可选、标签可见
          for (final s in _selectedCandidates) {
            if (!_candidateUsers
                .any((c) => '${c['userId']}' == '${s['userId']}')) {
              _candidateUsers.add(s);
            }
          }
          _logger.i('[派工模板] 候选人数=${_candidateUsers.length} '
              '已选人数=${_selectedCandidates.length}');
          if (mounted) setState(() {});
        }
      } else {
        // 无模板：清空施修人（对齐 Web 端）
        _selectedCandidates.clear();
        if (mounted) setState(() {});
      }
    } catch (e) {
      _logger.e('_loadTeamTemplate fail: $e');
    }
  }

  // ---------- 校验 & 保存 ----------

  bool get _isAnZhi => _dispatchMode == 1 || _dispatchMode == '1';

  /// 派工保存请求体逐字段打印，便于核对节点等关键参数
  void _logDispatchBody(Map<String, dynamic> body) {
    final buf = StringBuffer();
    buf.writeln('[派工保存][REQ] ===== BEGIN =====');
    buf.writeln('[派工保存][REQ] 接口: POST /tasks/locomotiveMaintenanceLogDO/update');
    buf.writeln('[派工保存][REQ] baseUrl: ${AppApi.dio.options.baseUrl}');
    buf.writeln('[派工保存][REQ] 派工方式=${_isAnZhi ? '安指派工' : '非安指派工'} '
        'dispatchMode=$_dispatchMode');
    buf.writeln('[派工保存][REQ] 完成工序节点='
        '${body['processMainNode'] ?? '缺失'}(编码:${body['mainProcessPoint'] ?? '缺失'})');
    buf.writeln('[派工保存][REQ] 排程节点='
        '${body['scheduleNodeName'] ?? '缺失'}(编码:${body['scheduleNodeCode'] ?? '缺失'})');
    body.forEach((key, value) {
      if (value is List) {
        buf.writeln('[派工保存][REQ] $key: 共 ${value.length} 条');
        for (var i = 0; i < value.length; i++) {
          buf.writeln('[派工保存][REQ]   [$i] ${value[i]}');
        }
      } else {
        buf.writeln('[派工保存][REQ] $key: $value');
      }
    });
    buf.writeln('[派工保存][REQ] ===== END =====');
    _logger.i(buf.toString());
  }

  Future<void> _submit() async {
    if (_selectedTeam == null) {
      showToast('施修作业班组不能为空');
      return;
    }
    if (_selectedCandidates.isEmpty) {
      showToast('施修人不能为空');
      return;
    }
    if (_mutualPerson == null) {
      showToast('互检不能为空');
      return;
    }
    if (_specialPerson == null) {
      showToast('专检不能为空');
      return;
    }
    for (final row in _auditRows) {
      final selected = row['peopleSelected'] as List? ?? [];
      if (selected.isEmpty) {
        showToast('${row['roleName'] ?? '签收人'}不能为空');
        return;
      }
    }

    // 组装 shuntingNoticeList（工长/副工长/责任车间主任/生产副主任）
    final shuntingNoticeList = <Map<String, dynamic>>[];
    final noticedUserIds = <String>{};
    for (final row in _auditRows) {
      final selected = row['peopleSelected'] as List? ?? [];
      for (final p in selected) {
        if (p is Map) {
          final uid = '${p['userId']}';
          if (!noticedUserIds.add(uid)) continue;
          shuntingNoticeList.add({
            'auditDeptId': p['deptId'] ?? row['targetDeptId'] ?? _deptId,
            'auditUserId': p['userId'],
            'auditUserName': p['nickName'] ?? '',
            'shuntingCode': widget.row['code']?.toString() ?? '',
            'shuntingType': 20,
            'status': 0,
            'content': '$_trainNum$_ends车间派工，请领活',
          });
        }
      }
    }

    // 组装请求体
    final body = <String, dynamic>{
      'code': widget.row['code']?.toString() ?? '',
      'team': _selectedTeam!['deptId'],
      'teamName': _selectedTeam!['deptName'],
      'candidateUserNameList': _selectedCandidates.map((e) => e['nickName']).join(','),
      'candidateUserIdList': _selectedCandidates.map((e) => '${e['userId']}').join(','),
      'mutualInspectionPersonnel': _mutualPerson?['userId'],
      'mutualName': _mutualPerson?['nickName'],
      'specialInspectionPersonnel': _specialPerson?['userId'],
      'specialName': _specialPerson?['nickName'],
      'shuntingNoticeList': shuntingNoticeList,
    };
    if (!_isAnZhi) {
      // 派工页可填报完成工序节点/排程节点；未重新选择时沿用该行已有值
      final mainCode = _selectedMainNode?['code']?.toString() ?? '';
      final mainName = _selectedMainNode?['name']?.toString() ?? '';
      final schedCode = _selectedScheduleNode?['code']?.toString() ?? '';
      final schedName = _selectedScheduleNode?['name']?.toString() ?? '';
      body['mainProcessPoint'] =
          mainCode.isNotEmpty ? mainCode : widget.row['mainProcessPoint'];
      body['processMainNode'] =
          mainName.isNotEmpty ? mainName : widget.row['processMainNode'];
      body['scheduleNodeCode'] =
          schedCode.isNotEmpty ? schedCode : widget.row['scheduleNodeCode'];
      body['scheduleNodeName'] =
          schedName.isNotEmpty ? schedName : widget.row['scheduleNodeName'];
    }

    _logDispatchBody(body);
    setState(() => _submitting = true);
    SmartDialog.showLoading(msg: '保存中');
    try {
      final res = await ProductApi().updateUserId(body);
      _logger.i('[派工保存][RESP] $res');
      SmartDialog.dismiss(status: SmartStatus.loading);
      if (!mounted) return;
      // 校验返回：code 为空 / S_ 前缀 / 200 视为成功
      String? resCode;
      String? resMsg;
      if (res is Map) {
        resCode = res['code']?.toString();
        resMsg = res['message']?.toString();
      }
      final ok = resCode == null ||
          resCode.isEmpty ||
          resCode.toLowerCase().startsWith('s_') ||
          resCode == '200';
      if (ok) {
        Navigator.pop(context);
        widget.onSaved();
      } else {
        final msg = (resMsg != null && resMsg.isNotEmpty)
            ? resMsg
            : resCode;
        showToast('保存失败: $msg');
      }
    } catch (e) {
      SmartDialog.dismiss(status: SmartStatus.loading);
      showToast('保存失败: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: Container(
        constraints: const BoxConstraints(maxHeight: 680),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Row(
                      children: [
                        const Text('车间派工（派工至班组）',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold)),
                        const Spacer(),
                        IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(context)),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _readonly('责任车间', _deptName),
                          const SizedBox(height: 12),
                          _teamPicker(),
                          const SizedBox(height: 12),
                          _candidatePicker(),
                          const SizedBox(height: 12),
                          _personPicker(
                            label: '互检',
                            candidates: _mutualCandidates,
                            value: _mutualPerson,
                            onChanged: (v) => setState(() => _mutualPerson = v),
                          ),
                          const SizedBox(height: 12),
                          _personPicker(
                            label: '专检',
                            candidates: _specialCandidates,
                            value: _specialPerson,
                            onChanged: (v) => setState(() => _specialPerson = v),
                          ),
                          const SizedBox(height: 12),
                          _mainNodePicker(),
                          const SizedBox(height: 12),
                          _scheduleNodePicker(),
                          const SizedBox(height: 16),
                          _auditSection(),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('取消'),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: _submitting ? null : _submit,
                          child: Text(_submitting ? '保存中…' : '保存'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _readonly(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 80,
          child: Text('$label:', style: const TextStyle(color: Colors.grey, fontSize: 14)),
        ),
        Expanded(
          child: Text(value,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
        ),
      ],
    );
  }

  Widget _teamPicker() {
    final dept = _findDept(_deptId!);
    final teams = dept != null && dept['children'] is List
        ? (dept['children'] as List).whereType<Map>().toList()
        : <Map<String, dynamic>>[];
    return _pickerField(
      label: '班组 *',
      canClear: true,
      displayText: _selectedTeam?['deptName']?.toString() ?? '',
      onTap: () async {
        final v = await _pickSingle(
          title: '选择班组',
          items: teams
              .map<Map<String, dynamic>>((e) => {
                    'deptId': int.tryParse(e['deptId']?.toString() ?? '') ?? 0,
                    'deptName': e['deptName']?.toString() ?? '',
                  })
              .toList(),
          labelKey: 'deptName',
        );
        if (mounted) _onTeamChanged(v);
      },
      onClear: _selectedTeam != null
          ? () => _onTeamChanged(null)
          : null,
    );
  }

  Widget _candidatePicker() {
    return _multiPickerField(
      label: '施修人列表',
      selected: _selectedCandidates,
      candidates: _candidateUsers,
      labelKey: 'nickName',
      onChanged: (v) {
        setState(() {
          _selectedCandidates
            ..clear()
            ..addAll(v);
        });
      },
    );
  }

  Widget _personPicker({
    required String label,
    required List<Map<String, dynamic>> candidates,
    required Map<String, dynamic>? value,
    required ValueChanged<Map<String, dynamic>?> onChanged,
  }) {
    return _pickerField(
      label: label,
      canClear: value != null,
      displayText: value?['nickName']?.toString() ?? '',
      onTap: () async {
        final v = await _pickSingle(
          title: '选择$label',
          items: candidates,
          labelKey: 'nickName',
        );
        if (mounted) onChanged(v);
      },
      onClear: value != null ? () => onChanged(null) : null,
    );
  }

  // ---------- 完成工序节点 / 排程节点 ----------

  String get _procCode =>
      (widget.row['repairProcCode'] ?? widget.row['procCode'] ?? '').toString();

  Future<void> _loadMainNodes() async {
    if (_mainNodeList.isNotEmpty) return;
    try {
      final procCode = _procCode;
      final query = <String, dynamic>{'pageNum': 0, 'pageSize': 0};
      if (procCode.isNotEmpty) query['repairProcCode'] = procCode;
      _logger.i('[派工节点][REQ] GET /subparts/repairMainNode/selectAll '
          'params=$query');
      final r = await ProductApi().getRepairMainNodeAll(queryParametrs: query);
      var rows = r.toMapList();
      if (procCode.isNotEmpty) {
        rows = rows.where((e) {
          final v = (e['repairProcCode'] ?? '').toString().trim();
          return v.isEmpty || v == procCode;
        }).toList();
      }
      _mainNodeList
        ..clear()
        ..addAll(rows.map((e) => {
              'code': (e['code'] ?? e['nodeCode'] ?? '').toString(),
              'name': (e['name'] ?? e['nodeName'] ?? '').toString(),
            }));
      _logger.i('[派工节点][RES] 完成工序节点 ${_mainNodeList.length} 个: '
          '${_mainNodeList.map((e) => "${e['code']}/${e['name']}").toList()}');
      if (mounted) setState(() {});
    } catch (e) {
      _logger.e('[派工节点] 加载完成工序节点失败: $e');
    }
  }

  Future<void> _loadScheduleNodes({String mainNodeCode = ''}) async {
    try {
      final procCode = _procCode;
      final query = <String, dynamic>{'pageNum': 0, 'pageSize': 0};
      if (procCode.isNotEmpty) {
        query['procCode'] = procCode;
        query['repairProcCode'] = procCode;
      }
      if (mainNodeCode.isNotEmpty) query['repairMainNodeCode'] = mainNodeCode;
      _logger.i('[派工节点][REQ] GET '
          '/dispatch/trainScheduleTemplate/getTemplateNodeByProcCodeAndMainNodeCode '
          'params=$query');
      final list = await ProductApi()
          .getTemplateNodeByProcCodeAndMainNodeCode(queryParametrs: query);
      _logger.i('[派工节点][排程节点原始返回] 共 ${list.length} 条 ===== BEGIN =====');
      for (var i = 0; i < list.length; i++) {
        _logger.i('[派工节点][排程节点原始返回] [$i] ${list[i]}');
      }
      _logger.i('[派工节点][排程节点原始返回] ===== END =====');
      final mapped = list
          .map(_mapScheduleNode)
          .where((e) => (e['name'] ?? '').toString().isNotEmpty)
          .toList();
      _scheduleNodeList
        ..clear()
        ..addAll(mapped);
      _logger.i('[派工节点][RES] 排程节点 ${_scheduleNodeList.length} 个: '
          '${_scheduleNodeList.map((e) => "${e['code']}/${e['name']}").toList()}');
      if (mounted) setState(() {});
    } catch (e) {
      _logger.e('[派工节点] 加载排程节点失败: $e');
    }
  }

  Map<String, dynamic> _mapScheduleNode(Map<String, dynamic> e) {
    String pick(List<String> keys) {
      for (final k in keys) {
        final v = e[k]?.toString().trim() ?? '';
        if (v.isNotEmpty) return v;
      }
      return '';
    }

    return {
      // 排程节点统一上传 nodeCode（字段名仍用 scheduleNodeCode）
      'code': pick(['nodeCode', 'scheduleNodeCode', 'code', 'id']),
      'name': pick(['scheduleNodeName', 'name', 'displayText', 'nodeName']),
    };
  }

  Widget _mainNodePicker() {
    return _pickerField(
      label: '完成工序节点',
      canClear: _selectedMainNode != null,
      displayText: _selectedMainNode?['name']?.toString() ?? '',
      onTap: () async {
        if (_mainNodeList.isEmpty) await _loadMainNodes();
        if (!mounted) return;
        final v = await _pickSingle(
          title: '选择完成工序节点',
          items: _mainNodeList,
          labelKey: 'name',
        );
        if (v == null || !mounted) return;
        setState(() {
          _selectedMainNode = v;
          _selectedScheduleNode = null;
          _scheduleNodeList.clear();
        });
        await _loadScheduleNodes(mainNodeCode: v['code']?.toString() ?? '');
      },
      onClear: _selectedMainNode != null
          ? () => setState(() {
                _selectedMainNode = null;
                _selectedScheduleNode = null;
                _scheduleNodeList.clear();
              })
          : null,
    );
  }

  Widget _scheduleNodePicker() {
    return _pickerField(
      label: '排程节点',
      canClear: _selectedScheduleNode != null,
      displayText: _selectedScheduleNode?['name']?.toString() ?? '',
      onTap: () async {
        _logger.i('[派工节点] 打开排程节点选择: '
            '工序节点=${_selectedMainNode?['name'] ?? '未选'}'
            '(编码:${_selectedMainNode?['code'] ?? '无'}) '
            '已加载排程节点=${_scheduleNodeList.length} 个');
        if (_scheduleNodeList.isEmpty) {
          await _loadScheduleNodes(
              mainNodeCode: _selectedMainNode?['code']?.toString() ?? '');
        }
        if (!mounted) return;
        final v = await _pickSingle(
          title: '选择排程节点',
          items: _scheduleNodeList,
          labelKey: 'name',
        );
        if (v != null && mounted) setState(() => _selectedScheduleNode = v);
      },
      onClear: _selectedScheduleNode != null
          ? () => setState(() => _selectedScheduleNode = null)
          : null,
    );
  }

  Widget _auditSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: const [
            Text('签收人',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < _auditRows.length; i++) _auditRow(i),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _addAuditRow,
            icon: const Icon(Icons.add, size: 16),
            label: const Text('新增签收人'),
          ),
        ),
      ],
    );
  }

  Future<void> _addAuditRow() async {
    final role = await _pickSingle(
      title: '选择签收角色',
      items: _allRoles,
      labelKey: 'roleName',
    );
    if (role == null || !mounted) return;
    final roleName = role['roleName']?.toString() ?? '';
    final row = <String, dynamic>{
      'roleId': role['roleId'] ?? '',
      'roleName': roleName,
      'scope': roleName.contains('工长') ? 'team' : 'dept',
      'targetDeptId': null,
      'peopleList': <Map<String, dynamic>>[],
      'peopleSelected': <Map<String, dynamic>>[],
    };
    setState(() => _auditRows.add(row));
    await _loadAuditRowPeople(row);
  }

  Widget _auditRow(int index) {
    final row = _auditRows[index];
    final roleName = row['roleName']?.toString() ?? '';
    final scope = row['scope']?.toString() ?? 'team';
    final scopeLabel = scope == 'team'
        ? (_selectedTeam?['deptName']?.toString() ?? '施修班组')
        : (_deptName.isEmpty ? '责任车间' : _deptName);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 固定角色 + 作用域
          SizedBox(
            width: 108,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 10),
                Text(
                  roleName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  scopeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // 已选人员标签框
          Expanded(child: _auditPeopleBox(row)),
          if (_auditRows.length > 1)
            IconButton(
              tooltip: '移除该签收人',
              icon: const Icon(Icons.delete_outline,
                  size: 18, color: Colors.redAccent),
              onPressed: () => setState(() => _auditRows.removeAt(index)),
            ),
        ],
      ),
    );
  }

  /// 已选人员标签框（标签带 ×，点击框体打开多选）
  Widget _auditPeopleBox(Map<String, dynamic> row) {
    final selected = (row['peopleSelected'] as List).whereType<Map>().toList();
    final candidates =
        (row['peopleList'] as List).whereType<Map>().toList();
    return InkWell(
      onTap: () async {
        final v = await _pickMulti(
          title: '选择人员',
          items: candidates.map((e) => Map<String, dynamic>.from(e)).toList(),
          selectedIds: selected.map((e) => '${e['userId']}').toSet(),
          labelKey: 'nickName',
        );
        if (mounted) {
          setState(() {
            row['peopleSelected'] = v;
          });
        }
      },
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey.shade300!),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Expanded(
              child: selected.isEmpty
                  ? const Text('请选择',
                      style: TextStyle(color: Colors.grey, fontSize: 13))
                  : Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: selected.map((e) {
                        return Container(
                          padding: const EdgeInsets.only(
                              left: 8, right: 4, top: 2, bottom: 2),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: Colors.blue.shade200),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                e['nickName']?.toString() ?? '',
                                style: const TextStyle(
                                    fontSize: 12, color: Colors.blue),
                              ),
                              const SizedBox(width: 2),
                              InkWell(
                                onTap: () {
                                  setState(() {
                                    row['peopleSelected'] =
                                        <Map<String, dynamic>>[
                                      for (final p in (row['peopleSelected']
                                              as List)
                                          .whereType<Map>())
                                        if ('${p['userId']}' != '${e['userId']}')
                                          Map<String, dynamic>.from(p)
                                    ];
                                  });
                                },
                                child: const Icon(Icons.close,
                                    size: 13, color: Colors.blue),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
            ),
            const Icon(Icons.arrow_drop_down, size: 18, color: Colors.grey),
          ],
        ),
      ),
    );
  }

  // ---------- 通用选择器组件 ----------

  Widget _pickerField({
    required String label,
    required bool canClear,
    required String displayText,
    required VoidCallback onTap,
    VoidCallback? onClear,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, color: Colors.grey)),
        const SizedBox(height: 4),
        InkWell(
          onTap: onTap,
          child: Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade300!),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    displayText.isEmpty ? '请选择' : displayText,
                    style: TextStyle(
                      color:
                          displayText.isEmpty ? Colors.grey : Colors.black87,
                      fontSize: 14,
                    ),
                  ),
                ),
                if (canClear && onClear != null)
                  GestureDetector(
                    onTap: onClear,
                    child: const Icon(Icons.close,
                        size: 18, color: Colors.grey),
                  )
                else
                  const Icon(Icons.chevron_right,
                      size: 18, color: Colors.grey),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _multiPickerField({
    required String label,
    required List<Map<String, dynamic>> selected,
    required List<Map<String, dynamic>> candidates,
    required String labelKey,
    required ValueChanged<List<Map<String, dynamic>>> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, color: Colors.grey)),
        const SizedBox(height: 4),
        InkWell(
          onTap: () async {
            final v = await _pickMulti(
              title: '选择$label',
              items: candidates,
              selectedIds: selected.map((e) => '${e['userId']}').toSet(),
              labelKey: labelKey,
            );
            onChanged(v);
          },
          child: Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade300!),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                Expanded(
                  child: selected.isEmpty
                      ? const Text('请选择',
                          style: TextStyle(color: Colors.grey, fontSize: 14))
                      : Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: selected
                              .map((e) => Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.blue.shade100,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      e[labelKey]?.toString() ?? '',
                                      style: const TextStyle(
                                          fontSize: 12, color: Colors.blue),
                                    ),
                                  ))
                              .toList(),
                        ),
                ),
                const Icon(Icons.chevron_right,
                    size: 18, color: Colors.grey),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---------- 通用弹出选择 ----------

  Future<Map<String, dynamic>?> _pickSingle({
    required String title,
    required List<Map<String, dynamic>> items,
    required String labelKey,
  }) async {
    if (!mounted) return null;
    String keyword = '';
    List<Map<String, dynamic>> filtered = List.from(items);
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setDialog) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText: '搜索',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) {
                    setDialog(() {
                      keyword = v.trim();
                      filtered = keyword.isEmpty
                          ? List.from(items)
                          : items.where((e) {
                              final n = e[labelKey]?.toString() ?? '';
                              return n.contains(keyword);
                            }).toList();
                    });
                  },
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final item = filtered[i];
                      return ListTile(
                        title: Text(item[labelKey]?.toString() ?? ''),
                        onTap: () => Navigator.pop(ctx, item),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _pickMulti({
    required String title,
    required List<Map<String, dynamic>> items,
    required Set<String> selectedIds,
    required String labelKey,
  }) async {
    if (!mounted) return [];
    String keyword = '';
    Set<String> picked = Set.from(selectedIds);
    List<Map<String, dynamic>> filtered = List.from(items);
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setDialog) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText: '搜索',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) {
                    setDialog(() {
                      keyword = v.trim();
                      filtered = keyword.isEmpty
                          ? List.from(items)
                          : items.where((e) {
                              final n = e[labelKey]?.toString() ?? '';
                              return n.contains(keyword);
                            }).toList();
                    });
                  },
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final item = filtered[i];
                      final id = '${item['userId'] ?? item['deptId'] ?? item['roleId'] ?? item['code'] ?? ''}';
                      final checked = picked.contains(id);
                      return CheckboxListTile(
                        title: Text(item[labelKey]?.toString() ?? ''),
                        value: checked,
                        onChanged: (_) {
                          setDialog(() {
                            if (picked.contains(id)) {
                              picked.remove(id);
                            } else {
                              picked.add(id);
                            }
                          });
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    if (result == true) {
      return items.where((e) {
        final id = '${e['userId'] ?? e['deptId'] ?? e['roleId'] ?? e['code'] ?? ''}';
        return picked.contains(id);
      }).toList();
    }
    return [];
  }
}

// ========== 编辑施修方案弹窗 ==========

class _EditNoticeDialog extends StatefulWidget {
  final Map<String, dynamic> row;
  final List<Map<String, dynamic>> deptTree;
  final VoidCallback onSaved;

  const _EditNoticeDialog({
    required this.row,
    required this.deptTree,
    required this.onSaved,
  });

  @override
  State<_EditNoticeDialog> createState() => _EditNoticeDialogState();
}

class _EditNoticeDialogState extends State<_EditNoticeDialog> {
  final _logger = AppLogger.logger;
  final _noticeCtrl = TextEditingController();

  final List<Map<String, dynamic>> _auditRows = [];
  final List<Map<String, dynamic>> _allRoles = [];
  bool _loading = true;
  bool _submitting = false;

  String get _trainNum => widget.row['trainNum']?.toString() ?? '';
  String get _ends => widget.row['ends']?.toString() ?? '';

  @override
  void initState() {
    super.initState();
    _noticeCtrl.text = widget.row['maintenanceNotice']?.toString() ?? '';
    _init();
  }

  @override
  void dispose() {
    _noticeCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      _logger.i('[EditNotice] row摘要: deptId=${widget.row['deptId']} '
          'deptName=${widget.row['deptName']} team=${widget.row['team']} '
          'teamName=${widget.row['teamName']} code=${widget.row['code']}');
      final roles = await ProductApi().listAllRole();
      _logger.i('[EditNotice] listAllRole 原始返回条数=${roles.length}, '
          '角色名列表=${roles.map((r) => r is Map ? r['roleName'] : r).toList()}');
      _allRoles.clear();
      for (final r in roles) {
        if (r is Map) {
          _allRoles.add({
            'roleId': r['roleId']?.toString() ?? '',
            'roleName': r['roleName']?.toString() ?? '',
          });
        }
      }
      _logger.i('[EditNotice] 归一化后角色数=${_allRoles.length}');
      // 筛选"车间调度"
      final matched = _allRoles.where(
          (r) => (r['roleName'] ?? '').contains('车间调度')).toList();
      _logger.i('[EditNotice] 匹配"车间调度"的角色数=${matched.length}, '
          '明细=${matched.map((r) => '${r['roleId']}/${r['roleName']}').toList()}');
      if (matched.isEmpty) {
        // 兜底：显示所有角色让用户自己选
        _logger.i('[EditNotice] 未找到"车间调度"角色');
      }
      for (final role in matched) {
        _auditRows.add({
          'roleId': role['roleId'] ?? '',
          'roleName': role['roleName'] ?? '',
          'peopleList': <Map<String, dynamic>>[],
          'peopleSelected': <Map<String, dynamic>>[],
        });
        if (role['roleId']?.toString().isNotEmpty == true) {
          await _loadAuditRowPeople(_auditRows.last);
        }
      }
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      _logger.e('_EditNoticeDialog._init fail: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 取部门范围：车间自身 + 直接下级(班组)，对齐 Web 端 getDeptScope
  Set<int> _getDeptScope(int? deptId) {
    final ids = <int>{};
    if (deptId == null) return ids;
    ids.add(deptId);
    bool walk(List<Map<String, dynamic>> nodes) {
      for (final node in nodes) {
        final nid = int.tryParse(node['deptId']?.toString() ?? '');
        if (nid == deptId) {
          final children = node['children'];
          if (children is List) {
            for (final c in children) {
              if (c is Map) {
                final cid = int.tryParse(c['deptId']?.toString() ?? '');
                if (cid != null) ids.add(cid);
              }
            }
          }
          return true;
        }
        final children = node['children'];
        if (children is List) {
          final childMaps = children
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          if (walk(childMaps)) return true;
        }
      }
      return false;
    }
    walk(widget.deptTree);
    return ids;
  }

  /// 在部门树中查找部门名称
  String _findDeptName(int? deptId) {
    if (deptId == null) return '';
    String? found;
    bool walk(List<Map<String, dynamic>> nodes) {
      for (final node in nodes) {
        final nid = int.tryParse(node['deptId']?.toString() ?? '');
        if (nid == deptId) {
          found = node['deptName']?.toString() ?? '';
          return true;
        }
        final children = node['children'];
        if (children is List) {
          final childMaps = children
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          if (walk(childMaps)) return true;
        }
      }
      return false;
    }
    walk(widget.deptTree);
    return found ?? '';
  }

  Future<void> _loadAuditRowPeople(Map<String, dynamic> row) async {
    final roleIdObj = row['roleId'];
    final roleIdInt = roleIdObj is int
        ? roleIdObj
        : int.tryParse(roleIdObj?.toString() ?? '') ?? -1;
    if (roleIdInt <= 0) return;
    try {
      // 部门范围：车间自身 + 下级班组（对齐 Web 端 getDeptScope）
      final targetDeptId = int.tryParse(widget.row['deptId']?.toString() ?? '');
      final scope = _getDeptScope(targetDeptId);
      // 车间名：优先树里查，查不到用行数据里的 deptName
      var deptName = _findDeptName(targetDeptId);
      if (deptName.isEmpty) deptName = widget.row['deptName']?.toString() ?? '';
      _logger.i('[EditNotice] _loadAuditRowPeople 入口: '
          'role=${row['roleName']} roleIdInt=$roleIdInt '
          '目标deptId=$targetDeptId 部门名=$deptName 部门范围=$scope '
          'deptTree根数=${widget.deptTree.length}');
      // POST /jcjxsystem/sysUser/getUserListByRoleIdList 要求 List<int>，并带责任车间 deptId
      final result = await ProductApi()
          .getUserListByRoleIdList(<int>[roleIdInt], deptId: targetDeptId);
      // 返回 Map 的 key 可能是 "123"(String) 或 123(int)，两边都查
      final list = result['$roleIdInt'] ?? result[roleIdInt] ?? [];
      _logger.i('[EditNotice] 取到该角色人员数=${list is List ? list.length : '非List'}'
          '${list is List && list.isNotEmpty && list.first is Map ? ' 首个人员keys=${(list.first as Map).keys.toList()}' : ''}'
          '${list is List && list.isNotEmpty && list.first is Map ? ' 首个人员=${list.first}' : ''}');
      // 部门过滤：对齐 Web 端 userMatchDept
      final people = <Map<String, dynamic>>[];
      for (final e in list) {
        if (e is Map) {
          final uid = e['userId'] is num
              ? (e['userId'] as num).toInt()
              : int.tryParse(e['userId']?.toString() ?? '') ?? e['userId'];
          final userDeptId = int.tryParse(e['deptId']?.toString() ?? '');
          // 兼容不同字段名：deptFullName / deptName / dept.deptName
          final deptObj = e['dept'];
          String userDeptFull = e['deptFullName']?.toString() ?? '';
          if (userDeptFull.isEmpty) userDeptFull = e['deptName']?.toString() ?? '';
          if (userDeptFull.isEmpty && deptObj is Map) {
            userDeptFull = deptObj['deptName']?.toString() ??
                deptObj['fullName']?.toString() ??
                '';
          }
          // 无法判断部门时不排除；否则 deptId 在范围内 / deptFullName 包含车间名
          final bool match;
          if (userDeptId == null && userDeptFull.isEmpty) {
            match = true;
          } else if (userDeptId != null &&
              scope.isNotEmpty &&
              scope.contains(userDeptId)) {
            match = true;
          } else {
            match = userDeptFull.isNotEmpty &&
                deptName.isNotEmpty &&
                userDeptFull.contains(deptName);
          }
          _logger.i('[EditNotice]   人员 userId=$uid nick=${e['nickName']} '
              'deptId=$userDeptId deptFull=$userDeptFull → 保留=$match');
          if (match) {
            people.add({
              'userId': uid,
              'nickName': e['nickName']?.toString() ?? '',
              'deptId': userDeptId,
              'deptFullName': userDeptFull,
            });
          }
        }
      }
      _logger.i('[EditNotice] 最终签收人数=${people.length}, '
          '名单=${people.map((p) => '${p['userId']}/${p['nickName']}').toList()}');
      // 兜底：后端已按 deptId 过滤过，若客户端范围过滤后为空，直接采用后端返回的人
      if (people.isEmpty && list is List && list.isNotEmpty) {
        _logger.i('[EditNotice] 客户端范围过滤后为空，采用后端 deptId 过滤结果 ${list.length} 人');
        for (final e in list) {
          if (e is Map) {
            final uid = e['userId'] is num
                ? (e['userId'] as num).toInt()
                : int.tryParse(e['userId']?.toString() ?? '') ?? e['userId'];
            people.add({
              'userId': uid,
              'nickName': e['nickName']?.toString() ?? '',
              'deptId': int.tryParse(e['deptId']?.toString() ?? ''),
              'deptFullName': e['deptFullName']?.toString() ?? '',
            });
          }
        }
      }
      row['peopleList'] = people;
      row['peopleSelected'] = List<Map<String, dynamic>>.from(people);
      if (mounted) setState(() {});
    } catch (e) {
      _logger.e('_loadAuditRowPeople fail: $e');
    }
  }

  Future<void> _submit() async {
    if (_noticeCtrl.text.trim().isEmpty) {
      showToast('施修方案不能为空');
      return;
    }

    // 二次确认（对齐 Web 端 ElMessageBox.confirm）
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('确认保存'),
        content: const Text('确认保存该条施修方案？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final shuntingNoticeList = <Map<String, dynamic>>[];
    for (final row in _auditRows) {
      final selected = row['peopleSelected'] as List? ?? [];
      for (final p in selected) {
        if (p is Map) {
          shuntingNoticeList.add({
            'auditDeptId': p['deptId'] ?? widget.row['deptId'],
            'auditUserId': p['userId'],
            'auditUserName': p['nickName'] ?? '',
            'shuntingCode': widget.row['code']?.toString() ?? '',
            'shuntingType': 20,
            'status': 0,
            'content': '$_trainNum$_ends车间派工，需派工至班组',
          });
        }
      }
    }

    final body = {
      'code': widget.row['code']?.toString() ?? '',
      'maintenanceNotice': _noticeCtrl.text.trim(),
      'shuntingNoticeList': shuntingNoticeList,
    };

    setState(() => _submitting = true);
    SmartDialog.showLoading(msg: '保存中');
    try {
      final result = await ProductApi().updateUserId(body);
      SmartDialog.dismiss(status: SmartStatus.loading);
      if (!mounted) return;
      // 对齐 Web 端：后端返回 {code: "S_xxx"/"E_xxx", message: "...", data: ...}
      String? resCode;
      String? resMsg;
      if (result is Map) {
        resCode = result['code']?.toString();
        resMsg = result['message']?.toString();
      }
      final ok = resCode == null ||
          resCode.isEmpty ||
          resCode.toLowerCase().startsWith('s_') ||
          resCode == '200';
      if (ok) {
        Navigator.pop(context);
        widget.onSaved();
      } else {
        final msg = (resMsg != null && resMsg.isNotEmpty)
            ? resMsg
            : (resCode != null && resCode.isNotEmpty)
                ? resCode
                : '未知错误';
        showToast('保存失败: $msg');
      }
    } catch (e) {
      SmartDialog.dismiss(status: SmartStatus.loading);
      if (mounted) showToast('保存失败: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _logger.i('[EditNotice] build 渲染: _loading=$_loading '
        '_auditRows数=${_auditRows.length} '
        '明细=${_auditRows.map((r) => '${r['roleName']}(roleId=${r['roleId']},people=${(r['peopleList'] as List?)?.length ?? 0},selected=${(r['peopleSelected'] as List?)?.length ?? 0})').toList()}');
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: Container(
        constraints: const BoxConstraints(maxHeight: 620),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Row(
                      children: [
                        const Text('编辑施修方案',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold)),
                        const Spacer(),
                        IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(context)),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _readonlyRow('机型',
                              widget.row['trainType']?.toString() ?? ''),
                          const SizedBox(height: 8),
                          _readonlyRow(
                              '车号', '$_trainNum${_ends.isNotEmpty ? _ends : ''}'),
                          const SizedBox(height: 8),
                          _readonlyRow(
                              '故障现象', widget.row['faultDescription']?.toString() ?? ''),
                          const SizedBox(height: 12),
                          const Text('施修方案 *',
                              style: TextStyle(
                                  fontSize: 13, color: Colors.grey)),
                          const SizedBox(height: 4),
                          TextField(
                            controller: _noticeCtrl,
                            maxLines: 4,
                            maxLength: 500,
                            decoration: InputDecoration(
                              hintText: '请输入施修方案',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(6),
                              ),
                              counterText: '',
                            ),
                          ),
                          const SizedBox(height: 16),
                          _auditSection(),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('取消'),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: _submitting ? null : _submit,
                          child: Text(_submitting ? '保存中…' : '保存'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _readonlyRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 80,
          child: Text('$label:', style: const TextStyle(color: Colors.grey, fontSize: 14)),
        ),
        Expanded(
          child: Text(value,
              style: const TextStyle(fontSize: 14),
              maxLines: 3,
              overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }

  Widget _auditSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('签收人',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        if (_auditRows.isEmpty)
          const Text('未找到车间调度角色，可手动新增签收人',
              style: TextStyle(color: Colors.orangeAccent, fontSize: 12)),
        for (var i = 0; i < _auditRows.length; i++) ...[
          _auditRow(i),
          const SizedBox(height: 6),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () {
              setState(() {
                _auditRows.add({
                  'roleId': '',
                  'roleName': '',
                  'peopleList': <Map<String, dynamic>>[],
                  'peopleSelected': <Map<String, dynamic>>[],
                });
              });
            },
            icon: const Icon(Icons.add, size: 16),
            label: const Text('新增签收人'),
          ),
        ),
      ],
    );
  }

  Widget _auditRow(int index) {
    final row = _auditRows[index];
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.grey.shade200!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('角色: ',
                  style: TextStyle(fontSize: 13, color: Colors.grey)),
              Expanded(
                child: InkWell(
                  onTap: () async {
                    final v = await _pickSingle(
                      title: '选择角色',
                      items: _allRoles,
                      labelKey: 'roleName',
                    );
                    if (v != null && mounted) {
                      row['roleId'] = v['roleId'];
                      row['roleName'] = v['roleName'];
                      row['peopleSelected'] = <Map<String, dynamic>>[];
                      await _loadAuditRowPeople(row);
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade300!),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      row['roleName']?.toString().isEmpty == true
                          ? '请选择'
                          : row['roleName']?.toString() ?? '请选择',
                      style: TextStyle(
                        fontSize: 13,
                        color: row['roleName']?.toString().isEmpty == true
                            ? Colors.grey
                            : Colors.black,
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                iconSize: 18,
                color: Colors.red,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: _auditRows.length > 1
                    ? () => setState(() => _auditRows.removeAt(index))
                    : null,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _multiPicker(
            selected: row['peopleSelected'] as List<Map<String, dynamic>>,
            candidates: row['peopleList'] as List<Map<String, dynamic>>,
            labelKey: 'nickName',
            onChanged: (v) {
              setState(() => row['peopleSelected'] = v);
            },
          ),
        ],
      ),
    );
  }

  Future<Map<String, dynamic>?> _pickSingle({
    required String title,
    required List<Map<String, dynamic>> items,
    required String labelKey,
  }) async {
    if (!mounted) return null;
    String keyword = '';
    List<Map<String, dynamic>> filtered = List.from(items);
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setDialog) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText: '搜索',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) {
                    setDialog(() {
                      keyword = v.trim();
                      filtered = keyword.isEmpty
                          ? List.from(items)
                          : items.where((e) {
                              final n = e[labelKey]?.toString() ?? '';
                              return n.contains(keyword);
                            }).toList();
                    });
                  },
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final item = filtered[i];
                      return ListTile(
                        title: Text(item[labelKey]?.toString() ?? ''),
                        onTap: () => Navigator.pop(ctx, item),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _multiPicker({
    required List<Map<String, dynamic>> selected,
    required List<Map<String, dynamic>> candidates,
    required String labelKey,
    required ValueChanged<List<Map<String, dynamic>>> onChanged,
  }) {
    return InkWell(
      onTap: () async {
        String keyword = '';
        Set<String> picked = selected
            .map((e) => '${e['userId']}')
            .toSet();
        List<Map<String, dynamic>> filtered = List.from(candidates);
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx2, setDialog) => AlertDialog(
              title: const Text('选择人员'),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        hintText: '搜索',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (v) {
                        setDialog(() {
                          keyword = v.trim();
                          filtered = keyword.isEmpty
                              ? List.from(candidates)
                              : candidates.where((e) {
                                  final n = e[labelKey]?.toString() ?? '';
                                  return n.contains(keyword);
                                }).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final item = filtered[i];
                          final id = '${item['userId'] ?? ''}';
                          final checked = picked.contains(id);
                          return CheckboxListTile(
                            title: Text(item[labelKey]?.toString() ?? ''),
                            value: checked,
                            onChanged: (_) {
                              setDialog(() {
                                if (picked.contains(id)) {
                                  picked.remove(id);
                                } else {
                                  picked.add(id);
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('确定'),
                ),
              ],
            ),
          ),
        );
        if (ok == true) {
          final v = candidates.where((e) {
            final id = '${e['userId'] ?? ''}';
            return picked.contains(id);
          }).toList();
          onChanged(v);
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey.shade300!),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Expanded(
              child: selected.isEmpty
                  ? const Text('请选择',
                      style: TextStyle(color: Colors.grey, fontSize: 14))
                  : Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: selected.map((e) {
                        return Container(
                          padding: const EdgeInsets.only(
                              left: 8, right: 4, top: 2, bottom: 2),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: Colors.blue.shade200),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                e[labelKey]?.toString() ?? '',
                                style: const TextStyle(
                                    fontSize: 12, color: Colors.blue),
                              ),
                              const SizedBox(width: 2),
                              InkWell(
                                onTap: () {
                                  onChanged(selected
                                      .where((p) =>
                                          '${p['userId']}' != '${e['userId']}')
                                      .toList());
                                },
                                child: const Icon(Icons.close,
                                    size: 13, color: Colors.blue),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
            ),
            const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
          ],
        ),
      ),
    );
  }
}
