import '../../index.dart';
import '../vehicle28/jt28_list_from_progress.dart';

// ============================================================================
// 新总览接口 VO（按车间聚合）
// ============================================================================

/// 自检/互检/专检阶段进度：{total, complete, percent}
class _InspectionProgress {
  final int total;
  final int complete;
  final double percent;
  _InspectionProgress({
    required this.total,
    required this.complete,
    required this.percent,
  });
  factory _InspectionProgress.fromJson(dynamic json) {
    if (json is Map<String, dynamic>) {
      return _InspectionProgress(
        total: (json['total'] as num?)?.toInt() ?? 0,
        complete: (json['complete'] as num?)?.toInt() ?? 0,
        percent: (json['percent'] as num?)?.toDouble() ?? 0.0,
      );
    }
    return _InspectionProgress(total: 0, complete: 0, percent: 0);
  }
}

/// 范围作业 或 机统28 的三阶段
class _InspectionStage {
  final _InspectionProgress self;
  final _InspectionProgress mutual;
  final _InspectionProgress special;
  _InspectionStage({
    required this.self,
    required this.mutual,
    required this.special,
  });
  factory _InspectionStage.fromJson(dynamic json) {
    if (json is Map<String, dynamic>) {
      return _InspectionStage(
        self: _InspectionProgress.fromJson(json['self']),
        mutual: _InspectionProgress.fromJson(json['mutual']),
        special: _InspectionProgress.fromJson(json['special']),
      );
    }
    return _InspectionStage(
      self: _InspectionProgress(total: 0, complete: 0, percent: 0),
      mutual: _InspectionProgress(total: 0, complete: 0, percent: 0),
      special: _InspectionProgress(total: 0, complete: 0, percent: 0),
    );
  }
}

/// 每个车间一条
class _WorkshopOverview {
  final int workshopId;
  final String workshopName;
  final int completePackageCount;
  final int totalPackageCount;
  final _InspectionStage scopeWork; // 范围作业
  final _InspectionStage jt28Work; // 机统28作业
  _WorkshopOverview({
    required this.workshopId,
    required this.workshopName,
    required this.completePackageCount,
    required this.totalPackageCount,
    required this.scopeWork,
    required this.jt28Work,
  });
  factory _WorkshopOverview.fromJson(Map<String, dynamic> json) {
    return _WorkshopOverview(
      workshopId: (json['workshopId'] as num?)?.toInt() ?? 0,
      workshopName: json['workshopName']?.toString() ?? '',
      completePackageCount:
          (json['completePackageCount'] as num?)?.toInt() ?? 0,
      totalPackageCount: (json['totalPackageCount'] as num?)?.toInt() ?? 0,
      scopeWork: _InspectionStage.fromJson(json['scopeWork']),
      jt28Work: _InspectionStage.fromJson(json['jt28Work']),
    );
  }
}

/// tile 类型：影响颜色/图标和点击跳转
enum _TileKind {
  rangeSelf,
  rangeMutual,
  rangeSpecial,
  jt28Self,
  jt28Mutual,
  jt28Special,
}

// ============================================================================
// 作业进度主页面
// ============================================================================

class WorkProgressPage extends StatefulWidget {
  final Map<String, dynamic>? trainInfo;
  const WorkProgressPage({super.key, this.trainInfo});

  @override
  State<WorkProgressPage> createState() => _WorkProgressPageState();
}

class _WorkProgressPageState extends State<WorkProgressPage> {
  var logger = AppLogger.logger;

  /// 新接口返回的车间列表（有机车数据的）
  List<_WorkshopOverview> _overviewList = [];
  bool _isLoadingDeptProgress = false;

  // 下拉列表数据
  final List<(String code, String name)> _mainNodeOptions = [];
  final List<(String code, String name)> _scheduleNodeOptions = [];
  final List<(int id, String name)> _workshopOptions = [];           // 全部车间（父部门 id=101）
  final Map<int, List<(int id, String name)>> _teamsByWorkshopId = {}; // 按车间懒加载的班组

  /// 筛选条件：null = 全部
  int? _selectedWorkshopId;
  String? _selectedNodeCode;
  String? _selectedScheduleCode;
  int? _selectedTeamId;

  @override
  void initState() {
    super.initState();
    _loadFilterOptions(); // 内部会完成后再 setState 到 _mainNodeOptions
    getWorkProgress();
  }

  /// 一次性加载工序节点；排程节点/车间/班组按需加载
  Future<void> _loadFilterOptions() async {
    final api = ProductApi();
    String? defaultNodeCode;
    // 工序节点
    try {
      final nodes = await api.getRepairMainNode();
      final trainInfo = widget.trainInfo ?? <String, dynamic>{};
      defaultNodeCode = trainInfo['repairMainNodeCode']?.toString();
      setState(() {
        _mainNodeOptions
          ..clear()
          ..addAll(nodes
              .whereType<Map<String, dynamic>>()
              .map((e) => (
                    e['repairMainNodeCode']?.toString() ?? '',
                    e['repairMainNodeName']?.toString() ?? '',
                  ))
              .where((e) => e.$1.isNotEmpty));
        // 默认工序节点必须是下拉列表里真实存在的值，否则 DropdownButton 断言会炸
        if (defaultNodeCode != null && defaultNodeCode.isNotEmpty) {
          final exists = _mainNodeOptions.any((e) => e.$1 == defaultNodeCode);
          _selectedNodeCode = exists ? defaultNodeCode : null;
        }
      });
      // 排程节点跟着工序节点一起加载（联动）
      final effectiveNodeCode = _selectedNodeCode;
      if (effectiveNodeCode != null && effectiveNodeCode.isNotEmpty) {
        await _loadScheduleNodesForMainNode(effectiveNodeCode);
      }
    } catch (_) {}
    // 车间
    try {
      final res = await api.getDeptTreeByParentIdList(
        queryParametrs: {'parentIdList': 101},
      );
      if (res is List && res.isNotEmpty) {
        final children = res[0]['children'];
        if (children is List && mounted) {
          setState(() {
            _workshopOptions
              ..clear()
              ..addAll(children
                  .whereType<Map<String, dynamic>>()
                  .map((e) => ((e['deptId'] as num?)?.toInt() ?? 0,
                      e['deptName']?.toString() ?? ''))
                  .where((e) => e.$1 != 0 && e.$2.isNotEmpty));
          });
        }
      }
    } catch (_) {}
  }

  /// 根据工序节点加载排程节点（刘玉珂接口: /trainScheduleTemplate/getTemplateNodeByProcCodeAndMainNodeCode）
  Future<void> _loadScheduleNodesForMainNode(String? mainNodeCode) async {
    if (mainNodeCode == null || mainNodeCode.isEmpty) {
      setState(() { _scheduleNodeOptions.clear(); });
      return;
    }
    final trainInfo = widget.trainInfo ?? <String, dynamic>{};
    final procCode = trainInfo['repairProcCode']?.toString();
    if (procCode == null || procCode.isEmpty) {
      setState(() { _scheduleNodeOptions.clear(); });
      return;
    }
    try {
      final api = ProductApi();
      final res = await api.getTemplateNodeByProcCodeAndMainNodeCode(
        queryParametrs: {
          'procCode': procCode,
          'repairMainNodeCode': mainNodeCode,
        },
      );
      if (!mounted) return;
      setState(() {
        _scheduleNodeOptions
          ..clear()
          ..addAll(res
              .map((e) => (
                    e['scheduleNodeCode']?.toString() ??
                        e['code']?.toString() ??
                        '',
                    e['scheduleNodeName']?.toString() ??
                        e['name']?.toString() ??
                        '',
                  ))
              .where((e) => e.$1.isNotEmpty));
        // 如果当前排程节点值不在下拉列表里 → 置 null（避免 DropdownButton 断言）
        if (_selectedScheduleCode != null &&
            !_scheduleNodeOptions.any((e) => e.$1 == _selectedScheduleCode)) {
          _selectedScheduleCode = null;
        }
      });
    } catch (_) {
      if (mounted) setState(() { _scheduleNodeOptions.clear(); });
    }
  }

  /// 按车间懒加载班组（和 jt28_dispatch_page._loadTeamsForWorkshopsById 同款）
  Future<void> _loadTeamsForWorkshopById(int workshopId) async {
    if (_teamsByWorkshopId.containsKey(workshopId)) return;
    try {
      final res = await ProductApi().getDeptTreeByParentIdList(
        queryParametrs: {'parentIdList': workshopId},
      );
      if (res is List && res.isNotEmpty) {
        final children = res[0]['children'];
        if (children is List && mounted) {
          setState(() {
            _teamsByWorkshopId[workshopId] = children
                .whereType<Map<String, dynamic>>()
                .map((e) => ((e['deptId'] as num?)?.toInt() ?? 0,
                    e['deptName']?.toString() ?? ''))
                .where((e) => e.$1 != 0 && e.$2.isNotEmpty)
                .toList();
          });
        } else if (mounted) {
          setState(() => _teamsByWorkshopId[workshopId] = []);
        }
      }
    } catch (_) {
      if (mounted) setState(() => _teamsByWorkshopId[workshopId] = []);
    }
  }

  Future<void> getWorkProgress() async {
    try {
      setState(() => _isLoadingDeptProgress = true);
      final trainInfo = widget.trainInfo ?? <String, dynamic>{};
      final query = <String, dynamic>{
        'trainEntryCode': trainInfo['code'],
      };
      // 工序节点：默认从上一页带；用户选"全部"或未选则不传
      final nodeCode = _selectedNodeCode ?? trainInfo['repairMainNodeCode'];
      if (nodeCode != null && nodeCode.toString().isNotEmpty) {
        query['repairMainNodeCode'] = nodeCode;
      }
      // 排程节点：同上
      final schedCode = _selectedScheduleCode ?? trainInfo['scheduleNodeCode'];
      if (schedCode != null && schedCode.toString().isNotEmpty) {
        query['scheduleNodeCode'] = schedCode;
      }
      // 车间（可多选，当前下拉单选=取一个车间id放进数组；全部=不传）
      if (_selectedWorkshopId != null) {
        query['workshopIdList'] = [_selectedWorkshopId];
      }
      // 班组（同上）
      if (_selectedTeamId != null) {
        query['teamIdList'] = [_selectedTeamId];
      }
      final r = await ProductApi().getWorkProgressOverview(
        queryParametrs: query,
      );
      if (!mounted) return;
      if (r is List) {
        setState(() {
          _overviewList = r
              .whereType<Map<String, dynamic>>()
              .map((e) => _WorkshopOverview.fromJson(e))
              .toList();
        });
      }
      setState(() => _isLoadingDeptProgress = false);
    } catch (e) {
      logger.e('获取作业进度数据失败: $e');
      if (!mounted) return;
      setState(() => _isLoadingDeptProgress = false);
    }
  }

  Future<void> _refreshData() async {
    getWorkProgress();
  }

  List<_WorkshopOverview> get _visibleDepts => _selectedWorkshopId == null
      ? _overviewList
      : _overviewList
          .where((d) => d.workshopId == _selectedWorkshopId)
          .toList();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('作业进度'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _isLoadingDeptProgress ? null : _refreshData,
            tooltip: '刷新',
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoadingDeptProgress && _overviewList.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_overviewList.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inbox_outlined, size: 56, color: Colors.grey[400]),
            const SizedBox(height: 12),
            Text(
              '暂无作业进度数据',
              style: TextStyle(fontSize: 15, color: Colors.grey[600]),
            ),
          ],
        ),
      );
    }
    return Column(
      children: [
        _buildFilterBar(),
        Expanded(child: _buildDeptList()),
      ],
    );
  }

  Widget _buildFilterBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _buildNodeDropdown()),
              const SizedBox(width: 10),
              Expanded(child: _buildScheduleNodeDropdown()),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _buildWorkshopDropdown()),
              const SizedBox(width: 10),
              Expanded(child: _buildTeamDropdown()),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNodeDropdown() {
    return _buildFilterBox(
      icon: Icons.account_tree_outlined,
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: _selectedNodeCode,
          hint: const Text('工序节点：全部',
              style: TextStyle(
                fontSize: 13,
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w500,
              )),
          style: const TextStyle(
            fontSize: 13,
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w500,
          ),
          items: [
            const DropdownMenuItem(
              value: null,
              child: Text('工序节点：全部',
                  overflow: TextOverflow.ellipsis),
            ),
            ..._mainNodeOptions.map((e) => DropdownMenuItem(
                  value: e.$1,
                  child: Text('工序节点：${e.$2}',
                      overflow: TextOverflow.ellipsis),
                )),
          ],
          onChanged: (v) async {
            setState(() {
              _selectedNodeCode = v;
              // 换工序节点 → 清空已选排程节点
              _selectedScheduleCode = null;
            });
            // 选了具体工序节点 → 加载对应排程节点
            await _loadScheduleNodesForMainNode(v);
            getWorkProgress();
          },
        ),
      ),
    );
  }

  Widget _buildScheduleNodeDropdown() {
    return _buildFilterBox(
      icon: Icons.schedule_outlined,
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: _selectedScheduleCode,
          // 没选工序节点 → 排程节点不可用
          hint: Text(
            _selectedNodeCode == null
                ? '先选工序节点'
                : (_scheduleNodeOptions.isEmpty ? '排程节点：全部' : '排程节点：全部'),
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w500,
            ),
          ),
          style: const TextStyle(
            fontSize: 13,
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w500,
          ),
          items: [
            const DropdownMenuItem(
              value: null,
              child: Text('排程节点：全部',
                  overflow: TextOverflow.ellipsis),
            ),
            ..._scheduleNodeOptions.map((e) => DropdownMenuItem(
                  value: e.$1,
                  child: Text('排程节点：${e.$2}',
                      overflow: TextOverflow.ellipsis),
                )),
          ],
          onChanged: _selectedNodeCode == null
              ? null
              : (v) {
                  setState(() => _selectedScheduleCode = v);
                  getWorkProgress();
                },
        ),
      ),
    );
  }

  Widget _buildWorkshopDropdown() {
    return _buildFilterBox(
      icon: Icons.business_outlined,
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          isExpanded: true,
          value: _selectedWorkshopId,
          hint: const Text('车间：全部',
              style: TextStyle(
                fontSize: 13,
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w500,
              )),
          style: const TextStyle(
            fontSize: 13,
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w500,
          ),
          items: [
            const DropdownMenuItem(
              value: null,
              child: Text('车间：全部', overflow: TextOverflow.ellipsis),
            ),
            ..._workshopOptions.map((e) => DropdownMenuItem(
                  value: e.$1,
                  child: Text('车间：${e.$2}',
                      overflow: TextOverflow.ellipsis),
                )),
          ],
          onChanged: (v) async {
            setState(() {
              _selectedWorkshopId = v;
              // 换车间时清空之前选的班组
              _selectedTeamId = null;
            });
            // 选了具体车间 → 懒加载班组
            if (v != null) {
              await _loadTeamsForWorkshopById(v);
            }
            getWorkProgress();
          },
        ),
      ),
    );
  }

  Widget _buildTeamDropdown() {
    final teams = (_selectedWorkshopId != null)
        ? _teamsByWorkshopId[_selectedWorkshopId] ?? const []
        : const <(int, String)>[];
    return _buildFilterBox(
      icon: Icons.groups_outlined,
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          isExpanded: true,
          value: _selectedTeamId,
          // 没选车间 → 班组下拉不可用
          isDense: true,
          hint: Text(
            _selectedWorkshopId == null
                ? '先选车间'
                : (teams.isEmpty ? '班组：全部' : '班组：全部'),
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w500,
            ),
          ),
          style: const TextStyle(
            fontSize: 13,
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w500,
          ),
          items: [
            const DropdownMenuItem(
              value: null,
              child: Text('班组：全部', overflow: TextOverflow.ellipsis),
            ),
            ...teams.map((e) => DropdownMenuItem(
                  value: e.$1,
                  child: Text('班组：${e.$2}',
                      overflow: TextOverflow.ellipsis),
                )),
          ],
          onChanged: _selectedWorkshopId == null
              ? null
              : (v) {
                  setState(() => _selectedTeamId = v);
                  getWorkProgress();
                },
        ),
      ),
    );
  }

  Widget _buildFilterBox({required IconData icon, required Widget child}) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: const Color(0xFF64748B)),
          const SizedBox(width: 6),
          Expanded(child: child),
        ],
      ),
    );
  }

  Widget _buildDeptList() {
    final depts = _visibleDepts;
    if (depts.isEmpty) {
      return Center(
        child: Text(
          '该车间暂无作业进度数据',
          style: TextStyle(fontSize: 14, color: Colors.grey[600]),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _refreshData,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        itemCount: depts.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          return _buildDeptCard(depts[index]);
        },
      ),
    );
  }

  Widget _buildDeptCard(_WorkshopOverview d) {
    final totalPct = (d.totalPackageCount > 0)
        ? (d.completePackageCount / d.totalPackageCount)
        : 0.0;
    final allDone = d.totalPackageCount > 0 &&
        d.completePackageCount == d.totalPackageCount;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A0F172A),
            blurRadius: 10,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 卡片头
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text('车间',
                      style: TextStyle(
                          fontSize: 10,
                          color: Color(0xFF2563EB),
                          fontWeight: FontWeight.w600)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    d.workshopName,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                Text(
                  '${d.completePackageCount}/${d.totalPackageCount}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: allDone
                        ? const Color(0xFF10B981)
                        : const Color(0xFF2563EB),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: totalPct,
                backgroundColor: const Color(0xFFE2E8F0),
                valueColor: AlwaysStoppedAnimation<Color>(
                  allDone
                      ? const Color(0xFF10B981)
                      : const Color(0xFF2563EB),
                ),
                minHeight: 4,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildKindGroup(
                  title: '范围作业进度',
                  entries: [
                    ('自检', d.scopeWork.self, _TileKind.rangeSelf),
                    ('互检', d.scopeWork.mutual, _TileKind.rangeMutual),
                    ('专检', d.scopeWork.special, _TileKind.rangeSpecial),
                  ],
                  workshopId: d.workshopId,
                ),
                const SizedBox(height: 10),
                _buildKindGroup(
                  title: '机统28作业进度',
                  entries: [
                    ('自检', d.jt28Work.self, _TileKind.jt28Self),
                    ('互检', d.jt28Work.mutual, _TileKind.jt28Mutual),
                    ('专检', d.jt28Work.special, _TileKind.jt28Special),
                  ],
                  workshopId: d.workshopId,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKindGroup({
    required String title,
    required List<(String label, _InspectionProgress p, _TileKind kind)> entries,
    required int workshopId,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 5),
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFF64748B),
            ),
          ),
        ),
        for (var i = 0; i < entries.length; i++) ...[
          _buildKindTile(
            label: entries[i].$1,
            p: entries[i].$2,
            kind: entries[i].$3,
            workshopId: workshopId,
          ),
          if (i < entries.length - 1) const SizedBox(height: 6),
        ],
      ],
    );
  }

  Widget _buildKindTile({
    required String label,
    required _InspectionProgress p,
    required _TileKind kind,
    required int workshopId,
  }) {
    final total = p.total;
    final complete = p.complete;
    final color = _colorFor(kind);
    final icon = _iconFor(kind);
    final isJt28 =
        kind == _TileKind.jt28Self ||
        kind == _TileKind.jt28Mutual ||
        kind == _TileKind.jt28Special;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: total == 0
          ? null
          : () {
              final trainInfo = widget.trainInfo ?? <String, dynamic>{};
              if (isJt28) {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => Jt28ListFromProgress(
                      deptName: '',
                      trainType: trainInfo['typeName']?.toString(),
                      processMainNode:
                          trainInfo['repairMainNodeName']?.toString() ??
                          '',
                      repairProcCode:
                          trainInfo['repairProcCode']?.toString(),
                      trainEntryCode: trainInfo['code']?.toString(),
                      machineModel: trainInfo['typeCode']?.toString(),
                    ),
                  ),
                );
              } else {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _RangeInspectionListPage(
                      title: '范围$label',
                      deptName: '',
                      trainEntryCode: trainInfo['code']?.toString(),
                      deptId: workshopId,
                    ),
                  ),
                );
              }
            },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFEEF2F7)),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Icon(icon, size: 16, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(label,
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A))),
                      const Spacer(),
                      Text(
                        total == 0 ? '—' : '$complete/$total',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: total == 0
                              ? const Color(0xFF94A3B8)
                              : color,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: total == 0 ? 0 : (p.percent / 100.0).clamp(0, 1),
                      backgroundColor: const Color(0xFFE2E8F0),
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                      minHeight: 4,
                    ),
                  ),
                ],
              ),
            ),
            if (total > 0) ...[
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right,
                  size: 18, color: Color(0xFF94A3B8)),
            ],
          ],
        ),
      ),
    );
  }

  Color _colorFor(_TileKind kind) {
    switch (kind) {
      case _TileKind.rangeSelf:
        return const Color(0xFF2563EB);
      case _TileKind.rangeMutual:
        return const Color(0xFFF59E0B);
      case _TileKind.rangeSpecial:
        return const Color(0xFF0EA5E9);
      case _TileKind.jt28Self:
      case _TileKind.jt28Mutual:
      case _TileKind.jt28Special:
        return const Color(0xFF8B5CF6);
    }
  }

  IconData _iconFor(_TileKind kind) {
    switch (kind) {
      case _TileKind.rangeSelf:
      case _TileKind.jt28Self:
        return Icons.build_outlined;
      case _TileKind.rangeMutual:
      case _TileKind.jt28Mutual:
        return Icons.people_outline;
      case _TileKind.rangeSpecial:
      case _TileKind.jt28Special:
        return Icons.verified_user_outlined;
    }
  }
}

// ============================================================================
// 二级页面：范围自检列表（作业包）
// ============================================================================
class _RangeSelfListPage extends StatefulWidget {
  final String? deptName;
  final String? trainEntryCode;
  final int? deptId;
  final String? repairMainNodeCode;
  final String? repairMainNodeName;
  final String? repairProcCode;
  final String? trainNum;
  final String? typeName;
  final String? typeCode;
  const _RangeSelfListPage({
    this.deptName,
    this.trainEntryCode,
    this.deptId,
    this.repairMainNodeCode,
    this.repairMainNodeName,
    this.repairProcCode,
    this.trainNum,
    this.typeName,
    this.typeCode,
  });
  @override
  State<_RangeSelfListPage> createState() => _RangeSelfListPageState();
}

class _RangeSelfListPageState extends State<_RangeSelfListPage> {
  // TODO: 后端接口就绪后替换为真实数据
  final List<Map<String, dynamic>> _items = const [
    {
      'packageName': '制动系统检查',
      'totalCount': 8,
      'completeCount': 5,
      'ownerName': '张三',
      'startTime': '2026-11-09 08:30',
      'endTime': '2026-11-09 14:20',
    },
    {
      'packageName': '走行部检修',
      'totalCount': 12,
      'completeCount': 12,
      'ownerName': '李四',
      'startTime': '2026-11-09 08:00',
      'endTime': '2026-11-09 12:40',
    },
    {
      'packageName': '车钩缓冲装置',
      'totalCount': 6,
      'completeCount': 0,
      'ownerName': '王五',
      'startTime': '',
      'endTime': '',
    },
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
            '${widget.deptName ?? ''} · ${widget.repairMainNodeName ?? ''} · 范围自检'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: _items.isEmpty
          ? const Center(child: Text('暂无可检作业包'))
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              itemCount: _items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) => _buildItem(_items[index]),
            ),
    );
  }

  Widget _buildItem(Map<String, dynamic> it) {
    final total =
        it['totalCount'] ?? it['taskContentItemTotal'] ?? it['totalTaskCount'] ?? 0;
    final done = it['completeCount'] ?? it['completeTaskCount'] ?? 0;
    final doneW = it['startTime'] ?? it['operateTime'] ?? it['beginTime'] ?? '';
    final endT = it['endTime'] ?? it['completeTime'] ?? it['finishTime'] ?? '';
    final owner = it['ownerName'] ?? it['workUserName'] ?? it['repairPersonnelName'] ?? '';
    final pct = (total > 0) ? (done / total) : 0.0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  it['packageName'] ?? it['name'] ?? '作业包',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              Text('$done/$total',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: done == total && total > 0
                        ? const Color(0xFF10B981)
                        : const Color(0xFF2563EB),
                  )),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: pct,
              backgroundColor: const Color(0xFFE2E8F0),
              valueColor: AlwaysStoppedAnimation<Color>(
                  done == total && total > 0
                      ? const Color(0xFF10B981)
                      : const Color(0xFF2563EB)),
              minHeight: 4,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _mini('作业者', owner),
              _mini('开工时间', doneW),
              _mini('完工时间', endT),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mini(String label, String val) {
    return RichText(
      text: TextSpan(
        text: '$label: ',
        style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
        children: [
          TextSpan(
              text: (val.isEmpty ? '—' : val),
              style: const TextStyle(
                  color: Color(0xFF0F172A), fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

// ============================================================================
// 二级页面：范围互检 / 范围专检（按风险等级归纳）
// ============================================================================
class _RangeInspectionListPage extends StatefulWidget {
  final String title;
  final String? deptName;
  final String? trainEntryCode;
  final int? deptId;
  const _RangeInspectionListPage({
    required this.title,
    this.deptName,
    this.trainEntryCode,
    this.deptId,
  });
  @override
  State<_RangeInspectionListPage> createState() =>
      _RangeInspectionListPageState();
}

class _RangeInspectionListPageState extends State<_RangeInspectionListPage> {
  // TODO: 后端接口就绪后替换为真实数据
  final List<Map<String, dynamic>> _items = const [
    {
      'packageName': '制动压力试验',
      'riskLevelName': '高风险',
      'status': 4,
      'ownerName': '李工',
      'startTime': '2026-11-09 09:00',
      'endTime': '2026-11-09 10:30',
    },
    {
      'packageName': '车钩连挂试验',
      'riskLevelName': '高风险',
      'status': 4,
      'ownerName': '李工',
      'startTime': '2026-11-09 10:35',
      'endTime': '2026-11-09 11:20',
    },
    {
      'packageName': '轮对探伤检查',
      'riskLevelName': '中风险',
      'status': 3,
      'ownerName': '王工',
      'startTime': '2026-11-09 08:00',
      'endTime': '',
    },
    {
      'packageName': '弹簧组外观',
      'riskLevelName': '中风险',
      'status': 4,
      'ownerName': '王工',
      'startTime': '2026-11-09 13:00',
      'endTime': '2026-11-09 13:40',
    },
    {
      'packageName': '螺栓紧固检查',
      'riskLevelName': '低风险',
      'status': 4,
      'ownerName': '赵工',
      'startTime': '2026-11-09 08:20',
      'endTime': '2026-11-09 09:00',
    },
  ];

  @override
  Widget build(BuildContext context) {
    final groups = _groupByRiskLevel(_items);
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.deptName ?? ''} · ${widget.title}'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: _items.isEmpty
          ? Center(child: Text('暂无${widget.title}数据'))
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              itemCount: groups.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final g = groups[index];
                return _buildGroup(g.$1, g.$2);
              },
            ),
    );
  }

  List<(String, List<Map<String, dynamic>>)> _groupByRiskLevel(
      List<Map<String, dynamic>> list) {
    final map = <String, List<Map<String, dynamic>>>{};
    for (final it in list) {
      final key = it['riskLevelName']?.toString() ??
          it['riskLevel']?.toString() ??
          '未分级';
      map.putIfAbsent(key, () => []).add(it);
    }
    return map.entries.map((e) => (e.key, e.value)).toList();
  }

  Widget _buildGroup(String risk, List<Map<String, dynamic>> items) {
    final total = items.length;
    final done = items.where((e) {
      final s = e['status'] ?? e['completeStatus'];
      return s == 4 || s == '4' || s == 1;
    }).length;
    final color = _colorForRisk(risk);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(12)),
            ),
            child: Row(
              children: [
                Icon(Icons.shield_outlined, size: 16, color: color),
                const SizedBox(width: 6),
                Text(risk,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: color,
                    )),
                const Spacer(),
                Text('$done/$total',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: color,
                    )),
              ],
            ),
          ),
          ...items.map((it) => _buildItem(it)),
        ],
      ),
    );
  }

  Widget _buildItem(Map<String, dynamic> it) {
    final owner =
        it['ownerName'] ?? it['workUserName'] ?? it['checkerName'] ?? '';
    final startT =
        it['startTime'] ?? it['operateTime'] ?? it['beginTime'] ?? '';
    final endT =
        it['endTime'] ?? it['completeTime'] ?? it['finishTime'] ?? '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: const BoxDecoration(
          border: Border(
              top: BorderSide(color: Color(0xFFF1F5F9), width: 1))),
      child: Row(
        children: [
          Expanded(
            child: Text(
              it['packageName'] ??
                  it['name'] ??
                  it['taskContentName'] ??
                  '作业项',
              style: const TextStyle(fontSize: 13, color: Color(0xFF0F172A)),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('作业者: ${owner.isEmpty ? '—' : owner}',
                  style: const TextStyle(
                      fontSize: 11, color: Color(0xFF64748B))),
              Text('${startT.isEmpty ? '—' : startT} → ${endT.isEmpty ? '—' : endT}',
                  style: const TextStyle(
                      fontSize: 10, color: Color(0xFF94A3B8))),
            ],
          ),
        ],
      ),
    );
  }

  Color _colorForRisk(String risk) {
    final n = risk.trim();
    if (n.contains('一') || n.contains('高') || n.contains('1')) {
      return const Color(0xFFDC2626);
    }
    if (n.contains('二') || n.contains('中') || n.contains('2')) {
      return const Color(0xFFF59E0B);
    }
    if (n.contains('三') || n.contains('低') || n.contains('3')) {
      return const Color(0xFF22C55E);
    }
    return const Color(0xFF64748B);
  }
}
