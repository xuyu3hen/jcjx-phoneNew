import '../../index.dart';
import '../production/jt28_actual_dispatch_page.dart';
import '../production/jt28_search.dart';
import '../production/jt28_stage_dialogs.dart';

/// 机统28（管理）- 派工
///
/// 按状态汇总当前账号需要处理的机统28记录：
/// 10 待技术科修程、20 待安指派工、40 待车间派工、50 待领活、60 待开工。
/// 卡片按钮按「状态 + 权限」显示：技术方案、安指派工、派工。
class Jt28DispatchTab extends StatefulWidget {
  /// 外层 Tab 切换时递增，用于触发重新加载派工列表
  final int refreshTick;

  const Jt28DispatchTab({Key? key, this.refreshTick = 0}) : super(key: key);

  @override
  State<Jt28DispatchTab> createState() => _Jt28DispatchTabState();
}

class _Jt28DispatchTabState extends State<Jt28DispatchTab> {
  final _logger = AppLogger.logger;

  /// 待办状态：10 待技术科修程、20 待安指派工、40 待车间派工、50 待领活、60 待开工
  static const int _statusWaitTechScheme = 10;
  static const int _statusWaitAnzhi = 20;
  static const int _statusWaitWorkshopDispatch = 40;
  static const int _statusWaitClaim = 50;
  static const int _statusWaitStartWork = 60;

  final List<Map<String, dynamic>> _deptTree = [];
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  // 派工类别：1 安指派工 / 2 自检自修 / 3 车间派工
  int? _dispatchModeFilter;

  @override
  void initState() {
    super.initState();
    _loadDeptTree();
    _loadList();
  }

  @override
  void didUpdateWidget(covariant Jt28DispatchTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      _loadList();
    }
  }

  bool _hasPerm(String perm) {
    final perms = Global.profile.permissions?.permissions;
    if (perms == null || perms.isEmpty) return false;
    return perms.contains(perm) || perms.contains('*:*:*');
  }

  /// 技术科填方案：优先 jt28Dispatch:tech，兼容已有的修程权限
  bool get _canTechScheme =>
      _hasPerm('jt28Dispatch:tech') || _hasPerm('jt28Dispatch:edit2');

  /// 安指派工：优先 jt28Dispatch:anzhi，兼容派工权限
  bool get _canAnzhi =>
      _hasPerm('jt28Dispatch:anzhi') || _hasPerm('jt28Dispatch:edit');

  Future<void> _loadDeptTree() async {
    if (_deptTree.isNotEmpty) return;
    try {
      final res = await ProductApi().getDeptTreeByParentIdList(
        queryParametrs: {
          // 与 Web 端 / 实际派工页一致：227,229~237 共 10 个车间
          'parentIdList': '227,229,230,231,232,233,234,235,236,237'
        },
      );
      if (res is List) {
        for (final e in res) {
          if (e is Map) _deptTree.add(Map<String, dynamic>.from(e));
        }
      }
    } catch (e, stackTrace) {
      _logger.e('机统28派工-车间树加载失败: $e', e, stackTrace);
    }
  }

  Future<void> _loadList() async {
    setState(() => _loading = true);
    try {
      final res = await ProductApi().selectNotCompletedJt28(
        queryParametrs: {
          'pageNum': 1,
          'pageSize': 100,
        },
      );
      List<Map<String, dynamic>> rows = [];
      if (res is Map && res['rows'] is List) {
        rows = (res['rows'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      // 只保留当前需要车间侧处理的记录
      rows = rows.where((e) {
        final ds = e['dispatchStatus'];
        final status =
            ds is num ? ds.toInt() : int.tryParse(ds?.toString() ?? '');
        return status == _statusWaitTechScheme ||
            status == _statusWaitAnzhi ||
            status == _statusWaitWorkshopDispatch ||
            status == _statusWaitClaim ||
            status == _statusWaitStartWork;
      }).toList();
      // 派工类别筛选：车间派工 / 安指派工 / 自检自修全部类别都可查到并可派工；
      // 行上没有派工类别字段时不做过滤，避免把记录误删
      if (_dispatchModeFilter != null) {
        final resolved = rows.map(jt28ResolveDispatchMode).toList();
        if (resolved.any((v) => v != null)) {
          final filtered = <Map<String, dynamic>>[];
          for (var i = 0; i < rows.length; i++) {
            if (resolved[i] == _dispatchModeFilter) filtered.add(rows[i]);
          }
          rows = filtered;
        }
      }
      _logger.i('[机统28派工] 待处理记录 ${rows.length} 条');

      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e, stackTrace) {
      _logger.e('机统28派工-列表加载失败: $e', e, stackTrace);
      if (!mounted) return;
      setState(() => _loading = false);
      showToast('派工列表加载失败，请稍后重试');
    }
  }

  void _openTechScheme(Map<String, dynamic> row) {
    if (!_canTechScheme) {
      showToast('当前账号无技术科修程权限');
      return;
    }
    showDialog<void>(
      context: context,
      builder: (_) => Jt28TechSchemeDialog(
        row: row,
        onSaved: _loadList,
      ),
    );
  }

  void _openAnzhi(Map<String, dynamic> row) {
    if (!_canAnzhi) {
      showToast('当前账号无安指派工权限');
      return;
    }
    showDialog<void>(
      context: context,
      builder: (_) => Jt28AnzhiDialog(
        row: row,
        onSaved: _loadList,
      ),
    );
  }

  Future<void> _openDispatch(Map<String, dynamic> row) async {    if (!_hasPerm('jt28Dispatch:edit')) {
      showToast('当前账号无派工权限');
      return;
    }
    if (_deptTree.isEmpty) {
      await _loadDeptTree();
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (_) => Jt28DispatchDialog(
        row: row,
        deptTree: _deptTree,
        onSaved: _loadList,
      ),
    );
  }

  /// 右上角「筛选」弹层：派工类别（车间派工 / 安指派工 / 自检自修）
  Future<void> _openFilterSheet() async {
    int? selected = _dispatchModeFilter;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const SizedBox(width: 4),
                        const Text(
                          '查询条件',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close, size: 20),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 90,
                            child: Text('派工类别',
                                style: TextStyle(fontSize: 14)),
                          ),
                          Expanded(
                            child: DropdownButtonFormField<int?>(
                              value: selected,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 10),
                                border: OutlineInputBorder(),
                              ),
                              items: [
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('全部类别'),
                                ),
                                ...kJt28DispatchModeText.entries.map(
                                  (e) => DropdownMenuItem<int?>(
                                    value: e.key,
                                    child: Text(e.value),
                                  ),
                                ),
                              ],
                              onChanged: (v) =>
                                  setSheetState(() => selected = v),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6, top: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                Navigator.pop(ctx);
                                setState(() => _dispatchModeFilter = null);
                                _loadList();
                              },
                              child: const Text('重置'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.pop(ctx);
                                setState(() => _dispatchModeFilter = selected);
                                _loadList();
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF1E40AF),
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('查询'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openDetail(Map<String, dynamic> row) {
    final code = row['code']?.toString() ?? '';
    final trainEntryCode = row['trainEntryCode']?.toString() ?? '';
    if (code.isEmpty || trainEntryCode.isEmpty) {
      showToast('记录缺少关键信息，无法查看详情');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Jt28ActualDispatchPage(
          code: code,
          trainEntryCode: trainEntryCode,
          readOnly: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF1F5F9),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 4),
            child: Row(
              children: [
                Text(
                  '待处理 ${_rows.length} 条',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _dispatchModeFilter == null
                        ? '全部派工类别'
                        : kJt28DispatchModeText[_dispatchModeFilter] ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                ),
                TextButton.icon(
                  onPressed: _openFilterSheet,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF1E40AF),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.filter_list, size: 18),
                  label: const Text('筛选'),
                ),
                IconButton(
                  tooltip: '刷新',
                  visualDensity: VisualDensity.compact,
                  onPressed: _loading ? null : _loadList,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _loadList,
                    child: _rows.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              SizedBox(
                                height: MediaQuery.of(context).size.height * 0.5,
                                child: _emptyView(),
                              ),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                            itemCount: _rows.length,
                            itemBuilder: (_, i) => _buildItemCard(_rows[i]),
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _emptyView() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.assignment_turned_in_outlined,
              size: 64, color: Colors.grey.shade300),
          const SizedBox(height: 12),
          Text('暂无待处理的机统28记录',
              style: TextStyle(fontSize: 15, color: Colors.grey.shade600)),
        ],
      ),
    );
  }

  Widget _buildItemCard(Map<String, dynamic> item) {
    final trainType = item['trainType']?.toString() ?? '';
    final trainNum = item['trainNum']?.toString() ?? '';
    final ends = item['ends']?.toString() ?? '';
    final faultDesc = item['faultDescription']?.toString() ?? '';
    final deptName = item['deptName']?.toString() ?? '';
    final teamName = item['teamName']?.toString() ?? '';
    final riskLevel = item['riskLevel']?.toString() ?? '';
    final processMainNode = item['processMainNode']?.toString() ?? '';
    final dispatchModeName =
        item['dispatchModeName']?.toString().isNotEmpty == true
            ? item['dispatchModeName'].toString()
            : (kJt28DispatchModeText[jt28ResolveDispatchMode(item)] ?? '');
    final statusCode = jt28ResolveStatus(item);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _openDetail(item),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$trainType $trainNum$ends',
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Jt28DispatchStatusBadge(statusCode: statusCode),
                ],
              ),
              if (dispatchModeName.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '派工类别: $dispatchModeName',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                ),
              const SizedBox(height: 8),
              if (faultDesc.isNotEmpty) _rowText('故障现象', faultDesc),
              if (processMainNode.isNotEmpty)
                _rowText('工序节点', processMainNode),
              if (deptName.isNotEmpty) _rowText('责任车间', deptName),
              if (teamName.isNotEmpty) _rowText('班组', teamName),
              if (riskLevel.isNotEmpty) _rowText('风险等级', riskLevel),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  SizedBox(
                    height: 34,
                    child: OutlinedButton(
                      onPressed: () => _openDetail(item),
                      child: const Text('查看'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (statusCode == _statusWaitTechScheme && _canTechScheme)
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
                  if (statusCode == _statusWaitAnzhi && _canAnzhi)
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
                  // 车间派工 / 安指派工 / 自检自修 各类别查到的记录都可派工
                  if (_hasPerm('jt28Dispatch:edit'))
                    SizedBox(
                      height: 34,
                      child: ElevatedButton.icon(
                        onPressed: () => _openDispatch(item),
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
          ),
        ),
      ),
    );
  }

  Widget _rowText(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 70,
            child: Text(label,
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
