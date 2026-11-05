import '../../index.dart';
import 'package:jcjx_phone/models/progress.dart';
import '../vehicle28/jt28_list_from_progress.dart';

/// 作业进度展示页面
class WorkProgressPage extends StatefulWidget {
  final Map<String, dynamic>? trainInfo;
  const WorkProgressPage({super.key, this.trainInfo});

  @override
  State<WorkProgressPage> createState() => _WorkProgressPageState();
}

class _WorkProgressPageState extends State<WorkProgressPage> {
  var logger = AppLogger.logger;

  List<DeptProgress> deptProgressList = [];
  bool _isLoadingDeptProgress = false;

  /// 所有主节点名称（跨部门取并集，按首次出现顺序）
  final List<String> _mainNodeNames = [];

  /// PageController：让顶部 tab 与 PageView 联动
  late final PageController _pageController;

  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    getWorkProgress();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _extractMainNodeNames() {
    final seen = <String>{};
    for (final dept in deptProgressList) {
      for (final node in dept.repairMainNodeProgressList ?? const []) {
        final name = node.repairMainNodeName;
        if (name != null && name.isNotEmpty && seen.add(name)) {
          _mainNodeNames.add(name);
        }
      }
    }
  }

  void getWorkProgress() async {
    try {
      setState(() {
        _isLoadingDeptProgress = true;
      });
      logger.i(widget.trainInfo.toString());
      Map<String, dynamic> queryParametrs = {};
      queryParametrs['deptIdList'] = [230, 231, 232, 233, 234, 235, 236, 237];
      queryParametrs['repairProcCode'] = widget.trainInfo?['repairProcCode'];
      queryParametrs['trainEntryCode'] = widget.trainInfo?['code'];
      queryParametrs['trainNum'] = widget.trainInfo?['trainNum'];
      queryParametrs['typeCode'] = widget.trainInfo?['typeCode'];
      queryParametrs['workShop'] = true;
      var r = await ProductApi().getWorkProgress(queryParametrs: queryParametrs);

      if (r != null && r is List) {
        List<DeptProgress> deptList = [];
        for (var item in r) {
          if (item is Map<String, dynamic>) {
            try {
              deptList.add(DeptProgress.fromJson(item));
            } catch (e) {
              logger.e('解析部门进度数据失败: $e');
            }
          }
        }
        _mainNodeNames.clear();
        deptProgressList = deptList;
        _extractMainNodeNames();
        _currentPage = 0;
        if (_pageController.hasClients) {
          _pageController.jumpToPage(0);
        }
        if (mounted) {
          setState(() {
            _isLoadingDeptProgress = false;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _isLoadingDeptProgress = false;
          });
        }
      }
    } catch (e) {
      logger.e('获取作业进度数据失败: $e');
      if (mounted) {
        setState(() {
          _isLoadingDeptProgress = false;
        });
      }
    }
  }

  Future<void> _refreshData() async {
    getWorkProgress();
  }

  String? get _currentMainNode =>
      (_currentPage >= 0 && _currentPage < _mainNodeNames.length)
          ? _mainNodeNames[_currentPage]
          : null;

  RepairMainNodeProgress? _findNode(DeptProgress dept) {
    final name = _currentMainNode;
    if (name == null) return null;
    try {
      return dept.repairMainNodeProgressList?.firstWhere(
        (n) => n.repairMainNodeName == name,
      );
    } catch (_) {
      return null;
    }
  }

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
    if (_isLoadingDeptProgress && deptProgressList.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (deptProgressList.isEmpty || _mainNodeNames.isEmpty) {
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
        _buildNodeTabs(),
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            onPageChanged: (i) => setState(() => _currentPage = i),
            itemCount: _mainNodeNames.length,
            itemBuilder: (context, pageIndex) {
              return _buildDeptList();
            },
          ),
        ),
      ],
    );
  }

  /// 顶部主节点自动换行栏（Wrap，一屏全显示，不再横向滑动）
  Widget _buildNodeTabs() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: _mainNodeNames.asMap().entries.map((entry) {
          final index = entry.key;
          final name = entry.value;
          final selected = index == _currentPage;
          return GestureDetector(
            onTap: () {
              _pageController.animateToPage(
                index,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
              );
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: selected
                    ? const Color(0xFF2563EB)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: selected
                      ? const Color(0xFF2563EB)
                      : const Color(0xFFE2E8F0),
                ),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: const Color(0xFF2563EB).withOpacity(0.35),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                name,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight:
                      selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? Colors.white : const Color(0xFF475569),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildDeptList() {
    return RefreshIndicator(
      onRefresh: _refreshData,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        itemCount: deptProgressList.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final dept = deptProgressList[index];
          return _buildDeptCard(dept);
        },
      ),
    );
  }

  Widget _buildDeptCard(DeptProgress dept) {
    final node = _findNode(dept);
    final totalArr = node == null
        ? null
        : (node.totalSelfInspectionCount ?? 0) +
            (node.totalMutualInspectionCount ?? 0) +
            (node.totalJt28Count ?? 0);
    final completeArr = node == null
        ? null
        : (node.completeSelfInspectionCount ?? 0) +
            (node.completeMutualInspectionCount ?? 0) +
            (node.completeJt28Count ?? 0);
    final allDone = node != null &&
        totalArr != null &&
        totalArr > 0 &&
        completeArr == totalArr;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 部门头（左侧彩色竖条 + 部门名 + 合计）
          IntrinsicHeight(
            child: Row(
              children: [
                Container(
                  width: 4,
                  color: allDone
                      ? const Color(0xFF10B981)
                      : const Color(0xFF2563EB),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: allDone
                                ? const Color(0xFFECFDF5)
                                : const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            Icons.business_outlined,
                            size: 16,
                            color: allDone
                                ? const Color(0xFF059669)
                                : const Color(0xFF2563EB),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            dept.deptName ?? '未知部门',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        if (node == null)
                          const Text(
                            '未安排',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF94A3B8)),
                          )
                        else ...[
                          Text(
                            '$completeArr/$totalArr',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: allDone
                                  ? const Color(0xFF059669)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                          if (allDone) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.check_circle,
                                size: 16, color: Color(0xFF10B981)),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(
            height: 1,
            thickness: 1,
            color: Color(0xFFF1F5F9),
          ),
          // 进度项（只展示有安排的种类，没有就放空）
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
            child: node == null
                ? const SizedBox.shrink()
                : () {
                    final kinds = <_ProgressKind>[
                      _ProgressKind.self,
                      _ProgressKind.mutual,
                      _ProgressKind.jt28,
                    ].where((k) {
                      final m = _kindMeta(k);
                      return m.totalOf(node) > 0;
                    }).toList();
                    if (kinds.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return Column(
                      children: [
                        for (var i = 0; i < kinds.length; i++) ...[
                          _buildClickableProgressTile(
                            dept: dept,
                            node: node,
                            kind: kinds[i],
                          ),
                          if (i < kinds.length - 1)
                            const SizedBox(height: 6),
                        ],
                      ],
                    );
                  }(),
          ),
        ],
      ),
    );
  }

  Widget _buildClickableProgressTile({
    required DeptProgress dept,
    required RepairMainNodeProgress node,
    required _ProgressKind kind,
  }) {
    final meta = _kindMeta(kind);
    final complete = meta.completeOf(node);
    final total = meta.totalOf(node);
    final pct = total > 0 ? complete / total : 0.0;
    final done = total > 0 && complete == total;
    final color = done ? const Color(0xFF10B981) : meta.color;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: total == 0
            ? null
            : () {
                if (kind == _ProgressKind.jt28) {
                  // 机统28 → 跳转新页面
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => Jt28ListFromProgress(
                        deptName: dept.deptName ?? '',
                        trainType: widget.trainInfo?['typeName']?.toString(),
                        processMainNode: node.repairMainNodeName ?? '',
                        repairProcCode:
                            widget.trainInfo?['repairProcCode']?.toString(),
                        trainEntryCode:
                            widget.trainInfo?['code']?.toString(),
                        machineModel:
                            widget.trainInfo?['typeCode']?.toString(),
                      ),
                    ),
                  );
                } else {
                  // 自检/互检 → 原有详情弹窗
                  _showProgressDetail(dept, node, kind);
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
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(meta.icon, size: 14, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          meta.label,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${(pct * 100).toStringAsFixed(0)}%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: color,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: pct,
                        backgroundColor: const Color(0xFFE2E8F0),
                        valueColor: AlwaysStoppedAnimation<Color>(color),
                        minHeight: 5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    total == 0 ? '—' : '$complete/$total',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                  if (total > 0)
                    const Icon(Icons.chevron_right,
                        size: 16, color: Color(0xFF94A3B8)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showProgressDetail(
    DeptProgress dept,
    RepairMainNodeProgress node,
    _ProgressKind kind,
  ) {
    final meta = _kindMeta(kind);
    final complete = meta.completeOf(node);
    final total = meta.totalOf(node);
    final pct = total > 0 ? complete / total : 0.0;
    final done = total > 0 && complete == total;
    final color = done ? const Color(0xFF10B981) : meta.color;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 24),
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 20,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: color.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(meta.icon, size: 20, color: color),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${dept.deptName ?? ''} · ${meta.label}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            node.repairMainNodeName ?? '',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close,
                          size: 20, color: Color(0xFF94A3B8)),
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFF1F5F9),
                        minimumSize: const Size(32, 32),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Center(
                  child: SizedBox(
                    width: 140,
                    height: 140,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: 140,
                          height: 140,
                          child: CircularProgressIndicator(
                            value: pct,
                            backgroundColor: const Color(0xFFE2E8F0),
                            valueColor: AlwaysStoppedAnimation<Color>(color),
                            strokeWidth: 10,
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${(pct * 100).toStringAsFixed(0)}%',
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w700,
                                color: color,
                              ),
                            ),
                            const Text(
                              '完成率',
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _buildStatBox(
                        label: '已完成',
                        value: '$complete',
                        color: const Color(0xFF10B981),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildStatBox(
                        label: '总数',
                        value: '$total',
                        color: const Color(0xFF2563EB),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildStatBox(
                        label: '待完成',
                        value: '${total - complete}',
                        color: const Color(0xFFF59E0B),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: color,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      elevation: 0,
                    ),
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('知道了',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                ),
                if (total - complete > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Center(
                      child: Text(
                        '当前接口仅返回计数，待完成明细（具体哪个工序/哪条记录）需后端提供后可对接',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey[500],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStatBox({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }
}

enum _ProgressKind { self, mutual, jt28 }

class _ProgressKindMeta {
  final String label;
  final IconData icon;
  final Color color;
  final int Function(RepairMainNodeProgress) completeOf;
  final int Function(RepairMainNodeProgress) totalOf;
  const _ProgressKindMeta({
    required this.label,
    required this.icon,
    required this.color,
    required this.completeOf,
    required this.totalOf,
  });
}

_ProgressKindMeta _kindMeta(_ProgressKind k) {
  switch (k) {
    case _ProgressKind.self:
      return _ProgressKindMeta(
        label: '自检',
        icon: Icons.check_circle_outline,
        color: const Color(0xFF2563EB),
        completeOf: (n) => n.completeSelfInspectionCount ?? 0,
        totalOf: (n) => n.totalSelfInspectionCount ?? 0,
      );
    case _ProgressKind.mutual:
      return _ProgressKindMeta(
        label: '互检',
        icon: Icons.people_outline,
        color: const Color(0xFFF59E0B),
        completeOf: (n) => n.completeMutualInspectionCount ?? 0,
        totalOf: (n) => n.totalMutualInspectionCount ?? 0,
      );
    case _ProgressKind.jt28:
      return _ProgressKindMeta(
        label: '机统28',
        icon: Icons.build_outlined,
        color: const Color(0xFF8B5CF6),
        completeOf: (n) => n.completeJt28Count ?? 0,
        totalOf: (n) => n.totalJt28Count ?? 0,
      );
  }
}
