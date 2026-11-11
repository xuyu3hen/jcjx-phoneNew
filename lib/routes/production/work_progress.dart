import '../../index.dart';
import '../../models/progress.dart';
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
  /// 修程 code（从检修进度页传入，优先用于查工序节点）
  final String? repairProcCode;
  /// 修程名称（从检修进度页传入）
  final String? repairProcName;
  const WorkProgressPage({super.key, this.trainInfo, this.repairProcCode, this.repairProcName});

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
  final List<(int id, String name)> _workshopOptions = []; // 全部车间（父部门 id=101）

  /// 筛选条件：null = 全部
  int? _selectedWorkshopId;
  String? _selectedNodeCode;
  String? _selectedScheduleCode;

  @override
  void initState() {
    super.initState();
    // print 兜底：确保控制台一定能看到，不受 logger 配置影响
    final trainInfo = widget.trainInfo ?? <String, dynamic>{};
    print('══════════════════════════════════════════════════════');
    print('[作业进度] initState 被调用');
    print('[作业进度] repairProcCode=${widget.repairProcCode}');
    print('[作业进度] repairProcName=${widget.repairProcName}');
    print('[作业进度] trainInfo keys=${trainInfo.keys.toList()}');
    print('[作业进度] trainInfo=${trainInfo.toString()}');
    print('══════════════════════════════════════════════════════');
    _loadFilterOptions();
    // getWorkProgress 由 _loadFilterOptions 在确定默认工序节点后统一触发
  }

  /// 一次性加载工序节点（带修程过滤）；排程节点/车间/班组按需加载
  Future<void> _loadFilterOptions() async {
    final api = ProductApi();
    final trainInfo = widget.trainInfo ?? <String, dynamic>{};
    // 修程编码：优先用机车数据 locoInfo 里的 repairProcCode（和 submit_28.dart 一致），
    // 不用修程列表的 UUID code（那个是错的）
    final repairProcCode = (trainInfo['repairProcCode'] ??
            trainInfo['repair_procode'] ??
            trainInfo['procCode'] ??
            widget.repairProcCode)
        ?.toString() ??
        '';
    logger.i('[作业进度] trainInfo keys=${trainInfo.keys.toList()}');
    logger.i('[作业进度] repairProcCode=$repairProcCode (来源=${trainInfo['repairProcCode'] != null ? "locoInfo" : widget.repairProcCode != null ? "列表页带入(兜底)" : "空"})');
    print('[作业进度] repairProcCode=$repairProcCode');

    // ① 工序节点：GET /subparts/repairMainNode/selectAll —— 带修程过滤
    print('──────────────────────────────────────────────────────');
    print('[作业进度] 开始查工序节点 repairProcCode=$repairProcCode');
    print('──────────────────────────────────────────────────────');
    try {
      final query = <String, dynamic>{'pageNum': 0, 'pageSize': 0};
      if (repairProcCode.isNotEmpty) {
        query['repairProcCode'] = repairProcCode;
      }
      logger.i('======================================================');
      logger.i('[作业进度][API:工序节点] GET /subparts/repairMainNode/selectAll');
      logger.i('[作业进度][API:工序节点][入参] $query');
      print('[作业进度][API:工序节点] 入参=$query');
      final r = await api.getRepairMainNodeAll(queryParametrs: query);
      logger.i('[作业进度][API:工序节点][返回] code=${r.code} total=${r.total} rows=${r.rows?.length ?? 0}');
      final rowsJson = r.rows?.map((e) => e.toJson()).toList() ?? [];
      logger.i('[作业进度][API:工序节点][完整JSON] $rowsJson');
      print('[作业进度][API:工序节点] 返回 code=${r.code} total=${r.total} rows=${r.rows?.length ?? 0}');
      print('[作业进度][API:工序节点] 完整JSON=$rowsJson');
      final rows = r.rows ?? const [];
      // 计算机车当前工序节点：优先取 trainRepairScheduleReal.currentNode=true 的节点，
      // 兜底取 trainInfo.repairMainNodeCode
      String? currentNodeCode;
      final scheduleReal = trainInfo['trainRepairScheduleReal'];
      if (scheduleReal is Map<String, dynamic>) {
        if (scheduleReal['currentNode'] == true) {
          currentNodeCode = scheduleReal['repairMainNodeCode']?.toString();
        }
      }
      currentNodeCode ??= trainInfo['repairMainNodeCode']?.toString();
      setState(() {
        _mainNodeOptions
          ..clear()
          ..addAll(rows
              .map((e) => ((e.code?.toString() ?? ''),
                  (e.name?.toString() ?? '')))
              .where((e) => e.$1.isNotEmpty));
        // 默认选中机车当前工序节点（若在下拉列表中存在）
        if (currentNodeCode != null && currentNodeCode.isNotEmpty) {
          final exists = _mainNodeOptions.any((e) => e.$1 == currentNodeCode);
          _selectedNodeCode = exists ? currentNodeCode : null;
        } else {
          _selectedNodeCode = null;
        }
        logger.i('[作业进度-工序节点] 下拉列表共 ${_mainNodeOptions.length} 项: $_mainNodeOptions');
        logger.i('[作业进度-工序节点] 当前节点=$currentNodeCode 默认选中=${_selectedNodeCode ?? "全部"}');
      });
      // 默认选中了工序节点 → 联动加载排程节点
      if (_selectedNodeCode != null) {
        await _loadScheduleNodesForMainNode(_selectedNodeCode);
      }
    } catch (e) {
      logger.e('[作业进度-工序节点][ERR] $e');
    }

    // ② 车间：GET /jcjxsystem/dept/getDeptTreeByParentIdList
    try {
      const params = {'parentIdList': 101};
      logger.i('======================================================');
      logger.i('[作业进度][API:车间] GET /jcjxsystem/dept/getDeptTreeByParentIdList');
      logger.i('[作业进度][API:车间][入参] $params');
      final res = await api.getDeptTreeByParentIdList(queryParametrs: params);
      logger.i('[作业进度][API:车间][返回] 类型=${res.runtimeType}');
      logger.i('[作业进度][API:车间][完整JSON] $res');
      if (res is List && res.isNotEmpty) {
        final children = res[0]['children'];
        logger.i('[作业进度][API:车间] 车间数=${children?.length ?? 0}');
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
          logger.i('[作业进度-车间] 下拉总数=${_workshopOptions.length}');
        }
      } else {
        logger.w('[作业进度-车间] 空响应: $res');
      }
    } catch (e) {
      logger.e('[作业进度-车间][ERR] $e');
    }

    // 筛选条件就绪（含默认工序节点）后，触发总览查询
    if (mounted) getWorkProgress();
  }

  /// ③ 根据工序节点加载排程节点
  Future<void> _loadScheduleNodesForMainNode(String? mainNodeCode) async {
    if (mainNodeCode == null || mainNodeCode.isEmpty) {
      logger.i('[作业进度-排程节点] 工序节点为空，跳过');
      setState(() { _scheduleNodeOptions.clear(); });
      return;
    }
    final trainInfo = widget.trainInfo ?? <String, dynamic>{};
    // 修程编码：优先用机车数据 locoInfo 里的 repairProcCode
    final procCode = (trainInfo['repairProcCode'] ??
            trainInfo['repair_procode'] ??
            trainInfo['procCode'] ??
            widget.repairProcCode)
        ?.toString() ??
        '';
    print('[作业进度-排程节点] mainNodeCode=$mainNodeCode procCode=$procCode');
    if (procCode.isEmpty) {
      logger.w('[作业进度-排程节点] procCode 全为空，仍尝试调用（可能后端不需要）');
    }
    final params = {'procCode': procCode, 'repairMainNodeCode': mainNodeCode};
    logger.i('======================================================');
    logger.i('[作业进度][API:排程节点] GET /dispatch/trainScheduleTemplate/getTemplateNodeByProcCodeAndMainNodeCode');
    logger.i('[作业进度][API:排程节点][入参] $params');
    print('[作业进度][API:排程节点] 入参=$params');
    try {
      final res = await ProductApi().getTemplateNodeByProcCodeAndMainNodeCode(
        queryParametrs: params,
      );
      logger.i('[作业进度][API:排程节点][返回] 类型=${res.runtimeType} count=${res.length}');
      logger.i('[作业进度][API:排程节点][完整JSON] $res');
      print('[作业进度][API:排程节点] 返回 count=${res.length}');
      print('[作业进度][API:排程节点] 完整JSON=$res');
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
        print('[作业进度-排程节点] 解析后 ${_scheduleNodeOptions.length} 项: $_scheduleNodeOptions');
        if (_selectedScheduleCode != null &&
            !_scheduleNodeOptions.any((e) => e.$1 == _selectedScheduleCode)) {
          logger.w('[作业进度-排程节点] 当前选中 $_selectedScheduleCode 不在新列表里，置 null');
          _selectedScheduleCode = null;
        }
      });
    } catch (e) {
      logger.e('[作业进度-排程节点][ERR] $e');
      print('[作业进度-排程节点][ERR] $e');
      if (mounted) setState(() { _scheduleNodeOptions.clear(); });
    }
  }

  /// ④ 按车间懒加载班组（已移至「范围作业进度」二级页，主页面不再使用班组筛选）

  Future<void> getWorkProgress() async {
    try {
      setState(() => _isLoadingDeptProgress = true);
      final trainInfo = widget.trainInfo ?? <String, dynamic>{};
      final query = <String, dynamic>{
        'trainEntryCode': trainInfo['code'] ?? trainInfo['trainEntryCode'],
      };
      // 工序节点：用户选了才传，选"全部"(null) 则不传（展示所有工序节点）
      if (_selectedNodeCode != null && _selectedNodeCode!.isNotEmpty) {
        query['repairMainNodeCode'] = _selectedNodeCode;
      }
      // 排程节点：用户选了才传，选"全部"(null) 则不传
      if (_selectedScheduleCode != null && _selectedScheduleCode!.isNotEmpty) {
        query['scheduleNodeCode'] = _selectedScheduleCode;
      }
      if (_selectedWorkshopId != null) {
        query['workshopIdList'] = [_selectedWorkshopId];
      }
      logger.i('======================================================');
      logger.i('[作业进度][API:总览] POST /tasks/taskInstructPackage/getWorkProgressOverview');
      logger.i('[作业进度][API:总览][入参] $query');
      final r = await ProductApi().getWorkProgressOverview(
        queryParametrs: query,
      );
      logger.i('[作业进度][API:总览][返回] 类型=${r.runtimeType} len=${r is List ? r.length : 'n/a'}');
      logger.i('[作业进度][API:总览][完整JSON] $r');
      if (!mounted) return;
      if (r is List) {
        setState(() {
          _overviewList = r
              .whereType<Map<String, dynamic>>()
              .map((e) => _WorkshopOverview.fromJson(e))
              .toList();
        });
        logger.i('[作业进度-总览] 解析后车间数=${_overviewList.length}');
      }
      setState(() => _isLoadingDeptProgress = false);
    } catch (e) {
      logger.e('[作业进度-总览][ERR] $e');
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
    // 筛选栏始终保留，只有下方内容区会根据数据切换
    return Column(
      children: [
        _buildFilterBar(),
        Expanded(
          child: _isLoadingDeptProgress && _overviewList.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _overviewList.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.inbox_outlined,
                              size: 56, color: Colors.grey[400]),
                          const SizedBox(height: 12),
                          Text(
                            '暂无作业进度数据',
                            style:
                                TextStyle(fontSize: 15, color: Colors.grey[600]),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '可调整上方筛选条件后点击「查询」',
                            style:
                                TextStyle(fontSize: 13, color: Colors.grey[400]),
                          ),
                        ],
                      ),
                    )
                  : _buildDeptList(),
        ),
      ],
    );
  }

  Widget _buildFilterBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        children: [
          // 工序节点单独一行，确保文字完整显示
          _buildNodeDropdown(),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _buildScheduleNodeDropdown()),
              const SizedBox(width: 10),
              Expanded(child: _buildWorkshopDropdown()),
            ],
          ),
          const SizedBox(height: 10),
          // 查询按钮：选完筛选条件点这里才查
          SizedBox(
            width: double.infinity,
            height: 38,
            child: ElevatedButton.icon(
              onPressed: getWorkProgress,
              icon: const Icon(Icons.search, size: 18),
              label: const Text(
                '查询',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1E40AF),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                elevation: 0,
              ),
            ),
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
          // 按钮上只显示文字（不带勾号），确保文字完整
          selectedItemBuilder: (context) => [
            const Text('工序节点：全部',
                overflow: TextOverflow.ellipsis),
            ..._mainNodeOptions.map((e) => Text('工序节点：${e.$2}',
                overflow: TextOverflow.ellipsis)),
          ],
          // 下拉列表项带勾号
          items: [
            DropdownMenuItem(
              value: null,
              child: Row(
                children: [
                  Expanded(
                    child: const Text('工序节点：全部',
                        overflow: TextOverflow.ellipsis),
                  ),
                  if (_selectedNodeCode == null)
                    const Icon(Icons.check, size: 18, color: Color(0xFF1E40AF)),
                ],
              ),
            ),
            ..._mainNodeOptions.map((e) => DropdownMenuItem(
                  value: e.$1,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('工序节点：${e.$2}',
                            overflow: TextOverflow.ellipsis),
                      ),
                      if (_selectedNodeCode == e.$1)
                        const Icon(Icons.check, size: 18, color: Color(0xFF1E40AF)),
                    ],
                  ),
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
            // 注意：选完不自动查，点查询按钮才查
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
                : (_scheduleNodeOptions.isEmpty ? '暂无排程节点' : '排程节点：全部'),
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
          // 按钮上只显示文字（不带勾号）
          selectedItemBuilder: (context) => [
            const Text('排程节点：全部',
                overflow: TextOverflow.ellipsis),
            ..._scheduleNodeOptions.map((e) => Text('排程节点：${e.$2}',
                overflow: TextOverflow.ellipsis)),
          ],
          items: [
            DropdownMenuItem(
              value: null,
              child: Row(
                children: [
                  Expanded(
                    child: const Text('排程节点：全部',
                        overflow: TextOverflow.ellipsis),
                  ),
                  if (_selectedScheduleCode == null && _selectedNodeCode != null)
                    const Icon(Icons.check, size: 18, color: Color(0xFF1E40AF)),
                ],
              ),
            ),
            ..._scheduleNodeOptions.map((e) => DropdownMenuItem(
                  value: e.$1,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('排程节点：${e.$2}',
                            overflow: TextOverflow.ellipsis),
                      ),
                      if (_selectedScheduleCode == e.$1)
                        const Icon(Icons.check, size: 18, color: Color(0xFF1E40AF)),
                    ],
                  ),
                )),
          ],
          onChanged: _selectedNodeCode == null
              ? null
              : (v) {
                  setState(() => _selectedScheduleCode = v);
                  // 选完不自动查，点查询按钮才查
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
          onChanged: (v) {
            setState(() {
              _selectedWorkshopId = v;
            });
            // 选完不自动查，点查询按钮才查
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
              ],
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
                      // 优先用检修进度页按标签传入的 repairProcCode，没有再从 trainInfo 兜底
                      repairProcCode: widget.repairProcCode ??
                          trainInfo['repairProcCode']?.toString(),
                      trainEntryCode: trainInfo['code']?.toString(),
                      machineModel: trainInfo['typeCode']?.toString(),
                    ),
                  ),
                );
              } else {
                // 范围作业（自检/互检/专检）统一进入「范围作业进度」页
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _RangeWorkProgressPage(
                      workshopId: workshopId,
                      trainInfo: trainInfo,
                      repairProcCode: widget.repairProcCode ??
                          trainInfo['repairProcCode']?.toString(),
                      // 与主页面选中的工序节点保持一致
                      repairMainNodeCode: _selectedNodeCode,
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
// 二级页面：范围作业进度
// 调用 POST /tasks/taskInstructPackage/getRepairMainNodeProgress
// deptIdList = 所选车间的全部子班组（或用户选定的单个班组）
// ============================================================================
class _RangeWorkProgressPage extends StatefulWidget {
  /// 车间 id（用于拉取该车间下的所有子班组）
  final int workshopId;
  final Map<String, dynamic> trainInfo;
  final String? repairProcCode;
  /// 主页面选中的工序节点编码（用于过滤展示，保持与主页面一致）
  final String? repairMainNodeCode;
  const _RangeWorkProgressPage({
    required this.workshopId,
    required this.trainInfo,
    this.repairProcCode,
    this.repairMainNodeCode,
  });

  @override
  State<_RangeWorkProgressPage> createState() =>
      _RangeWorkProgressPageState();
}

class _RangeWorkProgressPageState extends State<_RangeWorkProgressPage> {
  var logger = AppLogger.logger;

  /// 车间下的所有子班组
  final List<(int id, String name)> _teams = [];
  /// 选中的班组：null = 全部班组
  int? _selectedTeamId;

  List<DeptProgress> _deptProgressList = [];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadTeamsThenProgress();
  }

  /// 先加载车间子班组，再加载进度
  Future<void> _loadTeamsThenProgress() async {
    await _loadTeams();
    _loadProgress();
  }

  /// 拉取该车间下的所有子班组（班组列表）
  Future<void> _loadTeams() async {
    final params = {'parentIdList': widget.workshopId};
    logger.i('======================================================');
    logger.i('[范围作业进度][API:班组] GET /jcjxsystem/dept/getDeptTreeByParentIdList');
    logger.i('[范围作业进度][API:班组][入参] $params');
    try {
      final res =
          await ProductApi().getDeptTreeByParentIdList(queryParametrs: params);
      logger.i('[范围作业进度][API:班组][完整JSON] $res');
      if (res is List && res.isNotEmpty) {
        final children = res[0]['children'];
        if (children is List && mounted) {
          setState(() {
            _teams
              ..clear()
              ..addAll(children
                  .whereType<Map<String, dynamic>>()
                  .map((e) => ((e['deptId'] as num?)?.toInt() ?? 0,
                      e['deptName']?.toString() ?? ''))
                  .where((e) => e.$1 != 0 && e.$2.isNotEmpty)
                  .toList());
          });
          logger.i('[范围作业进度] 加载班组 ${_teams.length} 个: $_teams');
        }
      }
    } catch (e) {
      logger.e('[范围作业进度-班组][ERR] $e');
    }
  }

  /// 调用 getRepairMainNodeProgress 查询范围作业进度
  Future<void> _loadProgress() async {
    setState(() => _isLoading = true);
    try {
      final trainInfo = widget.trainInfo;
      // deptIdList：选了具体班组就传该班组；否则传车间下所有子班组
      final deptIdList = _selectedTeamId != null
          ? [_selectedTeamId]
          : _teams.map((e) => e.$1).toList();

      final procCode = (trainInfo['repairProcCode'] ??
              trainInfo['repair_procode'] ??
              trainInfo['procCode'] ??
              widget.repairProcCode)
          ?.toString() ??
          '';

      final body = <String, dynamic>{
        'deptIdList': deptIdList,
        'repairProcCode': procCode,
        'trainEntryCode': trainInfo['code']?.toString() ??
            trainInfo['trainEntryCode']?.toString() ??
            '',
        'trainNum': trainInfo['trainNum']?.toString() ??
            trainInfo['trainNo']?.toString() ??
            '',
        'typeCode': trainInfo['typeCode']?.toString() ?? '',
        'workShop': false,
      };
      logger.i('======================================================');
      logger.i('[范围作业进度][API] POST /tasks/taskInstructPackage/getRepairMainNodeProgress');
      logger.i('[范围作业进度][API][入参] $body');
      final r = await ProductApi().getWorkProgress(queryParametrs: body);
      logger.i('[范围作业进度][API][返回] 类型=${r.runtimeType}');
      logger.i('[范围作业进度][API][完整JSON] $r');
      if (!mounted) return;
      if (r is List) {
        setState(() {
          _deptProgressList = r
              .whereType<Map<String, dynamic>>()
              .map((e) => DeptProgress.fromJson(e))
              .toList();
        });
        logger.i('[范围作业进度] 解析后部门数=${_deptProgressList.length}');
      } else {
        setState(() => _deptProgressList = []);
      }
    } catch (e) {
      logger.e('[范围作业进度][ERR] $e');
      if (mounted) setState(() => _deptProgressList = []);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('范围作业进度'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading ? null : _loadProgress,
            tooltip: '刷新',
          ),
        ],
      ),
      body: Column(
        children: [
          _buildTeamFilter(),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildTeamFilter() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        children: [
          _buildTeamDropdown(),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 38,
            child: ElevatedButton.icon(
              onPressed: _loadProgress,
              icon: const Icon(Icons.search, size: 18),
              label: const Text('查询',
                  style:
                      TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1E40AF),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                elevation: 0,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTeamDropdown() {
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
          const Icon(Icons.groups_outlined,
              size: 16, color: Color(0xFF64748B)),
          const SizedBox(width: 6),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                isExpanded: true,
                value: _selectedTeamId,
                hint: const Text('班组：全部',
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
                    child: Text('班组：全部', overflow: TextOverflow.ellipsis),
                  ),
                  ..._teams.map((e) => DropdownMenuItem(
                        value: e.$1,
                        child: Text('班组：${e.$2}',
                            overflow: TextOverflow.ellipsis),
                      )),
                ],
                onChanged: (v) {
                  setState(() => _selectedTeamId = v);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading && _deptProgressList.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_filteredDepts.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inbox_outlined, size: 56, color: Colors.grey[400]),
            const SizedBox(height: 12),
            Text('暂无范围作业进度数据',
                style: TextStyle(fontSize: 15, color: Colors.grey[600])),
          ],
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      itemCount: _filteredDepts.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) =>
          _buildDeptCard(_filteredDepts[index]),
    );
  }

  /// 过滤后需要展示的部门（指定工序节点时，只保留含该节点的班组）
  List<DeptProgress> get _filteredDepts {
    final filterCode = widget.repairMainNodeCode;
    if (filterCode == null || filterCode.isEmpty) return _deptProgressList;
    return _deptProgressList.where((d) {
      final nodes = d.repairMainNodeProgressList ?? const [];
      return nodes.any((n) => n.repairMainNodeCode == filterCode);
    }).toList();
  }

  Widget _buildDeptCard(DeptProgress dept) {
    var nodes = dept.repairMainNodeProgressList ?? const [];
    // 与主页面选中的工序节点保持一致：若指定了 repairMainNodeCode 则只展示该节点
    final filterCode = widget.repairMainNodeCode;
    if (filterCode != null && filterCode.isNotEmpty) {
      nodes = nodes
          .where((n) => n.repairMainNodeCode == filterCode)
          .toList();
    }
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
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text('班组',
                      style: TextStyle(
                          fontSize: 10,
                          color: Color(0xFF2563EB),
                          fontWeight: FontWeight.w600)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    dept.deptName ?? '',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (nodes.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Text('该班组暂无工序节点数据',
                  style:
                      TextStyle(fontSize: 13, color: Color(0xFF94A3B8))),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
              child: Column(
                children: nodes.asMap().entries.map((entry) {
                  return Padding(
                    padding: EdgeInsets.only(
                        bottom: entry.key == nodes.length - 1 ? 0 : 8),
                    child: _buildNodeCard(entry.value, dept),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildNodeCard(RepairMainNodeProgress node, DeptProgress dept) {
    final selfTotal = node.totalSelfInspectionCount ?? 0;
    final selfDone = node.completeSelfInspectionCount ?? 0;
    final mutualTotal = node.totalMutualInspectionCount ?? 0;
    final mutualDone = node.completeMutualInspectionCount ?? 0;
    final specialTotal = node.totalSpecialInspectionCount ?? 0;
    final specialDone = node.completeSpecialInspectionCount ?? 0;

    void onTapStage(String stageName) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _TeamWorkProgressPage(
            deptId: dept.deptId,
            deptName: dept.deptName,
            repairMainNodeCode: node.repairMainNodeCode,
            repairMainNodeName: node.repairMainNodeName,
            trainInfo: widget.trainInfo,
            repairProcCode: widget.repairProcCode,
            stageName: stageName,
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEEF2F7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            node.repairMainNodeName ?? '',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 8),
          _buildStageRow('自检', selfDone, selfTotal, const Color(0xFF2563EB),
              onTap: () => onTapStage('自检')),
          const SizedBox(height: 6),
          _buildStageRow('互检', mutualDone, mutualTotal,
              const Color(0xFFF59E0B),
              onTap: () => onTapStage('互检')),
          const SizedBox(height: 6),
          _buildStageRow('专检', specialDone, specialTotal,
              const Color(0xFF0EA5E9),
              onTap: () => onTapStage('专检')),
        ],
      ),
    );
  }

  Widget _buildStageRow(String label, int done, int total, Color color,
      {VoidCallback? onTap}) {
    final pct = total > 0 ? done / total : 0.0;
    final allDone = total > 0 && done == total;
    final clickable = onTap != null;
    return GestureDetector(
      onTap: clickable && total > 0 ? onTap : null,
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF475569))),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: pct,
                backgroundColor: const Color(0xFFE2E8F0),
                valueColor: AlwaysStoppedAnimation<Color>(
                    allDone ? const Color(0xFF10B981) : color),
                minHeight: 6,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 52,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  total == 0 ? '—' : '$done/$total',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: total == 0 ? const Color(0xFF94A3B8) : color,
                  ),
                ),
                if (clickable && total > 0)
                  Icon(Icons.chevron_right, size: 16, color: color),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 三级页面：班组作业进度（作业包列表）
// 调用 POST /tasks/taskInstructPackage/getPackageProgress
// ============================================================================
class _TeamWorkProgressPage extends StatefulWidget {
  final int? deptId;
  final String? deptName;
  final String? repairMainNodeCode;
  final String? repairMainNodeName;
  final Map<String, dynamic> trainInfo;
  final String? repairProcCode;
  /// 用户点击的阶段（自检/互检/专检）
  final String stageName;
  const _TeamWorkProgressPage({
    this.deptId,
    this.deptName,
    this.repairMainNodeCode,
    this.repairMainNodeName,
    required this.trainInfo,
    this.repairProcCode,
    required this.stageName,
  });

  @override
  State<_TeamWorkProgressPage> createState() => _TeamWorkProgressPageState();
}

class _TeamWorkProgressPageState extends State<_TeamWorkProgressPage> {
  var logger = AppLogger.logger;

  bool _isLoading = true;
  List<Map<String, dynamic>> _packages = [];
  /// 当前选中要展示详情的作业包（用于 endDrawer）
  Map<String, dynamic>? _selectedPackage;

  @override
  void initState() {
    super.initState();
    _loadProgress();
  }

  Future<void> _loadProgress() async {
    setState(() => _isLoading = true);
    try {
      final trainInfo = widget.trainInfo;
      final procCode = (trainInfo['repairProcCode'] ??
              trainInfo['repair_procode'] ??
              trainInfo['procCode'] ??
              widget.repairProcCode)
          ?.toString() ??
          '';

      final body = <String, dynamic>{
        'deptId': widget.deptId,
        'repairMainNodeCode': widget.repairMainNodeCode ?? '',
        'repairProcCode': procCode,
        'trainEntryCode': trainInfo['code']?.toString() ??
            trainInfo['trainEntryCode']?.toString() ??
            '',
        'trainNum': trainInfo['trainNum']?.toString() ??
            trainInfo['trainNo']?.toString() ??
            '',
        'typeCode': trainInfo['typeCode']?.toString() ?? '',
        'workShop': false,
      };
      logger.i('======================================================');
      logger.i('[班组作业进度][API] POST /tasks/taskInstructPackage/getPackageProgress');
      logger.i('[班组作业进度][API][入参] $body');
      final r = await ProductApi().getPackageProgress(queryParametrs: body);
      logger.i('[班组作业进度][API][返回] 类型=${r.runtimeType}');
      if (!mounted) return;
      if (r is List) {
        setState(() {
          _packages = r.whereType<Map<String, dynamic>>().toList();
        });
        logger.i('[班组作业进度] 解析后作业包数=${_packages.length}');
        // 调试：打印第一个作业包的所有字段名，看哪个里装了作业项
        if (_packages.isNotEmpty) {
          logger.i('[班组作业进度][字段keys] ${_packages.first.keys.toList()}');
          logger.i('[班组作业进度][完整数据] ${_packages.first}');
        }
      } else {
        setState(() => _packages = []);
      }
    } catch (e) {
      logger.e('[班组作业进度][ERR] $e');
      if (mounted) setState(() => _packages = []);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtitle =
        '${widget.deptName ?? ''} · ${widget.repairMainNodeName ?? ''} · ${widget.stageName}';
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('班组作业进度'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading ? null : _loadProgress,
            tooltip: '刷新',
          ),
        ],
      ),
      endDrawer: _buildEndDrawer(),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            color: Colors.white,
            child: Row(
              children: [
                Expanded(
                  child: Text(subtitle,
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF64748B))),
                ),
              ],
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading && _packages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_packages.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inbox_outlined, size: 56, color: Colors.grey[400]),
            const SizedBox(height: 12),
            Text('暂无${widget.stageName}作业包数据',
                style: TextStyle(fontSize: 15, color: Colors.grey[600])),
          ],
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      itemCount: _packages.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) => _buildPackageCard(_packages[index]),
    );
  }

  Widget _buildPackageCard(Map<String, dynamic> p) {
    final name = p['name']?.toString() ?? '作业包';
    final station = p['station']?.toString() ?? '';
    final startStation = p['startStation']?.toString() ?? '';
    final owner = p['repairPersonnelName']?.toString() ?? '';
    final startT = p['startTime']?.toString() ?? '';
    final endT = p['endTime']?.toString() ?? '';
    final ends = p['ends']?.toString() ?? '';
    final packageStatus = p['packageStatus'];
    final executeStatus = p['executeStatus']?.toString() ?? '';

    // 维修人员：可能是 String / List / null，用 dynamic 兼容
    final repairPersonnelRaw = p['repairPersonnel'];
    String personnelStr = '';
    if (repairPersonnelRaw is String) {
      personnelStr = repairPersonnelRaw;
    } else if (repairPersonnelRaw is List) {
      final names = repairPersonnelRaw
          .map((e) => e is Map ? e['name']?.toString() ?? '' : e.toString())
          .where((s) => s.isNotEmpty)
          .toList();
      personnelStr = names.join('、');
    }

    final taskContainerRaw = p['taskCertainPackageList'] ?? p['taskContainerPagelist'] ?? p['subPkgList'];
    final certainItems = taskContainerRaw is List ? taskContainerRaw : const [];

    final selfTotal = (p['totalSelfInspectionCount'] as num?)?.toInt() ?? 0;
    final selfDone = (p['completeSelfInspectionCount'] as num?)?.toInt() ?? 0;
    final mutualTotal = (p['totalMutualInspectionCount'] as num?)?.toInt() ?? 0;
    final mutualDone =
        (p['completeMutualInspectionCount'] as num?)?.toInt() ?? 0;
    final specialTotal =
        (p['totalSpecialInspectionCount'] as num?)?.toInt() ?? 0;
    final specialDone =
        (p['completeSpecialInspectionCount'] as num?)?.toInt() ?? 0;

    final statusText = _statusText(executeStatus, packageStatus);
    final statusColor = _statusColor(executeStatus, packageStatus);

    return GestureDetector(
      onTap: () {
        setState(() => _selectedPackage = p);
        Scaffold.of(context).openEndDrawer();
      },
      behavior: HitTestBehavior.opaque,
      child: Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 6,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ---------- 顶部：标题 + A/B端 + 状态 ----------
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      if (ends.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: ends == 'B'
                                ? Colors.orange.withOpacity(0.12)
                                : Colors.red.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            ends,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color:
                                  ends == 'B' ? Colors.orange : Colors.red,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          name,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                if (statusText.isNotEmpty)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      statusText,
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: statusColor),
                    ),
                  ),
              ],
            ),
          ),
          // ---------- 工位信息 ----------
          if (station.isNotEmpty || startStation.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Row(
                children: [
                  const Icon(Icons.location_on_outlined,
                      size: 12, color: Color(0xFF94A3B8)),
                  const SizedBox(width: 2),
                  Text(
                    [startStation, station]
                        .where((e) => e.isNotEmpty)
                        .join(' → '),
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF64748B)),
                  ),
                ],
              ),
            ),
          // ---------- 作业者/时间信息 ----------
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
            child: Wrap(
              spacing: 10,
              runSpacing: 3,
              children: [
                if (personnelStr.isNotEmpty) _mini('作业者', personnelStr),
                if (owner.isNotEmpty) _mini('执行人', owner),
                if (startT.isNotEmpty) _mini('开工', startT),
                if (endT.isNotEmpty) _mini('完工', endT),
              ],
            ),
          ),
          // ---------- 自检/互检/专检进度条 ----------
          Container(
            margin: const EdgeInsets.fromLTRB(10, 2, 10, 6),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEEF2F7)),
            ),
            child: Column(children: [
              _buildMiniProgress('自检', selfDone, selfTotal, const Color(0xFF2563EB)),
              const SizedBox(height: 5),
              _buildMiniProgress('互检', mutualDone, mutualTotal, const Color(0xFFF59E0B)),
              const SizedBox(height: 5),
              _buildMiniProgress('专检', specialDone, specialTotal, const Color(0xFF0EA5E9)),
            ]),
          ),
          // 底部：作业项数量 + 查看箭头
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 8, 10),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: const Color(0xFF1E40AF).withOpacity(0.1), borderRadius: BorderRadius.circular(3)),
                child: Text('作业项 ${certainItems.length}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF1E40AF))),
              ),
              const Spacer(),
              const Text('查看详情', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
              const Icon(Icons.chevron_right, size: 16, color: Color(0xFF94A3B8)),
            ]),
          ),
        ],
      ),
    ),
);
  }

  /// 右侧抽屉：展示选中作业包的作业项列表
  Widget _buildEndDrawer() {
    final pkg = _selectedPackage;
    if (pkg == null) return const SizedBox.shrink();

    final pkgName = pkg['name']?.toString() ?? '作业包';
    final raw = pkg['taskCertainPackageList'] ?? pkg['taskContainerPagelist'] ?? pkg['subPkgList'];
    final certainItems = raw is List ? raw : const [];

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xFF1E40AF), Color(0xFF3B82F6)], begin: Alignment.centerLeft, end: Alignment.centerRight),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('作业项详情', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(pkgName, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.of(context).pop()),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: Colors.white,
              child: Text('共 ${certainItems.length} 项作业项', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0F172A))),
            ),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            Expanded(
              child: certainItems.isEmpty
                  ? const Center(child: Text('该作业包暂无作业项', style: TextStyle(fontSize: 14, color: Color(0xFF94A3B8))))
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: certainItems.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (ctx, idx) {
                        final item = certainItems[idx];
                        return _buildCertainItemTile(item, idx + 1);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// 右侧抽屉里单个作业项
  Widget _buildCertainItemTile(dynamic item, int sort) {
    final Map<String, dynamic> m = item is Map<String, dynamic> ? item : {};
    final name = m['name']?.toString() ?? '作业项';
    final packageSort = m['packageSort']?.toString() ?? '';
    final complete = m['complete']?.toString() ?? '0';
    final station = m['station']?.toString() ?? '';
    final mutualName = m['mutualInspectionName']?.toString() ?? m['mutualInspectionPersonnel']?.toString() ?? '';
    final specialName = m['specialInspectionName']?.toString() ?? m['specialInspectionPersonnel']?.toString() ?? '';
    final isDone = complete != '0';
    final doneColor = isDone ? const Color(0xFF10B981) : const Color(0xFFF59E0B);
    final doneText = isDone ? '已完成' : '未完成';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFEEF2F7))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(color: doneColor.withOpacity(0.12), borderRadius: BorderRadius.circular(11)),
                alignment: Alignment.center,
                child: Text('$sort', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: doneColor)),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)), maxLines: 1, overflow: TextOverflow.ellipsis)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: doneColor.withOpacity(0.12), borderRadius: BorderRadius.circular(4)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(isDone ? Icons.check_circle : Icons.schedule, size: 12, color: doneColor),
                  const SizedBox(width: 2),
                  Text(doneText, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: doneColor)),
                ]),
              ),
            ],
          ),
          if (packageSort.isNotEmpty || station.isNotEmpty || mutualName.isNotEmpty || specialName.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 10, runSpacing: 3, children: [
              if (packageSort.isNotEmpty) _mini('排序', packageSort),
              if (station.isNotEmpty) _mini('工位', station),
              if (mutualName.isNotEmpty) _mini('互检', mutualName),
              if (specialName.isNotEmpty) _mini('专检', specialName),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _buildMiniProgress(String label, int done, int total, Color color) {
    final pct = total > 0 ? done / total : 0.0;
    final allDone = total > 0 && done == total;
    return Row(
      children: [
        SizedBox(
            width: 32,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF475569)))),
        const SizedBox(width: 6),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: pct,
              backgroundColor: const Color(0xFFE2E8F0),
              valueColor: AlwaysStoppedAnimation<Color>(
                  allDone ? const Color(0xFF10B981) : color),
              minHeight: 5,
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 42,
          child: Text(
            total == 0 ? '—' : '$done/$total',
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: total == 0 ? const Color(0xFF94A3B8) : color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _mini(String label, String val) {
    return RichText(
      text: TextSpan(
        text: '$label: ',
        style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
        children: [
          TextSpan(
              text: val,
              style: const TextStyle(
                  color: Color(0xFF0F172A), fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  String _statusText(dynamic executeStatus, dynamic packageStatus) {
    final s = executeStatus?.toString() ?? '';
    if (s == 'A') return '未开工';
    if (s == 'B') return '进行中';
    if (s == 'C') return '已完成';
    final p = packageStatus?.toString() ?? '';
    if (p == '0') return '未开工';
    if (p == '1') return '进行中';
    if (p == '2') return '已完成';
    return '';
  }

  Color _statusColor(dynamic executeStatus, dynamic packageStatus) {
    final s = executeStatus?.toString() ?? '';
    if (s == 'A') return const Color(0xFF64748B);
    if (s == 'B') return const Color(0xFFF59E0B);
    if (s == 'C') return const Color(0xFF10B981);
    final p = packageStatus?.toString() ?? '';
    if (p == '0') return const Color(0xFF64748B);
    if (p == '1') return const Color(0xFFF59E0B);
    if (p == '2') return const Color(0xFF10B981);
    return const Color(0xFF64748B);
  }
}
