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
      onTap: () {
              logger.i(
                  '[作业进度] 点击 $label：total=$total complete=$complete kind=$kind');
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
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right,
                size: 18, color: Color(0xFF94A3B8)),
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

/// 范围作业进度内存缓存
class _CachedDeptProgress {
  final List<DeptProgress> list;
  final DateTime cachedAt;
  _CachedDeptProgress(this.list, this.cachedAt);
  bool get isExpired =>
      DateTime.now().difference(cachedAt).inMinutes > 10;
}

class _RangeWorkProgressPageState extends State<_RangeWorkProgressPage> {
  var logger = AppLogger.logger;

  /// 车间下的所有子班组
  final List<(int id, String name)> _teams = [];
  int? _selectedTeamId;
  List<DeptProgress> _deptProgressList = [];
  bool _isLoading = false;

  List<DeptProgress> get _filteredDepts {
    if (widget.repairMainNodeCode == null || widget.repairMainNodeCode!.isEmpty) {
      return _deptProgressList;
    }
    return _deptProgressList.where((d) {
      final nodes = d.repairMainNodeProgressList ?? const [];
      return nodes.any((n) => n.repairMainNodeCode == widget.repairMainNodeCode);
    }).toList();
  }

  /// 范围作业进度内存缓存
  static final Map<String, _CachedDeptProgress> _rangeCache = {};

  @override
  void initState() {
    super.initState();
    final cacheKey = '${widget.workshopId}|${widget.repairMainNodeCode ?? ''}';
    final hit = _rangeCache[cacheKey];
    if (hit != null && !hit.isExpired && mounted) {
      setState(() {
        _deptProgressList = hit.list;
        _isLoading = false;
      });
      logger.i('[范围作业进度] 命中缓存，${hit.list.length}条，静默刷新接口中...');
      _loadTeamsThenProgress(silent: true);
    } else {
      _loadTeamsThenProgress();
    }
  }

  Future<void> _loadTeamsThenProgress({bool silent = false}) async {
    await _loadTeams();
    _loadProgress(silent: silent);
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
        final root = res[0];
        final children = root is Map
            ? (root['children'] ??
                root['childList'] ??
                root['deptList'] ??
                root['list'])
            : null;
        if (children is! List) {
          logger.w(
              '[范围作业进度] 未识别班组树结构，root类型=${root.runtimeType}'
              '${root is Map ? ' 键=${root.keys.toList()}' : ''}');
        }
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
  Future<void> _loadProgress({bool silent = false}) async {
    if (!silent && mounted) setState(() => _isLoading = true);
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
      final sw = Stopwatch()..start();
      final r = await ProductApi().getWorkProgress(queryParametrs: body);
      sw.stop();
      logger.i('[范围作业进度][API] 耗时=${sw.elapsedMilliseconds}ms');
      if (!mounted) return;
      if (r is List) {
        final list = r
            .whereType<Map<String, dynamic>>()
            .map((e) => DeptProgress.fromJson(e))
            .toList();
        setState(() {
          _deptProgressList = list;
          _isLoading = false;
        });
        // 写入缓存（按全部班组 key，选了具体班组不缓存）
        if (_selectedTeamId == null) {
          final cacheKey = '${widget.workshopId}|${widget.repairMainNodeCode ?? ''}';
          _rangeCache[cacheKey] = _CachedDeptProgress(list, DateTime.now());
        }
        logger.i('[范围作业进度] 解析后部门数=${list.length}（静默=$silent）');
      } else {
        if (mounted) setState(() => _isLoading = false);
      }
    } catch (e) {
      logger.e('[范围作业进度][ERR] $e');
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
    final list = _filteredDepts;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) => _buildDeptCard(list[index]),
    );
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
      logger.i(
          '[范围作业进度] 点击 班组=${dept.deptName}(${dept.deptId}) 节点=${node.repairMainNodeName} 阶段=$stageName');
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _TeamWorkProgressPage(
            deptId: dept.deptId,
            deptName: dept.deptName,
            repairMainNodeCode: node.repairMainNodeCode,
            repairMainNodeName: node.repairMainNodeName,
            trainInfo: widget.trainInfo,
            repairProcCode: widget.repairProcCode,
            // 透传后端返回的节点修程 code，作为三级页查作业包的权威值
            nodeRepairProcCode: node.repairProcCode,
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
      onTap: clickable ? onTap : null,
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
            width: 72,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      total == 0 ? '—' : '$done/$total',
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: total == 0 ? const Color(0xFF94A3B8) : color,
                      ),
                    ),
                  ),
                ),
                if (clickable)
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
  /// 上一级接口返回的节点修程 code（后端权威值，优先使用）
  final String? nodeRepairProcCode;
  /// 用户点击的阶段（自检/互检/专检）
  final String stageName;
  const _TeamWorkProgressPage({
    this.deptId,
    this.deptName,
    this.repairMainNodeCode,
    this.repairMainNodeName,
    required this.trainInfo,
    this.repairProcCode,
    this.nodeRepairProcCode,
    required this.stageName,
  });

  @override
  State<_TeamWorkProgressPage> createState() => _TeamWorkProgressPageState();
}

/// 班组作业进度内存缓存（10分钟过期）
class _CachedPackages {
  final List<Map<String, dynamic>> packages;
  final DateTime cachedAt;
  _CachedPackages(this.packages, this.cachedAt);
  bool get isExpired =>
      DateTime.now().difference(cachedAt).inMinutes > 10;
}

class _TeamWorkProgressPageState extends State<_TeamWorkProgressPage> {
  var logger = AppLogger.logger;

  bool _isLoading = true;
  List<Map<String, dynamic>> _packages = [];
  String _searchKey = '';
  final TextEditingController _searchCtrl = TextEditingController();

  /// 内存缓存：key = "deptId|repairMainNodeCode"，避免每次进页面都白屏等接口
  static final Map<String, _CachedPackages> _cache = {};

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _filteredPackages {
    if (_searchKey.isEmpty) return _packages;
    final k = _searchKey.toLowerCase();
    return _packages.where((p) {
      final name = _stripPathPrefix(p['name']?.toString() ?? '').toLowerCase();
      final station = p['station']?.toString().toLowerCase() ?? '';
      final ends = p['ends']?.toString().toLowerCase() ?? '';
      return name.contains(k) || station.contains(k) || ends.contains(k);
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    // 1) 先查缓存，命中立即显示（秒开），key 带阶段避免各阶段互相污染
    final cacheKey =
        '${widget.deptId}|${widget.repairMainNodeCode ?? ''}|${widget.stageName}';
    final hit = _cache[cacheKey];
    if (hit != null && !hit.isExpired && mounted) {
      setState(() {
        _packages = hit.packages;
        _isLoading = false;
      });
      logger.i('[班组作业进度] 命中缓存，${hit.packages.length}条，静默刷新接口中...');
      // 2) 后台静默刷新接口（不弹 loading）
      _loadProgress(silent: true);
    } else {
      // 缓存过期或没有，正常走 loading + 接口
      _loadProgress();
    }
  }

  Future<void> _loadProgress({bool silent = false}) async {
    if (!silent && mounted) setState(() => _isLoading = true);
    try {
      final trainInfo = widget.trainInfo;
      // 修程 code 优先用上一级接口返回的节点 repairProcCode（后端权威值）
      final procCode = (widget.nodeRepairProcCode ??
              trainInfo['repairProcCode'] ??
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
        // 按班组维度查询，与二级页保持一致；传 true 会被后端当车间处理导致返回空
        'workShop': false,
      };
      logger.i('======================================================');
      final flavor = F.appFlavor?.name ?? '';
      final fullUrl = '${F.appBaseURL}${F.apiPrefix}/tasks/taskInstructPackage/getPackageProgress';
      logger.i('[班组作业进度][API] POST /tasks/taskInstructPackage/getPackageProgress');
      logger.i('[班组作业进度][API][环境=$flavor] 完整URL=$fullUrl');
      logger.i('[班组作业进度][API][入参] ${jsonEncode(body)}');
      final sw = Stopwatch()..start();
      final r = await ProductApi().getPackageProgress(queryParametrs: body);
      sw.stop();
      logger.i('[班组作业进度][API] 耗时=${sw.elapsedMilliseconds}ms');
      logger.i('[班组作业进度][API][原始返回类型]=${r.runtimeType}');
      logger.i('[班组作业进度][API][原始返回]=${jsonEncode(r)}');
      if (!mounted) return;
      if (r is List) {
        var list = r.whereType<Map<String, dynamic>>().toList();
        // 专检阶段只统计已开工(6)/待互检(2)/待专检(3)的作业包，
        // 未开工、已完成、已放行不计入专检作业数量
        if (widget.stageName == '专检') {
          final before = list.length;
          list = list.where((p) {
            final c = p['complete'];
            final flag = c is bool ? (c ? '1' : '0') : c?.toString() ?? '';
            return flag == '6' || flag == '2' || flag == '3';
          }).toList();
          logger.i(
              '[班组作业进度] 专检过滤：$before → ${list.length}（仅已开工/待互检/待专检）');
        }
        setState(() {
          _packages = list;
          _isLoading = false;
        });
        // 写入缓存（key 带阶段，避免专检过滤结果污染其他阶段缓存）
        final cacheKey =
            '${widget.deptId}|${widget.repairMainNodeCode ?? ''}|${widget.stageName}';
        _cache[cacheKey] = _CachedPackages(list, DateTime.now());
        logger.i('[班组作业进度] 解析后作业包数=${list.length}（静默=$silent）');
      } else {
        logger.w('[班组作业进度] 接口未返回 List，mounted=$mounted');
        if (mounted) setState(() => _isLoading = false);
      }
    } catch (e, stack) {
      logger.e('[班组作业进度][ERR] $e', e, stack);
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final deptName = widget.deptName ?? '';
    final nodeName = widget.repairMainNodeName ?? '';
    final prefix = [deptName, nodeName].where((e) => e.isNotEmpty).join(' · ');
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
      body: Column(
        children: [
          // 副标题条
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: Colors.white,
            child: Text(
              [prefix, widget.stageName].where((e) => e.isNotEmpty).join(' · '),
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
          ),
          // 搜索框
          Container(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            color: Colors.white,
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _searchKey = v),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                hintText: '搜索作业包 / 工位 / A/B端',
                hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                prefixIcon: const Icon(Icons.search, size: 18, color: Color(0xFF94A3B8)),
                suffixIcon: _searchKey.isEmpty ? null : IconButton(
                  icon: const Icon(Icons.close, size: 16, color: Color(0xFF94A3B8)),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _searchKey = '');
                  },
                ),
                filled: true,
                fillColor: const Color(0xFFF1F5F9),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
              ),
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
    final list = _filteredPackages;
    if (list.isEmpty) {
      return Center(child: Text('没有匹配 "$_searchKey" 的作业包', style: const TextStyle(fontSize: 14, color: Color(0xFF94A3B8))));
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) => _buildPackageCard(list[index], index: index),
    );
  }

  Widget _buildPackageCard(Map<String, dynamic> p, {int index = 0}) {
    final rawName = p['name']?.toString() ?? '作业包';
    final name = _stripPathPrefix(rawName);
    final station = p['station']?.toString() ?? '';
    final deptName = widget.deptName ?? '';
    final startT = p['startTime']?.toString() ?? '';
    final endT = p['endTime']?.toString() ?? '';
    final ends = p['ends']?.toString() ?? '';

    final selfTotal = (p['totalSelfInspectionCount'] as num?)?.toInt() ?? 0;
    final selfDone = (p['completeSelfInspectionCount'] as num?)?.toInt() ?? 0;
    final mutualTotal = (p['totalMutualInspectionCount'] as num?)?.toInt() ?? 0;
    final mutualDone = (p['completeMutualInspectionCount'] as num?)?.toInt() ?? 0;
    final specialTotal = (p['totalSpecialInspectionCount'] as num?)?.toInt() ?? 0;
    final specialDone = (p['completeSpecialInspectionCount'] as num?)?.toInt() ?? 0;

    final statusText = _statusText(p['executeStatus'], p['packageStatus']);
    final statusColor = _statusColor(p['executeStatus'], p['packageStatus']);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PackageDetailPage(pkg: p))),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 28, height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(6)),
            child: Text('${index + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF2563EB))),
          ),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (ends.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: ends == 'B' ? Colors.orange.withOpacity(0.15) : Colors.red.withOpacity(0.15), borderRadius: BorderRadius.circular(3)),
                  child: Text(ends, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: ends == 'B' ? Colors.orange : Colors.red)),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(child: Text(name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)), maxLines: 1, overflow: TextOverflow.ellipsis)),
              if (statusText.isNotEmpty) Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: statusColor.withOpacity(0.12), borderRadius: BorderRadius.circular(4)),
                child: Text(statusText, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: statusColor)),
              ),
            ]),
            const SizedBox(height: 6),
            Wrap(spacing: 12, runSpacing: 3, children: [
              if (deptName.isNotEmpty) _mini('班组', deptName),
              if (station.isNotEmpty) _mini('工位', station),
            ]),
            const SizedBox(height: 4),
            Row(children: [
              Expanded(child: _mini('开始', startT.isEmpty ? '—' : startT)),
              const SizedBox(width: 10),
              Expanded(child: _mini('完成', endT.isEmpty ? '—' : endT)),
            ]),
            const SizedBox(height: 6),
            // 三检独立进度条（各带数量）
            Column(children: [
              if (selfTotal > 0 || selfDone > 0) _buildMiniProgress('自检', selfDone, selfTotal, const Color(0xFF2563EB)),
              if ((selfTotal > 0 || selfDone > 0) && (mutualTotal > 0 || mutualDone > 0)) const SizedBox(height: 3),
              if (mutualTotal > 0 || mutualDone > 0) _buildMiniProgress('互检', mutualDone, mutualTotal, const Color(0xFFF59E0B)),
              if ((mutualTotal > 0 || mutualDone > 0) && (specialTotal > 0 || specialDone > 0)) const SizedBox(height: 3),
              if (specialTotal > 0 || specialDone > 0) _buildMiniProgress('专检', specialDone, specialTotal, const Color(0xFF0EA5E9)),
            ]),
          ])),
        ]),
      ),
    );
  }

  /// 去掉层级路径前缀："A节车体//...//电笛按钮车上检查" → "电笛按钮车上检查"
  String _stripPathPrefix(String full) {
    final trimmed = full.trim();
    if (trimmed.isEmpty) return full;
    // 优先按 // 分割（后端格式），再按 / 分割兜底
    final parts = trimmed.contains('//')
        ? trimmed.split('//')
        : trimmed.split('/');
    if (parts.length >= 2) return parts.last.trim();
    return trimmed;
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

// ============================================================================
// 作业包详情独立页面
// ============================================================================
class _PackageDetailPage extends StatefulWidget {
  final Map<String, dynamic> pkg;
  const _PackageDetailPage({required this.pkg});

  @override
  State<_PackageDetailPage> createState() => _PackageDetailPageState();
}

class _PackageDetailPageState extends State<_PackageDetailPage> {
  String _searchKey = '';
  final TextEditingController _searchCtrl = TextEditingController();

  /// 后端 selectAll 返回的作业项（用于补全三检图片）
  List<Map<String, dynamic>> _serverRows = const [];
  bool _loadingFiles = false;

  @override
  void initState() {
    super.initState();
    _loadItemFiles();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 作业包编码：优先 packageCode，兼容 code
  String get _packageCode {
    final p = widget.pkg;
    return (p['packageCode'] ?? p['code'] ?? '').toString();
  }

  /// 拉取作业项明细，补全已上传的三检图片（进度接口本身不带图片）
  Future<void> _loadItemFiles() async {
    final code = _packageCode;
    if (code.isEmpty) {
      AppLogger.logger.w('[作业包详情][三检图片] 缺少 packageCode，跳过图片加载');
      return;
    }
    setState(() => _loadingFiles = true);
    try {
      final raw = await ProductApi().getTaskCertainPackageRaw(
        queryParametrs: {'packageCode': code, 'pageNum': 0, 'pageSize': 0},
      );
      final rows = ProductApi.parseSelectAllRows(raw);
      if (!mounted) return;
      setState(() {
        _serverRows = rows is List
            ? rows
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : const [];
        _loadingFiles = false;
      });
      AppLogger.logger.i(
          '[作业包详情][三检图片] packageCode=$code 作业项=${_serverRows.length}');
    } catch (e) {
      AppLogger.logger.e('[作业包详情][三检图片] 加载失败: $e');
      if (mounted) setState(() => _loadingFiles = false);
    }
  }

  List<Map<String, dynamic>> _parseFiles(dynamic value) {
    dynamic list = value;
    if (value is String && value.trim().startsWith('[')) {
      try {
        list = jsonDecode(value);
      } catch (_) {
        return const [];
      }
    }
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Map<String, dynamic>? _serverRowFor(Map<String, dynamic> item) {
    final code = (item['code'] ?? item['certainPackageCode'] ?? '').toString();
    if (code.isEmpty) return null;
    for (final row in _serverRows) {
      if ((row['code'] ?? '').toString() == code) return row;
    }
    return null;
  }

  /// 按自检/互检/专检分组取图片；后端没有分阶段字段时统一归入「三检」
  Map<String, List<Map<String, dynamic>>> _stageFiles(
    Map<String, dynamic> item,
    Map<String, dynamic>? serverRow,
  ) {
    List<Map<String, dynamic>> pick(List<String> keys) {
      for (final key in keys) {
        final files = _parseFiles(item[key]);
        if (files.isNotEmpty) return files;
        if (serverRow != null) {
          final serverFiles = _parseFiles(serverRow[key]);
          if (serverFiles.isNotEmpty) return serverFiles;
        }
      }
      return const [];
    }

    final self = pick(
        ['selfInspectionFileList', 'selfFileList', 'selfInspectionFiles']);
    final mutual = pick([
      'mutualInspectionFileList',
      'mutualFileList',
      'mutualInspectionFiles'
    ]);
    final special = pick([
      'specialInspectionFileList',
      'specialFileList',
      'specialInspectionFiles'
    ]);
    if (self.isNotEmpty || mutual.isNotEmpty || special.isNotEmpty) {
      return {
        if (self.isNotEmpty) '自检': self,
        if (mutual.isNotEmpty) '互检': mutual,
        if (special.isNotEmpty) '专检': special,
      };
    }
    // 未区分阶段：取通用附件字段
    var all = pick([
      'taskCertainContentFileList',
      'taskCertainFileList',
      'fileList',
      'files'
    ]);
    if (all.isEmpty) {
      // 兜底扫描所有 file 字段
      for (final entry in item.entries) {
        if (!entry.key.toString().toLowerCase().contains('file')) continue;
        all = _parseFiles(entry.value);
        if (all.isNotEmpty) break;
      }
    }
    return all.isEmpty ? const {} : {'三检': all};
  }

  List<Widget> _buildStageMediaRows(Map<String, dynamic> item) {
    final stageFiles = _stageFiles(item, _serverRowFor(item));
    if (stageFiles.isEmpty) {
      return [
        const SizedBox(height: 4),
        Text(
          _loadingFiles ? '三检图片加载中...' : '暂无三检图片',
          style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
        ),
      ];
    }
    Color colorOf(String stage) {
      switch (stage) {
        case '自检':
          return const Color(0xFF2563EB);
        case '互检':
          return const Color(0xFFF59E0B);
        case '专检':
          return const Color(0xFF0EA5E9);
        default:
          return const Color(0xFF2563EB);
      }
    }

    return [
      const SizedBox(height: 4),
      ...stageFiles.entries.map((entry) {
        final color = colorOf(entry.key);
        final title = '${entry.key}图片';
        return Padding(
          padding: const EdgeInsets.only(top: 2),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => PhotoPreviewDialog.show2(
              context,
              entry.value,
              title: '$title（${entry.value.length}）',
            ),
            child: Row(
              children: [
                Icon(Icons.photo_library_outlined, size: 14, color: color),
                const SizedBox(width: 4),
                Text(
                  '$title（${entry.value.length}）',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(Icons.chevron_right, size: 14, color: color),
              ],
            ),
          ),
        );
      }),
    ];
  }

  String _stripPathPrefix(String full) {
    final trimmed = full.trim();
    if (trimmed.isEmpty) return full;
    final parts = trimmed.contains('//') ? trimmed.split('//') : trimmed.split('/');
    if (parts.length >= 2) return parts.last.trim();
    return trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pkg;
    final pkgName = _stripPathPrefix(p['name']?.toString() ?? '作业包');
    final station = p['station']?.toString() ?? '';
    final ends = p['ends']?.toString() ?? '';
    final startT = p['startTime']?.toString() ?? '';
    final endT = p['endTime']?.toString() ?? '';
    final repairTimes = p['repairTimes']?.toString() ?? '';

    final raw = p['taskCertainPackageList'] ?? p['taskContainerPagelist'] ?? p['subPkgList'];
    final allItems = raw is List ? raw : const [];

    final selfTotal = (p['totalSelfInspectionCount'] as num?)?.toInt() ?? 0;
    final selfDone = (p['completeSelfInspectionCount'] as num?)?.toInt() ?? 0;
    final mutualTotal = (p['totalMutualInspectionCount'] as num?)?.toInt() ?? 0;
    final mutualDone = (p['completeMutualInspectionCount'] as num?)?.toInt() ?? 0;
    final specialTotal = (p['totalSpecialInspectionCount'] as num?)?.toInt() ?? 0;
    final specialDone = (p['completeSpecialInspectionCount'] as num?)?.toInt() ?? 0;

    // 搜索过滤
    final filtered = _searchKey.isEmpty
        ? allItems
        : allItems.where((item) {
            final m = item is Map<String, dynamic> ? item : {};
            final n = _stripPathPrefix(m['name']?.toString() ?? '').toLowerCase();
            return n.contains(_searchKey.toLowerCase());
          }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('作业包详情'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: Column(
        children: [
          // 顶部作业包概览卡片
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [BoxShadow(color: Color(0x140F172A), blurRadius: 6, offset: Offset(0, 1))],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (ends.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: ends == 'B' ? Colors.orange.withOpacity(0.15) : Colors.red.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(ends,
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                                color: ends == 'B' ? Colors.orange : Colors.red)),
                      ),
                    if (ends.isNotEmpty) const SizedBox(width: 6),
                    Expanded(
                      child: Text(pkgName,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
                if ([station, repairTimes].any((e) => e.isNotEmpty)) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8, runSpacing: 4,
                    children: [
                      if (station.isNotEmpty) _tag('工位', station),
                      if (repairTimes.isNotEmpty) _tag('检修次数', repairTimes),
                    ],
                  ),
                ],
                if (startT.isNotEmpty || endT.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    if (startT.isNotEmpty) Expanded(child: _mini('开工', startT)),
                    if (startT.isNotEmpty && endT.isNotEmpty) const SizedBox(width: 10),
                    if (endT.isNotEmpty) Expanded(child: _mini('完工', endT)),
                  ]),
                ],
                // 三检汇总
                if (selfTotal > 0 || mutualTotal > 0 || specialTotal > 0) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFEEF2F7)),
                    ),
                    child: Column(children: [
                      if (selfTotal > 0) _buildProgress('自检', selfDone, selfTotal, const Color(0xFF2563EB)),
                      if (selfTotal > 0 && (mutualTotal > 0 || specialTotal > 0)) const SizedBox(height: 5),
                      if (mutualTotal > 0) _buildProgress('互检', mutualDone, mutualTotal, const Color(0xFFF59E0B)),
                      if (mutualTotal > 0 && specialTotal > 0) const SizedBox(height: 5),
                      if (specialTotal > 0) _buildProgress('专检', specialDone, specialTotal, const Color(0xFF0EA5E9)),
                    ]),
                  ),
                ],
              ],
            ),
          ),
          // 统计 + 搜索
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            color: const Color(0xFFF4F6FA),
            child: Row(
              children: [
                Text('作业项 ${allItems.length}${_searchKey.isNotEmpty ? ' · 匹配 ${filtered.length}' : ''}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0F172A))),
              ],
            ),
          ),
          // 搜索框
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _searchKey = v),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                hintText: '搜索作业项名称',
                hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                prefixIcon: const Icon(Icons.search, size: 18, color: Color(0xFF94A3B8)),
                suffixIcon: _searchKey.isEmpty ? null : IconButton(
                  icon: const Icon(Icons.close, size: 16, color: Color(0xFF94A3B8)),
                  onPressed: () { _searchCtrl.clear(); setState(() => _searchKey = ''); },
                ),
                filled: true, fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
              ),
            ),
          ),
          // 列表
          Expanded(
            child: filtered.isEmpty
                ? Center(child: Text(allItems.isEmpty ? '该作业包暂无作业项' : '没有匹配的作业项',
                    style: const TextStyle(fontSize: 14, color: Color(0xFF94A3B8))))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (ctx, idx) {
                      // 只打一次日志，看真实字段名
                      if (idx == 0) {
                        final first = filtered[0];
                        final m0 = first is Map<String, dynamic> ? first : {};
                        final keys = m0.keys.toList();
                        final timeKeys = keys.where((k) => k.toLowerCase().contains('time') || k.toLowerCase().contains('check') || k.toLowerCase().contains('inspect') || k.toLowerCase().contains('date')).toList();
                        debugPrint('==============================================');
                        debugPrint('[作业包详情][作业项字段keys] $keys');
                        debugPrint('[作业包详情][时间相关keys] $timeKeys');
                        if (timeKeys.isNotEmpty) {
                          for (final k in timeKeys) {
                            debugPrint('[作业包详情][时间字段] $k = ${m0[k]}');
                          }
                        }
                        debugPrint('[作业包详情][首条作业项完整JSON] ${jsonEncode(m0)}');
                        debugPrint('==============================================');
                      }
                      return _buildItemCard(filtered[idx], idx + 1);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemCard(dynamic item, int sort) {
    final m = item is Map<String, dynamic> ? item : <String, dynamic>{};
    // 作业项展示完整 name，允许换行（用户明确要求）
    final name = m['name']?.toString() ?? '作业项';
    final station = m['station']?.toString() ?? '';
    final ends = m['ends']?.toString() ?? '';
    final riskLevel = m['riskLevel']?.toString() ?? m['risk']?.toString() ?? '';

    // 多字段名兼容取值：跳过 null/空串/'null'
    String pick(List<String> keys) {
      for (final k in keys) {
        final v = m[k];
        if (v == null) continue;
        final s = v.toString().trim();
        if (s.isNotEmpty && s != 'null') return s;
      }
      return '';
    }

    // 自检：执行人 executorName + 开工/完成时间（与检修作业页字段一致）
    final selfPerson = pick(['executorName', 'selfInspectionName', 'executeUserName', 'executeUser']);
    final selfStartTime = pick(['startTime']);
    final selfCheckTime = pick(['completeTime', 'selfInspectionDate', 'selfCheckTime', 'selfInspectionTime']);
    // 互检：互检人 + 开工/完成时间
    final mutualPerson = pick(['mutualInspectionName', 'mutualCheckName']);
    final mutualStartTime = pick(['mutualInspectionStartTime']);
    final mutualCheckTime = pick(['mutualInspectionDate', 'mutualInspectionTime', 'mutualCheckTime']);
    // 专检：专检人 + 开工/完成时间
    final specialPerson = pick(['specialInspectionName', 'specialCheckName']);
    final specialStartTime = pick(['specialInspectionStartTime']);
    final specialCheckTime = pick(['specialInspectionDate', 'specialInspectionTime', 'specialCheckTime']);

    // 状态以后端 complete 为准：0未开工/1旧版已完成/2待互检/3待专检/4已完成/5已放行/6已开工
    // 有 completeTime 但状态缺失时兜底按已完成处理
    final completeRaw = m['complete'];
    final complete = completeRaw is bool
        ? (completeRaw ? '1' : '0')
        : completeRaw?.toString() ?? '';
    String statusText;
    Color statusColor;
    switch (complete) {
      case '1':
      case '4':
        statusText = '已完成';
        statusColor = const Color(0xFF10B981);
        break;
      case '5':
        statusText = '已放行';
        statusColor = const Color(0xFF10B981);
        break;
      case '2':
        statusText = '待互检';
        statusColor = const Color(0xFFF59E0B);
        break;
      case '3':
        statusText = '待专检';
        statusColor = const Color(0xFFF59E0B);
        break;
      case '6':
        statusText = '进行中';
        statusColor = const Color(0xFFF59E0B);
        break;
      default:
        if (selfCheckTime.isNotEmpty) {
          statusText = '已完成';
          statusColor = const Color(0xFF10B981);
        } else {
          statusText = '未开工';
          statusColor = const Color(0xFF94A3B8);
        }
    }

    final riskColor = riskLevel == 'B3' ? const Color(0xFFEF4444)
        : riskLevel == 'B2' ? const Color(0xFFF59E0B)
        : const Color(0xFF64748B);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 28, height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(6)),
          child: Text('$sort', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF2563EB))),
        ),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // 第一行：作业项名 + A/B端 + 状态
          Row(children: [
            if (ends.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: ends == 'B' ? Colors.orange.withOpacity(0.15) : Colors.red.withOpacity(0.15), borderRadius: BorderRadius.circular(3)),
                child: Text(ends, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: ends == 'B' ? Colors.orange : Colors.red)),
              ),
              const SizedBox(width: 6),
            ],
            Expanded(child: Text(name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: statusColor.withOpacity(0.12), borderRadius: BorderRadius.circular(4)),
              child: Text(statusText, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: statusColor)),
            ),
          ]),
          const SizedBox(height: 5),
          // 第二行：风险等级 + 工位
          Wrap(spacing: 10, runSpacing: 3, children: [
            if (riskLevel.isNotEmpty) Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: riskColor.withOpacity(0.12), borderRadius: BorderRadius.circular(3)),
              child: Text('风险 $riskLevel', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: riskColor)),
            ),
            if (station.isNotEmpty) _mini('作业包', station),
          ]),
          // 自检/互检/专检：人员 + 时间（都为空显示 —）
          const SizedBox(height: 4),
          _checkLine('自检', selfPerson, selfCheckTime, startTime: selfStartTime),
          _checkLine('互检', mutualPerson, mutualCheckTime, startTime: mutualStartTime),
          _checkLine('专检', specialPerson, specialCheckTime, startTime: specialStartTime),
          ..._buildStageMediaRows(m),
        ])),
      ]),
    );
  }

  Widget _tag(String label, String val) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(3)),
      child: Text('$label: $val', style: const TextStyle(fontSize: 11, color: Color(0xFF475569))),
    );
  }

  /// 自检/互检/专检一行：人员 + 开工/完成时间，都为空显示 —
  Widget _checkLine(String label, String person, String completeTime,
      {String startTime = ''}) {
    final timeParts = <String>[
      if (startTime.isNotEmpty) '开工 $startTime',
      if (completeTime.isNotEmpty) '完成 $completeTime',
    ];
    final hasValue = person.isNotEmpty || timeParts.isNotEmpty;
    final text = hasValue
        ? [if (person.isNotEmpty) person, ...timeParts].join('  ')
        : '—';
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(children: [
        SizedBox(
            width: 30,
            child: Text(label,
                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)))),
        Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 11,
                    color: hasValue
                        ? const Color(0xFF0F172A)
                        : const Color(0xFF94A3B8)))),
      ]),
    );
  }

  Widget _mini(String label, String val) {
    return RichText(
      text: TextSpan(text: '$label: ', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
          children: [TextSpan(text: val, style: const TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.w500))]),
    );
  }

  Widget _buildProgress(String label, int done, int total, Color color) {
    final pct = total > 0 ? done / total : 0.0;
    final allDone = total > 0 && done == total;
    return Row(children: [
      SizedBox(width: 32, child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF475569)))),
      const SizedBox(width: 6),
      Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(
          value: pct, backgroundColor: const Color(0xFFE2E8F0),
          valueColor: AlwaysStoppedAnimation<Color>(allDone ? const Color(0xFF10B981) : color), minHeight: 5))),
      const SizedBox(width: 6),
      SizedBox(width: 42, child: Text(total == 0 ? '—' : '$done/$total', textAlign: TextAlign.right,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: total == 0 ? const Color(0xFF94A3B8) : color))),
    ]);
  }
}
