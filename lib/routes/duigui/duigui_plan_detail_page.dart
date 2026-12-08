import '../../index.dart';
import '../../models/duigui/dg_models.dart';
import '../../services/duigui_local_service.dart';
import 'widgets/duigui_widgets.dart';

/// 计划检查详情（P1）
///
/// 普通对规按 nodePath 分组；工艺写实按 craftGroupId（工艺目录唯一标识）分组。
class DuiguiPlanDetailPage extends StatefulWidget {
  const DuiguiPlanDetailPage({
    super.key,
    required this.planId,
    this.planName = '',
    this.received,
  });

  final String planId;
  final String planName;

  /// 从列表带入的接收状态，概览接口未返回接收字段时作为兜底
  final bool? received;

  @override
  State<DuiguiPlanDetailPage> createState() => _DuiguiPlanDetailPageState();
}

class _DuiguiPlanDetailPageState extends State<DuiguiPlanDetailPage> {
  final _logger = AppLogger.logger;

  bool _loading = true;
  bool _completing = false;
  String? _error;

  Map<String, dynamic> _overview = {};
  Map<String, dynamic> _plan = {};
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _crafts = [];
  Map<String, int> _problemCountByItem = {};
  int _planProblemCount = 0;
  bool _isCraft = false;

  /// '' 全部 / 'todo' 待填 / 'done' 已填
  String _filter = '';
  String _displayName = '';

  /// 已展开的分组 key（默认全部展开）
  final Set<String> _collapsed = <String>{};

  bool get _received =>
      widget.received == true ||
      dgBool(_overview['received']) ||
      dgBool(_plan['received']) ||
      dgText(_overview, ['pushStatus']) == DgPushStatus.received ||
      dgText(_plan, ['pushStatus']) == DgPushStatus.received;

  String get _planStatus => dgText(
        _plan,
        ['status'],
        fallback: dgText(_overview, ['status']),
      );

  String get _phase => dgText(
        _plan,
        ['phase'],
        fallback: dgText(_overview, ['phase']),
      );

  String get _statusLabel {
    final label = DgPlanStatus.labelOf(_planStatus);
    if (label.isNotEmpty) return label;
    final phaseLabel = DgPhase.labelOf(_phase);
    if (phaseLabel.isNotEmpty) return phaseLabel;
    if (_planStatus.isNotEmpty) return _planStatus;
    return _received ? '检查中' : '待接收';
  }

  /// 已完成/归档计划只读，不再提供任何检查操作
  bool get _closed {
    final status = _planStatus;
    return status == '4' || status == '5' || _phase == DgPhase.done;
  }

  bool get _canAssign {
    if (_closed) return false;
    final titles = Global.phoneChildrenMetaTitles;
    // 后台配置了「对规派工」则严格按该菜单；未配置时默认所有可见对规账号可派工（待权限口径确认后收紧）
    if (titles.contains('对规派工') ||
        titles.contains('对规管理') ||
        titles.contains('对规检查')) {
      return true;
    }
    // 后台菜单只给了路由名（duiguijiancha/duiguiguanli）时同样视为有对规权限
    return Global.phoneChildrenRouteNames.any(
      (r) => r.toLowerCase().contains('duigui'),
    );
  }

  int get _finishedCount =>
      _items.where((e) => dgText(e, ['status']) == '1').length;

  int get _assignedCount {
    final v = dgInt(_overview, ['assigned']);
    return v == null || v <= 0 ? _items.length : v;
  }

  @override
  void initState() {
    super.initState();
    _displayName = widget.planName;
    _load();
    _syncPending();
  }

  /// 进入详情时顺带补传离线填报
  Future<void> _syncPending() async {
    final local = DuiguiLocalService();
    try {
      if (await local.pendingCount() == 0) return;
      final result = await local.syncAllPending();
      final success = result['success'] ?? 0;
      if (!mounted) return;
      if (success > 0) {
        showToast('已补传 $success 条填报');
        await _load();
      }
    } catch (e) {
      _logger.e('[对规详情] 补传异常 $e');
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final overview = await DuiguiApi().taskOverview(widget.planId);
      final items = await DuiguiApi().taskItems(planId: widget.planId);
      final isCraft =
          items.any((e) => dgText(e, ['sourceType']) == 'CRAFT');
      List<Map<String, dynamic>> crafts = [];
      if (isCraft) {
        try {
          crafts = await DuiguiApi().taskCraftList(widget.planId);
        } catch (e) {
          _logger.e('[对规详情] 工艺目录加载失败: $e');
        }
      }
      Map<String, int> problemCounts = {};
      int planProblems = 0;
      try {
        final problems = await DuiguiApi().problemByPlan(widget.planId);
        planProblems = problems.length;
        for (final p in problems) {
          final itemId = dgText(p, ['planItemId']);
          if (itemId.isEmpty) continue;
          problemCounts[itemId] = (problemCounts[itemId] ?? 0) + 1;
        }
      } catch (e) {
        _logger.e('[对规详情] 问题汇总加载失败: $e');
      }
      if (!mounted) return;
      final plan = overview['plan'] is Map
          ? Map<String, dynamic>.from(overview['plan'] as Map)
          : Map<String, dynamic>.from(overview);
      setState(() {
        _overview = overview;
        _plan = plan;
        _items = items;
        _crafts = crafts;
        _isCraft = isCraft;
        _problemCountByItem = problemCounts;
        _planProblemCount = planProblems;
        final name = dgText(plan, ['planName']);
        if (name.isNotEmpty) _displayName = name;
        _loading = false;
      });
    } on DgBizException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      _logger.e('[对规详情] $e');
      if (!mounted) return;
      setState(() {
        _error = '加载失败，请检查网络后重试';
        _loading = false;
      });
    }
  }

  Future<void> _receive() async {
    SmartDialog.showLoading(msg: '正在接收...');
    try {
      await DuiguiApi().taskReceive(widget.planId);
      SmartDialog.dismiss();
      showToast('已接收');
      await _load();
    } on DgBizException catch (e) {
      SmartDialog.dismiss();
      showToast(e.message);
    } catch (e) {
      SmartDialog.dismiss();
      _logger.e('[对规详情] 接收失败 $e');
      showToast('接收失败，请检查网络');
    }
  }

  Future<void> _openItem(Map<String, dynamic> item) async {
    if (!_received && !_closed) {
      showToast('请先接收任务后再进行填报');
      return;
    }
    final itemId = dgText(item, ['planItemId']);
    if (itemId.isEmpty) return;
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => DuiguiItemDetailPage(
          planItemId: itemId,
          planId: widget.planId,
          item: item,
          readOnly: _closed,
        ),
      ),
    );
    if (changed == true) _load();
  }

  Future<void> _openAssign() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => DuiguiAssignPage(
          planId: widget.planId,
          planName: _displayName,
          planItems: _items,
          deadline: dgText(_plan, ['endTime']),
        ),
      ),
    );
    if (changed == true) _load();
  }

  void _openProblems() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DuiguiProblemPage(planId: widget.planId),
      ),
    );
  }

  Future<void> _complete() async {
    if (_completing) return;
    setState(() => _completing = true);
    SmartDialog.showLoading(msg: '正在提交完成...');
    try {
      final result = await DuiguiApi().taskComplete(widget.planId);
      SmartDialog.dismiss();
      final complete = dgBool(result['complete']);
      if (complete) {
        showToast('检查完成');
        if (mounted) Navigator.pop(context, true);
        return;
      }
      final todoNos = (result['todoItemNos'] as List? ?? [])
          .map((e) => e.toString())
          .toList();
      final message = dgText(result, ['message'], fallback: '还有项点未提交');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('暂不能完成'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              if (todoNos.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  '未提交项点：${todoNos.join('、')}',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      await _load();
    } on DgBizException catch (e) {
      SmartDialog.dismiss();
      showToast(e.message);
    } catch (e) {
      SmartDialog.dismiss();
      _logger.e('[对规详情] 完成失败 $e');
      showToast('提交失败，请检查网络');
    } finally {
      if (mounted) setState(() => _completing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kDgBg,
      appBar: AppBar(
        backgroundColor: kDgPrimary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          _displayName.isEmpty ? '对规检查' : _displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        actions: [
          if (_planProblemCount > 0)
            IconButton(
              tooltip: '问题整改',
              onPressed: _openProblems,
              icon: Badge(
                label: Text('$_planProblemCount'),
                child: const Icon(Icons.report_problem_outlined),
              ),
            ),
          if (_canAssign)
            IconButton(
              tooltip: '派工',
              onPressed: _openAssign,
              icon: const Icon(Icons.assignment_ind_outlined),
            ),
        ],
      ),
      body: _buildBody(),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return DgErrorState(message: _error!, onRetry: _load);
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 20),
        children: [
          _buildOverviewCard(),
          _buildFilterBar(),
          if (_isCraft) ..._buildCraftGroups() else ..._buildStandardGroups(),
          if (_items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: DgEmptyState(
                icon: Icons.playlist_add_check_outlined,
                text: '该计划暂无派工给你的项点',
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOverviewCard() {
    final planNo = dgText(_plan, ['planNo'], fallback: dgText(_overview, ['planNo']));
    final status = _planStatus;
    final startTime = dgText(_plan, ['startTime'], fallback: dgText(_overview, ['startTime']));
    final endTime = dgText(_plan, ['endTime'], fallback: dgText(_overview, ['endTime']));
    final receiveTime = dgText(_overview, ['receiveTime']);
    final receiveText = dgDateTimeText(receiveTime);
    final assigned = _assignedCount;
    final finished = _finishedCount;
    final progress = assigned <= 0 ? 0.0 : finished / assigned;

    return DgSectionCard(
      title: '计划概览',
      icon: Icons.fact_check_outlined,
      trailing: DgStatusBadge(
        text: _statusLabel,
        color: status == '4'
            ? const Color(0xFF16A34A)
            : status == '5'
                ? const Color(0xFF64748B)
                : kDgPrimary,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (planNo.isNotEmpty)
            Text(
              planNo,
              style: const TextStyle(fontSize: 11.5, color: kDgSub),
            ),
          const SizedBox(height: 6),
          DgInfoRow(
            label: '计划周期',
            value:
                '${dgDateTimeText(startTime)} ~ ${dgDateTimeText(endTime)}',
          ),
          DgInfoRow(
            label: '接收状态',
            value: _received
                ? (receiveText == '—' ? '已接收' : '已接收 · $receiveText')
                : '待接收',
            valueColor: _received ? const Color(0xFF16A34A) : const Color(0xFFD97706),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                '进度 $finished / $assigned',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: kDgTitle,
                ),
              ),
              const Spacer(),
              Text(
                '${(progress * 100).round()}%',
                style: const TextStyle(fontSize: 12, color: kDgSub),
              ),
            ],
          ),
          const SizedBox(height: 5),
          DgProgressBar(value: progress),
          if (!_received && !_closed) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _receive,
                icon: const Icon(Icons.download_done_outlined, size: 16),
                label: const Text('接收任务', style: TextStyle(fontSize: 13)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: kDgPrimary,
                  side: const BorderSide(color: kDgPrimary),
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    const tabs = <String, String>{'': '全部', 'todo': '待填', 'done': '已填'};
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: tabs.entries.map((e) {
          final selected = _filter == e.key;
          final count = e.key.isEmpty
              ? _items.length
              : e.key == 'done'
                  ? _finishedCount
                  : _items.length - _finishedCount;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text('${e.value} $count'),
              selected: selected,
              onSelected: (_) => setState(() => _filter = e.key),
              labelStyle: TextStyle(
                fontSize: 12,
                color: selected ? Colors.white : kDgSub,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
              selectedColor: kDgPrimary,
              backgroundColor: Colors.white,
              side: const BorderSide(color: kDgBorder),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
            ),
          );
        }).toList(),
      ),
    );
  }

  List<Map<String, dynamic>> get _filteredItems {
    if (_filter.isEmpty) return _items;
    return _items.where((e) {
      final done = dgText(e, ['status']) == '1';
      return _filter == 'done' ? done : !done;
    }).toList();
  }

  List<Widget> _buildStandardGroups() {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final item in _filteredItems) {
      final key = dgText(item, ['nodePath'], fallback: '未分组');
      grouped.putIfAbsent(key, () => []).add(item);
    }
    final widgets = <Widget>[];
    grouped.forEach((path, list) {
      widgets.add(_buildGroupCard(
        key: 'std:$path',
        title: path,
        subtitle: '${list.length} 个项点',
        items: list,
      ));
    });
    return widgets;
  }

  List<Widget> _buildCraftGroups() {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final item in _filteredItems) {
      final key = dgText(item, ['craftGroupId'], fallback: '');
      final fallbackKey = dgText(item, ['craftDirectoryName'], fallback: '未分组工艺');
      grouped.putIfAbsent(key.isEmpty ? 'name:$fallbackKey' : key, () => []).add(item);
    }

    final widgets = <Widget>[];
    final rendered = <String>{};
    for (final craft in _crafts) {
      final groupId = dgText(craft, ['craftGroupId']);
      final name = dgText(craft, ['craftName'], fallback: '工艺目录');
      final list = grouped[groupId] ??
          grouped['name:$name'] ??
          <Map<String, dynamic>>[];
      rendered.add(groupId);
      rendered.add('name:$name');
      if (list.isEmpty && _filter.isNotEmpty) continue;
      final total = dgInt(craft, ['contentCount']) ?? list.length;
      final done = dgInt(craft, ['doneCount']) ?? 0;
      final progress = total <= 0 ? 0.0 : done / total;
      widgets.add(_buildGroupCard(
        key: 'craft:$groupId',
        title: name,
        subtitle: [
          dgText(craft, ['modelName'], fallback: dgText(craft, ['modelCode'])),
          dgText(craft, ['craftTypeName']),
          dgText(craft, ['repairProcName']),
        ].where((e) => e.isNotEmpty).join(' · '),
        items: list,
        progress: progress,
        progressText: '$done / $total',
      ));
    }
    grouped.forEach((key, list) {
      if (rendered.contains(key)) return;
      widgets.add(_buildGroupCard(
        key: 'craft:$key',
        title: dgText(list.first, ['craftDirectoryName'], fallback: '工艺内容'),
        subtitle: '${list.length} 条工艺内容',
        items: list,
      ));
    });
    return widgets;
  }

  Widget _buildGroupCard({
    required String key,
    required String title,
    required String subtitle,
    required List<Map<String, dynamic>> items,
    double? progress,
    String? progressText,
  }) {
    final collapsed = _collapsed.contains(key);
    return DgSectionCard(
      title: title,
      icon: Icons.folder_open_outlined,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (progressText != null)
            Text(
              progressText,
              style: const TextStyle(fontSize: 11.5, color: kDgSub),
            ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: () {
              setState(() {
                if (collapsed) {
                  _collapsed.remove(key);
                } else {
                  _collapsed.add(key);
                }
              });
            },
            icon: Icon(
              collapsed ? Icons.expand_more : Icons.expand_less,
              size: 20,
              color: kDgSub,
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (subtitle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                subtitle,
                style: const TextStyle(fontSize: 11.5, color: kDgSub),
              ),
            ),
          if (progress != null) ...[
            DgProgressBar(value: progress),
            const SizedBox(height: 8),
          ],
          if (!collapsed)
            ...items.map(_buildItemTile),
          if (collapsed)
            Text(
              '${items.length} 条待查看',
              style: const TextStyle(fontSize: 11.5, color: kDgSub),
            ),
        ],
      ),
    );
  }

  Widget _buildItemTile(Map<String, dynamic> item) {
    final itemNo = dgText(item, ['itemNo']);
    final content = dgText(item, ['content'], fallback: '未命名项点');
    final status = dgText(item, ['status']);
    final result = dgText(item, ['result']);
    final itemId = dgText(item, ['planItemId']);
    final problems = _problemCountByItem[itemId] ?? 0;
    final done = status == '1';

    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => _openItem(item),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0xFFF1F5F9))),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              padding: const EdgeInsets.symmetric(vertical: 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                itemNo.isEmpty ? '-' : itemNo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: kDgPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    content,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: kDgTitle,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      DgStatusBadge(
                        text: done ? '已填' : '待填',
                        color: done
                            ? const Color(0xFF16A34A)
                            : const Color(0xFFD97706),
                      ),
                      if (result.isNotEmpty)
                        DgStatusBadge(
                          text: DgResult.labelOf(result),
                          color: dgResultColor(result),
                        ),
                      if (problems > 0)
                        DgStatusBadge(
                          text: '问题 $problems',
                          color: const Color(0xFFDC2626),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18, color: kDgSub),
          ],
        ),
      ),
    );
  }

  Widget? _buildBottomBar() {
    if (_loading || _error != null) return null;
    final assigned = _assignedCount;
    final finished = _finishedCount;
    return DgBottomBar(
      child: Row(
        children: [
          Expanded(
            child: Text(
              '已提交 $finished / $assigned',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: kDgTitle,
              ),
            ),
          ),
          if (!_closed)
            SizedBox(
              width: 150,
              child: _received
                  ? DgPrimaryButton(
                      text: '完成我的检查',
                      loading: _completing,
                      onPressed: _complete,
                    )
                  : DgPrimaryButton(
                      text: '请先接收任务',
                      color: const Color(0xFFD97706),
                      onPressed: _receive,
                    ),
            ),
        ],
      ),
    );
  }
}
