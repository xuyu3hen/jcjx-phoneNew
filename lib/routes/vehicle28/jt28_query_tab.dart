import '../../index.dart';
import '../production/jt28_actual_dispatch_page.dart';
import '../production/jt28_search.dart';

/// 机统28（管理）- 查询
///
/// 查询全部机统28提报记录：动力类型 / 机型 / 车号 / 派工类别 / 状态筛选 + 分页，
/// 点击记录进入只读详情（不展示派工、编辑施修方案操作）。
/// 查询条件统一收在右上角「筛选」弹层里，列表区只展示结果。
class Jt28QueryTab extends StatefulWidget {
  /// 外层 Tab 切换时递增，用于触发重新查询
  final int refreshTick;

  const Jt28QueryTab({Key? key, this.refreshTick = 0}) : super(key: key);

  @override
  State<Jt28QueryTab> createState() => _Jt28QueryTabState();
}

class _Jt28QueryTabState extends State<Jt28QueryTab> {
  final _logger = AppLogger.logger;

  // 筛选数据源
  List<Map<String, dynamic>> _dynamicTypeList = [];
  List<Map<String, dynamic>> _jcTypeList = [];
  List<Map<String, dynamic>> _trainNumList = [];
  Map<String, dynamic> _dynamicSelected = {};
  Map<String, dynamic> _jcTypeSelected = {};
  Map<String, dynamic> _trainNumSelected = {};
  int? _statusFilter;
  // 派工类别：1 安指派工 / 2 自检自修 / 3 车间派工
  int? _dispatchModeFilter;

  // 查询结果
  List<Map<String, dynamic>> _rows = [];
  int _pageNum = 1;
  static const int _pageSize = 10;
  int _total = 0;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadDynamicType();
    _query();
  }

  @override
  void didUpdateWidget(covariant Jt28QueryTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      _query(reset: true);
    }
  }

  Future<void> _loadDynamicType() async {
    try {
      final r = await ProductApi().getDynamicType();
      if (!mounted) return;
      setState(() => _dynamicTypeList = r.toMapList());
    } catch (e, stackTrace) {
      _logger.e('机统28查询-动力类型加载失败: $e', e, stackTrace);
    }
  }

  Future<void> _loadJcType() async {
    try {
      final r = await ProductApi().getJcType(
        queryParametrs: {
          'dynamicCode': _dynamicSelected['code'],
          'pageNum': 0,
          'pageSize': 0,
        },
      );
      if (!mounted) return;
      setState(() => _jcTypeList = r.toMapList());
    } catch (e, stackTrace) {
      _logger.e('机统28查询-机型加载失败: $e', e, stackTrace);
    }
  }

  Future<void> _loadTrainNum() async {
    try {
      final r = await ProductApi().getRepairPlanList(
        queryParametrs: {
          'typeName': _jcTypeSelected['name'],
          'pageNum': 0,
          'pageSize': 0,
        },
      );
      if (!mounted) return;
      setState(() => _trainNumList = r.toMapList());
    } catch (e, stackTrace) {
      _logger.e('机统28查询-车号加载失败: $e', e, stackTrace);
    }
  }

  /// 派工类别本地兜底过滤：
  /// 服务端已按 dispatchMode 过滤时无需处理；若返回里出现其它类别，再按类别过滤一次。
  /// 返回行都没有派工类别字段时不做兜底，避免误删记录（与消息中心记录范围保持一致）。
  List<Map<String, dynamic>> _applyDispatchModeFallback(
      List<Map<String, dynamic>> rows) {
    if (_dispatchModeFilter == null) return rows;
    final resolved = rows.map(jt28ResolveDispatchMode).toList();
    if (!resolved.any((v) => v != null)) return rows;
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < rows.length; i++) {
      if (resolved[i] == _dispatchModeFilter) out.add(rows[i]);
    }
    return out;
  }

  Future<void> _query({bool reset = false}) async {
    if (reset) _pageNum = 1;
    setState(() => _loading = true);
    try {
      final params = <String, dynamic>{
        'pageNum': _pageNum,
        'pageSize': _pageSize,
      };
      final trainEntryCode = _trainNumSelected['code']?.toString() ?? '';
      if (trainEntryCode.isNotEmpty) {
        params['trainEntryCode'] = trainEntryCode;
      }
      final trainType = _jcTypeSelected['name']?.toString() ?? '';
      if (trainType.isNotEmpty) {
        params['trainType'] = trainType;
        params['machineModel'] = _jcTypeSelected['code'];
      }
      if (_dispatchModeFilter != null) {
        params['dispatchMode'] = _dispatchModeFilter;
      }
      if (_statusFilter != null) {
        params['dispatchStatus'] = _statusFilter;
      }

      _logger.i('[机统28查询] 请求参数=$params');
      final r = await ProductApi().selectRepairSys28(queryParametrs: params);

      List<Map<String, dynamic>> rows = [];
      int total = 0;
      if (r is Map) {
        final rawRows = r['rows'];
        if (rawRows is List) {
          rows = rawRows
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        total = int.tryParse('${r['total'] ?? 0}') ?? 0;
      }
      // 派工类别兜底：服务端未按该条件过滤时，保证列表只留所选类别
      rows = _applyDispatchModeFallback(rows);
      _logger.i('[机统28查询] 返回 ${rows.length} 条，total=$total');

      if (!mounted) return;
      setState(() {
        _rows = rows;
        _total = total;
        _loading = false;
      });
    } catch (e, stackTrace) {
      _logger.e('机统28查询失败: $e', e, stackTrace);
      if (!mounted) return;
      setState(() => _loading = false);
      showToast('查询失败，请稍后重试');
    }
  }

  void _resetFilters() {
    setState(() {
      _dynamicSelected = {};
      _jcTypeSelected = {};
      _trainNumSelected = {};
      _statusFilter = null;
      _dispatchModeFilter = null;
      _jcTypeList = [];
      _trainNumList = [];
    });
    _query(reset: true);
  }

  /// 已生效的查询条件摘要（用于右上角下方一行提示）
  List<String> _activeFilterLabels() {
    final labels = <String>[];
    final dynamicName = _dynamicSelected['name']?.toString() ?? '';
    if (dynamicName.isNotEmpty) labels.add(dynamicName);
    final jcTypeName = _jcTypeSelected['name']?.toString() ?? '';
    if (jcTypeName.isNotEmpty) labels.add(jcTypeName);
    final trainNum = _trainNumSelected['trainNum']?.toString() ?? '';
    if (trainNum.isNotEmpty) labels.add(trainNum);
    final modeText = kJt28DispatchModeText[_dispatchModeFilter];
    if (modeText != null) labels.add(modeText);
    final statusText = kJt28DispatchStatusText[_statusFilter];
    if (statusText != null) labels.add(statusText);
    return labels;
  }

  void _openDetail(Map<String, dynamic> item) {
    final code = item['code']?.toString() ?? '';
    final trainEntryCode = item['trainEntryCode']?.toString() ?? '';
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
          _headerBar(),
          _pageInfoBar(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _rows.isEmpty
                    ? _emptyView()
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        itemCount: _rows.length,
                        itemBuilder: (_, i) => _buildItemCard(_rows[i]),
                      ),
          ),
        ],
      ),
    );
  }

  /// 列表顶部条：左侧总数与条件摘要，右侧「筛选」入口（查询条件收在弹层里）
  Widget _headerBar() {
    final labels = _activeFilterLabels();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 0),
      child: Row(
        children: [
          Text(
            '共 $_total 条',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              labels.isEmpty ? '未设置查询条件' : labels.join(' / '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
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
        ],
      ),
    );
  }

  /// 右上角「筛选」弹层：动力类型 / 机型 / 车号 / 派工类别 / 状态
  Future<void> _openFilterSheet() async {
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
            void refresh() {
              if (mounted) setState(() {});
              setSheetState(() {});
            }

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(ctx).viewInsets.bottom,
                ),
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
                      ZjcFormSelectCell(
                        title: '动力类型',
                        text: _dynamicSelected['name'],
                        hintText: '请选择',
                        clickCallBack: () {
                          if (_dynamicTypeList.isEmpty) {
                            showToast('无动力类型选择');
                            return;
                          }
                          ZjcCascadeTreePicker.show(
                            ctx,
                            data: _dynamicTypeList,
                            labelKey: 'name',
                            valueKey: 'code',
                            childrenKey: 'children',
                            title: '选择动力类型',
                            clickCallBack: (selectItem, selectArr) {
                              _dynamicSelected = {
                                'name': selectItem['name'],
                                'code': selectItem['code'],
                              };
                              _jcTypeSelected = {};
                              _trainNumSelected = {};
                              _jcTypeList = [];
                              _trainNumList = [];
                              refresh();
                              _loadJcType();
                            },
                          );
                        },
                      ),
                      ZjcFormSelectCell(
                        title: '机型',
                        text: _jcTypeSelected['name'],
                        hintText: '请选择',
                        clickCallBack: () {
                          if (_jcTypeList.isEmpty) {
                            showToast('请先选择动力类型');
                            return;
                          }
                          ZjcCascadeTreePicker.show(
                            ctx,
                            data: _jcTypeList,
                            labelKey: 'name',
                            valueKey: 'code',
                            childrenKey: 'children',
                            title: '选择机型',
                            clickCallBack: (selectItem, selectArr) {
                              _jcTypeSelected = {
                                'name': selectItem['name'],
                                'code': selectItem['code'],
                              };
                              _trainNumSelected = {};
                              _trainNumList = [];
                              refresh();
                              _loadTrainNum();
                            },
                          );
                        },
                      ),
                      ZjcFormSelectCell(
                        title: '车号',
                        text: _trainNumSelected['trainNum'],
                        hintText: '请选择',
                        clickCallBack: () {
                          if (_trainNumList.isEmpty) {
                            showToast('请先选择机型');
                            return;
                          }
                          ZjcCascadeTreePicker.show(
                            ctx,
                            data: _trainNumList,
                            labelKey: 'trainNum',
                            valueKey: 'code',
                            childrenKey: 'children',
                            title: '选择车号',
                            clickCallBack: (selectItem, selectArr) {
                              _trainNumSelected = {
                                'trainNum': selectItem['trainNum'],
                                'code': selectItem['code'],
                              };
                              refresh();
                            },
                          );
                        },
                      ),
                      _sheetDropdown<int?>(
                        label: '派工类别',
                        value: _dispatchModeFilter,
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
                        onChanged: (v) {
                          _dispatchModeFilter = v;
                          refresh();
                        },
                      ),
                      _sheetDropdown<int?>(
                        label: '状态',
                        value: _statusFilter,
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('全部状态'),
                          ),
                          ...kJt28DispatchStatusText.entries.map(
                            (e) => DropdownMenuItem<int?>(
                              value: e.key,
                              child: Text(e.value),
                            ),
                          ),
                        ],
                        onChanged: (v) {
                          _statusFilter = v;
                          refresh();
                        },
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6, top: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _resetFilters();
                                },
                                child: const Text('重置'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _query(reset: true);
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
              ),
            );
          },
        );
      },
    );
  }

  Widget _sheetDropdown<T>({
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required void Function(T?) onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(label, style: const TextStyle(fontSize: 14)),
          ),
          Expanded(
            child: DropdownButtonFormField<T>(
              value: value,
              isExpanded: true,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                border: OutlineInputBorder(),
              ),
              items: items,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  Widget _pageInfoBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Row(
        children: [
          const Spacer(),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: '上一页',
            onPressed: _pageNum <= 1 || _loading
                ? null
                : () {
                    _pageNum--;
                    _query();
                  },
            icon: const Icon(Icons.chevron_left),
          ),
          Text('第 $_pageNum 页',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: '下一页',
            onPressed: _loading ||
                    _pageNum >= ((_total + _pageSize - 1) ~/ _pageSize)
                ? null
                : () {
                    _pageNum++;
                    _query();
                  },
            icon: const Icon(Icons.chevron_right),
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
          Icon(Icons.inbox, size: 64, color: Colors.grey.shade300),
          const SizedBox(height: 12),
          Text('暂无机统28记录',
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
    final dispatchModeText =
        item['dispatchModeName']?.toString().isNotEmpty == true
            ? item['dispatchModeName'].toString()
            : (kJt28DispatchModeText[jt28ResolveDispatchMode(item)] ?? '');
    final reportTime = item['reportDate']?.toString() ??
        item['reportShowDate']?.toString() ??
        item['createdTime']?.toString() ??
        '';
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
              const SizedBox(height: 8),
              if (faultDesc.isNotEmpty)
                _rowText('故障现象', faultDesc),
              if (processMainNode.isNotEmpty)
                _rowText('工序节点', processMainNode),
              if (dispatchModeText.isNotEmpty)
                _rowText('派工类别', dispatchModeText),
              if (deptName.isNotEmpty) _rowText('责任车间', deptName),
              if (teamName.isNotEmpty) _rowText('班组', teamName),
              if (riskLevel.isNotEmpty) _rowText('风险等级', riskLevel),
              if (reportTime.isNotEmpty) _rowText('提报时间', reportTime),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  '查看详情 >',
                  style: TextStyle(
                    fontSize: 12,
                    color: const Color(0xFF1E40AF),
                    fontWeight: FontWeight.w600,
                  ),
                ),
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
