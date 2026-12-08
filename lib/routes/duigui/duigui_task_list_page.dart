import '../../index.dart';
import '../../models/duigui/dg_models.dart';
import '../../services/duigui_local_service.dart';
import 'widgets/duigui_widgets.dart';

/// 我的对规任务（P0）
///
/// - 数据来源：GET /duigui/duiguiApp/task/list（只读，不再自动回写接收状态）
/// - 接收：POST /duigui/duiguiApp/task/receive?planId=
class DuiguiTaskListPage extends StatefulWidget {
  const DuiguiTaskListPage({super.key});

  @override
  State<DuiguiTaskListPage> createState() => _DuiguiTaskListPageState();
}

class _DuiguiTaskListPageState extends State<DuiguiTaskListPage> {
  final _logger = AppLogger.logger;
  final _local = DuiguiLocalService();

  bool _loading = true;
  bool _syncing = false;
  String? _error;
  String? _statusFilter; // null 全部
  List<Map<String, dynamic>> _tasks = [];
  int _pendingCount = 0;

  static const Map<String, String> _statusTabs = {
    '': '全部',
    'todo': '待检查',
    'doing': '检查中',
    'done': '已完成',
  };

  bool _syncAttempted = false;

  @override
  void initState() {
    super.initState();
    _initialLoad();
    _refreshPendingCount();
  }

  Future<void> _initialLoad() async {
    await _load();
    if (!_syncAttempted) {
      _syncAttempted = true;
      await _trySyncPending();
    }
  }

  Future<void> _refreshPendingCount() async {
    try {
      final n = await _local.pendingCount();
      if (!mounted) return;
      setState(() => _pendingCount = n);
    } catch (_) {}
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await DuiguiApi().taskList(status: _statusFilter);
      if (!mounted) return;
      setState(() {
        _tasks = list;
        _loading = false;
      });
    } on DgBizException catch (e) {
      _logger.e('[对规任务] ${e.message}');
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      _logger.e('[对规任务] $e');
      if (!mounted) return;
      setState(() {
        _error = '网络异常，请稍后重试';
        _loading = false;
      });
    }
  }

  Future<void> _trySyncPending() async {
    if (_syncing) return;
    final n = await _local.pendingCount();
    if (n == 0) {
      if (mounted && _pendingCount != 0) setState(() => _pendingCount = 0);
      return;
    }
    if (!mounted) return;
    setState(() {
      _syncing = true;
      _pendingCount = n;
    });
    var success = 0;
    try {
      final result = await _local.syncAllPending();
      success = result['success'] ?? 0;
      final failed = result['failed'] ?? 0;
      if (!mounted) return;
      if (success > 0) {
        showToast(failed > 0 ? '补传成功 $success 条，失败 $failed 条' : '补传成功 $success 条');
      }
    } catch (e) {
      _logger.e('[对规任务] 补传异常 $e');
    } finally {
      if (mounted) setState(() => _syncing = false);
      await _refreshPendingCount();
      if (mounted && success > 0) await _load();
    }
  }

  Future<void> _receive(Map<String, dynamic> task) async {
    final planId = dgText(task, ['planId']);
    if (planId.isEmpty) {
      showToast('缺少计划编号，无法接收');
      return;
    }
    SmartDialog.showLoading(msg: '正在接收...');
    try {
      await DuiguiApi().taskReceive(planId);
      SmartDialog.dismiss();
      showToast('已接收');
      await _load();
    } on DgBizException catch (e) {
      SmartDialog.dismiss();
      showToast(e.message);
      await _load();
    } catch (e) {
      SmartDialog.dismiss();
      _logger.e('[对规任务] 接收失败 $e');
      showToast('接收失败，请检查网络');
    }
  }

  Future<void> _openPlan(Map<String, dynamic> task) async {
    final planId = dgText(task, ['planId']);
    if (planId.isEmpty) return;
    final received = dgBool(task['received']) ||
        dgText(task, ['pushStatus']) == DgPushStatus.received;
    final status = dgText(task, ['status']);
    final phase = dgText(task, ['phase']);
    final closed =
        status == '4' || status == '5' || phase == DgPhase.done;
    if (!received && !closed) {
      showToast('请先接收任务后再进入检查');
      return;
    }
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => DuiguiPlanDetailPage(
          planId: planId,
          planName: dgText(task, ['planName']),
          received: received,
        ),
      ),
    );
    if (changed == true) _load();
  }

  void _openProblems() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const DuiguiProblemPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kDgBg,
      appBar: AppBar(
        backgroundColor: kDgPrimary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          '对规检查',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            tooltip: '我的整改任务',
            onPressed: _openProblems,
            icon: const Icon(Icons.report_problem_outlined),
          ),
        ],
        bottom: _syncing
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(
                  minHeight: 2,
                  backgroundColor: Color(0xFF1E3A8A),
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : null,
      ),
      body: Column(
        children: [
          _buildFilterBar(),
          if (_pendingCount > 0) _buildPendingBanner(),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: _statusTabs.entries.map((e) {
            final selected = (_statusFilter ?? '') == e.key;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(e.value),
                selected: selected,
                onSelected: (_) {
                  if ((_statusFilter ?? '') == e.key) return;
                  setState(() => _statusFilter = e.key.isEmpty ? null : e.key);
                  _load();
                },
                labelStyle: TextStyle(
                  fontSize: 12.5,
                  color: selected ? Colors.white : kDgSub,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
                selectedColor: kDgPrimary,
                backgroundColor: const Color(0xFFF1F5F9),
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildPendingBanner() {
    return Material(
      color: const Color(0xFFFEF3C7),
      child: InkWell(
        onTap: _syncing ? null : _trySyncPending,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.cloud_upload_outlined,
                  size: 16, color: Color(0xFFB45309)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '有 $_pendingCount 条离线填报待补传，联网后点击重试',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF92400E),
                  ),
                ),
              ),
              if (_syncing)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const Icon(Icons.refresh, size: 16, color: Color(0xFFB45309)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _tasks.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _tasks.isEmpty) {
      return DgErrorState(message: _error!, onRetry: _load);
    }
    if (_tasks.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 40),
            DgEmptyState(
              icon: Icons.assignment_turned_in_outlined,
              text: '暂无对规任务\n派工后这里会显示待检查的计划',
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 20),
        itemCount: _tasks.length,
        itemBuilder: (context, index) => _buildTaskCard(_tasks[index]),
      ),
    );
  }

  Widget _buildTaskCard(Map<String, dynamic> task) {
    final planName = dgText(task, ['planName'], fallback: '对规计划');
    final planNo = dgText(task, ['planNo']);
    final phase = dgText(task, ['phase']);
    final planStatus = dgText(task, ['status']);
    final received = dgBool(task['received']) ||
        dgText(task, ['pushStatus']) == DgPushStatus.received;
    final receiveTime = dgText(task, ['receiveTime']);
    final receiveText = dgDateTimeText(receiveTime);
    final assigned = dgInt(task, ['assigned']) ?? 0;
    final finished = dgInt(task, ['finished']) ?? 0;
    final problems = dgInt(task, ['problems']) ?? 0;
    final startTime = dgText(task, ['startTime']);
    final endTime = dgText(task, ['endTime']);
    final closed = planStatus == '4' ||
        planStatus == '5' ||
        phase == DgPhase.done;
    final canEnter = received || closed;
    final progress = assigned <= 0 ? 0.0 : finished / assigned;

    return Opacity(
      opacity: closed ? 0.62 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kDgBorder),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A0F172A),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _openPlan(task),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        planName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: kDgTitle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DgStatusBadge(
                      text: DgPhase.labelOf(phase).isEmpty
                          ? DgPlanStatus.labelOf(planStatus)
                          : DgPhase.labelOf(phase),
                      color: phase == 'done'
                          ? const Color(0xFF16A34A)
                          : phase == 'doing'
                              ? const Color(0xFF2563EB)
                              : const Color(0xFFD97706),
                    ),
                  ],
                ),
                if (planNo.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    planNo,
                    style: const TextStyle(fontSize: 11.5, color: kDgSub),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.schedule, size: 13, color: kDgSub),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        '${dgDateTimeText(startTime)} ~ ${dgDateTimeText(endTime)}',
                        style: const TextStyle(fontSize: 11.5, color: kDgSub),
                      ),
                    ),
                    DgStatusBadge(
                      text: received ? '已接收' : '待接收',
                      color: received
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFD97706),
                    ),
                  ],
                ),
                if (received && receiveText != '—') ...[
                  const SizedBox(height: 4),
                  Text(
                    '接收时间 $receiveText',
                    style: const TextStyle(fontSize: 11, color: kDgSub),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                '已检 $finished / $assigned',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: kDgTitle,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                '${(progress * 100).round()}%',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: kDgSub,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          DgProgressBar(value: progress),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      children: [
                        Text(
                          '$problems',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: problems > 0
                                ? const Color(0xFFDC2626)
                                : kDgSub,
                          ),
                        ),
                        const Text(
                          '问题',
                          style: TextStyle(fontSize: 10.5, color: kDgSub),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (!received && !closed)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: OutlinedButton(
                          onPressed: () => _receive(task),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kDgPrimary,
                            side: const BorderSide(color: kDgPrimary),
                            visualDensity: VisualDensity.compact,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text(
                            '接收',
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ),
                    FilledButton(
                      onPressed: canEnter ? () => _openPlan(task) : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: kDgPrimary,
                        disabledBackgroundColor: const Color(0xFFCBD5E1),
                        disabledForegroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: Text(
                        closed
                            ? '查看'
                            : received
                                ? '进入检查'
                                : '请先接收',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
