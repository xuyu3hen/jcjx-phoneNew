import '../../index.dart';
import '../production/jt28_actual_dispatch_page.dart';
import '../production/jt28_search.dart';

/// 机统28（管理）- 查询
///
/// 查询全部机统28提报记录：动力类型 / 机型 / 车号 / 状态筛选 + 分页，
/// 点击记录进入只读详情（不展示派工、编辑施修方案操作）。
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
      // 状态兜底：若服务端未按 dispatchStatus 过滤，保证当前页只展示所选状态
      if (_statusFilter != null) {
        rows = rows.where((e) => jt28ResolveStatus(e) == _statusFilter).toList();
      }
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
      _jcTypeList = [];
      _trainNumList = [];
    });
    _query(reset: true);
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
          _filterCard(),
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

  Widget _filterCard() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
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
                context,
                data: _dynamicTypeList,
                labelKey: 'name',
                valueKey: 'code',
                childrenKey: 'children',
                title: '选择动力类型',
                clickCallBack: (selectItem, selectArr) {
                  setState(() {
                    _dynamicSelected = {
                      'name': selectItem['name'],
                      'code': selectItem['code'],
                    };
                    _jcTypeSelected = {};
                    _trainNumSelected = {};
                    _jcTypeList = [];
                    _trainNumList = [];
                  });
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
                context,
                data: _jcTypeList,
                labelKey: 'name',
                valueKey: 'code',
                childrenKey: 'children',
                title: '选择机型',
                clickCallBack: (selectItem, selectArr) {
                  setState(() {
                    _jcTypeSelected = {
                      'name': selectItem['name'],
                      'code': selectItem['code'],
                    };
                    _trainNumSelected = {};
                    _trainNumList = [];
                  });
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
                context,
                data: _trainNumList,
                labelKey: 'trainNum',
                valueKey: 'code',
                childrenKey: 'children',
                title: '选择车号',
                clickCallBack: (selectItem, selectArr) {
                  setState(() {
                    _trainNumSelected = {
                      'trainNum': selectItem['trainNum'],
                      'code': selectItem['code'],
                    };
                  });
                },
              );
            },
          ),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                const SizedBox(
                  width: 90,
                  child: Text('状态', style: TextStyle(fontSize: 14)),
                ),
                Expanded(
                  child: DropdownButtonFormField<int?>(
                    value: _statusFilter,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      border: OutlineInputBorder(),
                    ),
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
                    onChanged: (v) => setState(() => _statusFilter = v),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10, top: 2),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _resetFilters,
                    child: const Text('重置'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => _query(reset: true),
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
    );
  }

  Widget _pageInfoBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Row(
        children: [
          Text(
            '共 $_total 条',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
          ),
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
