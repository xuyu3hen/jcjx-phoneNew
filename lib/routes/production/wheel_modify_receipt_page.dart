import '../../index.dart';

/// 轮径修改回执 · 手持机查看页
/// 数据来源：GET /dispatch/wheelModifyReceipt/selectAll（只读）
/// 详情额外调 GET /dispatch/wheelModifyShunting/selectOne 取通知单基本信息与签收情况

// ---------- 通用字段展示辅助（页面与详情共用） ----------
String _txt(dynamic v) => v == null ? '' : v.toString().trim();

String _displayEnds(dynamic v) {
  final s = _txt(v);
  if (s == 'A') return 'A 节';
  if (s == 'B') return 'B 节';
  return '—';
}

String _displayWheel(dynamic v) {
  if (v == null) return '--';
  if (v is num) return '${v.toStringAsFixed(1)} mm';
  final s = _txt(v);
  if (s.isEmpty) return '--';
  final n = num.tryParse(s);
  return n == null ? s : '${n.toStringAsFixed(1)} mm';
}

String _displayPerson(dynamic v) {
  final s = _txt(v);
  return s.isEmpty ? '未匹配到人员' : s;
}

/// 'yyyy-MM-dd HH:mm:ss' → 'MM-dd HH:mm'，为空返回 ''
String _shortTime(dynamic v) {
  final s = _txt(v);
  if (s.length < 16) return s;
  return s.substring(5, 16); // MM-dd HH:mm
}

bool _hasProblem(Map<String, dynamic> row) {
  if (row['hasProblem'] == true) return true;
  return _txt(row['dwRemark']).isNotEmpty;
}

bool _unmatched(Map<String, dynamic> row) =>
    _txt(row['wheelModifyCode']).isEmpty;

String _deliverStatusText(dynamic v) {
  final s = _txt(v);
  if (s == '2') return '传输成功';
  if (s == '1') return '传输失败';
  if (s == '0') return '未传输';
  return '—';
}

String _statusText(dynamic v) {
  final s = _txt(v);
  if (s == '1') return '已完成';
  if (s == '0') return '未完成';
  return '—';
}

class WheelModifyReceiptPage extends StatefulWidget {
  const WheelModifyReceiptPage({super.key});

  @override
  State<WheelModifyReceiptPage> createState() => _WheelModifyReceiptPageState();
}

class _WheelModifyReceiptPageState extends State<WheelModifyReceiptPage> {
  static const int _pageSize = 20;
  static const Color _primary = Color(0xFF2F6FED);
  static const Color _problem = Color(0xFFE6A23C); // 对方提了问题：橙
  static const Color _okGreen = Color(0xFF67C23A);
  static const Color _failRed = Color(0xFFF56C6C);
  static const Color _muted = Color(0xFF909399);
  static const Color _cellBg = Color(0xFFF5F7FA);

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _missionNoCtrl = TextEditingController();
  final TextEditingController _encodeCtrl = TextEditingController();
  final TextEditingController _trainNameCtrl = TextEditingController();

  List<Map<String, dynamic>> _rows = [];
  int _pageNum = 1; // 下一次要加载的页
  int _total = 0;
  bool _loading = false;

  // 筛选条件
  String? _ends; // null=全部 / 'A' / 'B'
  bool? _hasRemark; // null=全部 / true=有问题 / false=无问题
  String? _startTime; // yyyy-MM-dd
  String? _endTime;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(reset: true));
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _missionNoCtrl.dispose();
    _encodeCtrl.dispose();
    _trainNameCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.hasClients &&
        _scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 120) {
      _loadMore();
    }
  }

  Future<void> _load({required bool reset}) async {
    if (_loading) return;
    if (!reset && _rows.length >= _total) return;
    setState(() => _loading = true);
    final targetPage = reset ? 1 : _pageNum;
    final params = <String, dynamic>{
      'pageNum': targetPage,
      'pageSize': _pageSize,
    };
    final missionNo = _missionNoCtrl.text.trim();
    if (missionNo.isNotEmpty) params['missionNo'] = missionNo;
    final encode = _encodeCtrl.text.trim();
    if (encode.isNotEmpty) params['wheelModifyEncode'] = encode;
    final trainName = _trainNameCtrl.text.trim();
    if (trainName.isNotEmpty) params['trainName'] = trainName;
    if (_ends != null) params['ends'] = _ends;
    if (_hasRemark != null) params['hasRemark'] = _hasRemark;
    if (_startTime != null) params['startTime'] = _startTime;
    if (_endTime != null) params['endTime'] = _endTime;

    dynamic res;
    try {
      res = await ProductApi().getWheelModifyReceiptList(queryParametrs: params);
    } catch (_) {
      // ProductApi 内部已统一弹 toast
    }
    if (!mounted) return;
    final total = res is Map ? res['total'] : 0;
    final rawRows = res is Map ? res['rows'] : null;
    final list = (rawRows is List)
        ? rawRows
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];
    setState(() {
      if (reset) {
        _rows = list;
      } else {
        _rows.addAll(list);
      }
      _total = total is num
          ? total.toInt()
          : (int.tryParse('$total') ?? 0);
      _pageNum = targetPage + 1;
      _loading = false;
    });
  }

  Future<void> _loadMore() => _load(reset: false);

  Future<void> _onRefresh() => _load(reset: true);

  Widget _deliverTag(dynamic v) {
    final s = _txt(v);
    Color color;
    String text;
    switch (s) {
      case '2':
        color = _okGreen;
        text = '已推送';
        break;
      case '1':
        color = _failRed;
        text = '推送失败';
        break;
      default:
        color = _muted;
        text = '未推送';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 11)),
    );
  }

  Widget _tag(String text, Color color, {bool filled = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: filled ? color : color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text,
          style: TextStyle(
              color: filled ? Colors.white : color, fontSize: 11)),
    );
  }

  Widget _chip(String label, bool selected) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: selected ? _primary : Colors.grey[100],
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(label,
          style: TextStyle(
              fontSize: 12,
              color: selected ? Colors.white : Colors.black54)),
    );
  }

  Future<String?> _pickDateString() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(2020),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null) return null;
    return '${picked.year}-${picked.month.toString().padLeft(2, '0')}-'
        '${picked.day.toString().padLeft(2, '0')}';
  }

  // ---------- 卡片 ----------
  Widget _buildCard(Map<String, dynamic> row) {
    final problem = _hasProblem(row);
    final unmatched = _unmatched(row);
    final endsText = _txt(row['ends']);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 1.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _showDetail(row),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ① 头部：单号 + 节标签 + 未匹配 + 推送状态
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Text(
                          _txt(row['missionNo']).isEmpty
                              ? '—'
                              : _txt(row['missionNo']),
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        if (endsText.isNotEmpty)
                          _tag(_displayEnds(row['ends']), _primary,
                              filled: true),
                        if (unmatched) _tag('未匹配', _muted),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _deliverTag(row['deliverStatus']),
                ],
              ),
              const SizedBox(height: 8),
              // 节 · 通知单编码
              Text(
                '${endsText.isEmpty ? '' : '节：${_displayEnds(row['ends'])}  ·  '}'
                '通知单编码 ${_txt(row['wheelModifyEncode']).isEmpty ? '—' : _txt(row['wheelModifyEncode'])}',
                style: const TextStyle(fontSize: 12, color: _muted),
              ),
              const SizedBox(height: 4),
              // 机型 · 车号
              Text(
                '机型 ${_txt(row['typeName']).isEmpty ? '—' : _txt(row['typeName'])}  ·  '
                '车号 ${_txt(row['trainName']).isEmpty ? '—' : _txt(row['trainName'])}',
                style: const TextStyle(fontSize: 13, color: Colors.black87),
              ),
              const SizedBox(height: 10),
              const Divider(height: 1, thickness: 0.5),
              const SizedBox(height: 8),
              // ② 人员三行：左姓名 右时间
              _personLine('作业人', row['actioner'], row['actionDate']),
              _personLine('分析人', row['analystName'], row['analysisDate']),
              _personLine('验收人', row['checker'], row['checkDate']),
              const SizedBox(height: 8),
              const Divider(height: 1, thickness: 0.5),
              const SizedBox(height: 10),
              // ③ 轮径两列卡片，避免长数值折行
              Row(
                children: [
                  Expanded(
                      child: _wheelCell('主轮径', row['wheelSizeOneAfter'])),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _wheelCell('备轮径', row['wheelSizeTwoAfter'])),
                ],
              ),
              const SizedBox(height: 10),
              const Divider(height: 1, thickness: 0.5),
              const SizedBox(height: 8),
              // ④ 接收时间
              Text(
                '接收时间  ${_txt(row['receiptTime']).isEmpty ? '—' : _txt(row['receiptTime'])}',
                style: const TextStyle(fontSize: 12, color: _muted),
              ),
              // ⑤ 对方返回原因：仅非空显示
              if (problem) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _problem.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: _problem.withOpacity(0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('对方返回原因',
                          style: TextStyle(
                              fontSize: 12,
                              color: _problem,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(
                        _txt(row['dwRemark']),
                        style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFFB88230),
                            height: 1.4),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _wheelCell(String label, dynamic value) {
    final isEmpty = value == null || _txt(value).isEmpty;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _cellBg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('作业后$label',
              style: const TextStyle(fontSize: 11, color: _muted)),
          const SizedBox(height: 3),
          Text(
            _displayWheel(value),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: isEmpty ? _muted : _primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _personLine(String label, dynamic name, dynamic date) {
    final time = _shortTime(date);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$label  ',
                    style: const TextStyle(fontSize: 12, color: _muted),
                  ),
                  TextSpan(
                    text: _displayPerson(name),
                    style: const TextStyle(
                        fontSize: 13,
                        color: Colors.black87,
                        fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ),
          Text(
            time.isEmpty ? '—' : time,
            style: const TextStyle(fontSize: 12, color: _muted),
          ),
        ],
      ),
    );
  }

  // ---------- 详情 ----------
  void _showDetail(Map<String, dynamic> row) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ReceiptDetailSheet(row: row),
    );
  }

  // ---------- 筛选：右上角按钮拉起弹层（单号/编码/车号/节/日期/对方问题） ----------
  bool get _hasActiveFilter =>
      _missionNoCtrl.text.trim().isNotEmpty ||
      _encodeCtrl.text.trim().isNotEmpty ||
      _trainNameCtrl.text.trim().isNotEmpty ||
      _ends != null ||
      _hasRemark != null ||
      _startTime != null ||
      _endTime != null;

  void _clearFilters() {
    _missionNoCtrl.clear();
    _encodeCtrl.clear();
    _trainNameCtrl.clear();
    _ends = null;
    _hasRemark = null;
    _startTime = null;
    _endTime = null;
  }

  Future<void> _openFilterSheet() async {
    // 未点「查询」直接关闭时还原条件，避免条件与列表不一致
    final missionNo = _missionNoCtrl.text;
    final encode = _encodeCtrl.text;
    final trainName = _trainNameCtrl.text;
    final ends = _ends;
    final hasRemark = _hasRemark;
    final startTime = _startTime;
    final endTime = _endTime;

    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                    child: Row(
                      children: [
                        const Text('搜索条件',
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600)),
                        const Spacer(),
                        IconButton(
                          tooltip: '关闭',
                          onPressed: () => Navigator.of(ctx).pop(false),
                          icon: const Icon(Icons.close, size: 20),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: _buildFilterForm(ctx, setSheetState),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (!mounted) return;
    if (applied == true) {
      await _load(reset: true);
    } else {
      _missionNoCtrl.text = missionNo;
      _encodeCtrl.text = encode;
      _trainNameCtrl.text = trainName;
      setState(() {
        _ends = ends;
        _hasRemark = hasRemark;
        _startTime = startTime;
        _endTime = endTime;
      });
    }
  }

  Widget _buildFilterForm(BuildContext sheetContext, StateSetter setSheetState) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _inputField(_missionNoCtrl, '单号')),
            const SizedBox(width: 8),
            Expanded(child: _inputField(_encodeCtrl, '通知单编码')),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: _inputField(_trainNameCtrl, '车号')),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('节', style: TextStyle(fontSize: 11, color: _muted)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    _filterChip('全部', _ends == null,
                        () => setSheetState(() => _ends = null)),
                    _filterChip('A 节', _ends == 'A',
                        () => setSheetState(() => _ends = 'A')),
                    _filterChip('B 节', _ends == 'B',
                        () => setSheetState(() => _ends = 'B')),
                  ]),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Text('对方问题：', style: TextStyle(fontSize: 13)),
            const SizedBox(width: 4),
            _filterChip('全部', _hasRemark == null,
                () => setSheetState(() => _hasRemark = null)),
            const SizedBox(width: 6),
            _filterChip('有问题', _hasRemark == true,
                () => setSheetState(() => _hasRemark = true)),
            const SizedBox(width: 6),
            _filterChip('无问题', _hasRemark == false,
                () => setSheetState(() => _hasRemark = false)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _dateBtn('开始日期', _startTime, true)),
            const SizedBox(width: 8),
            Expanded(child: _dateBtn('结束日期', _endTime, false)),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42)),
                onPressed: () {
                  setSheetState(_clearFilters);
                  Navigator.of(sheetContext).pop(true);
                },
                child: const Text('重置'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: _primary,
                    minimumSize: const Size(0, 42)),
                onPressed: () => Navigator.of(sheetContext).pop(true),
                child: const Text('查询',
                    style: TextStyle(color: Colors.white)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: _chip(label, selected),
    );
  }

  Widget _inputField(TextEditingController ctrl, String hint) {
    return TextField(
      controller: ctrl,
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 13, color: _muted),
        border: const OutlineInputBorder(),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      ),
    );
  }

  Widget _dateBtn(String label, String? value, bool isStart) {
    return InkWell(
      onTap: () async {
        final d = await _pickDateString();
        if (d != null) {
          setState(() {
            if (isStart) {
              _startTime = d;
            } else {
              _endTime = d;
            }
          });
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey[300]!),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            Icon(Icons.calendar_today, size: 14, color: Colors.grey[500]),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                value ?? label,
                style: TextStyle(
                    fontSize: 13,
                    color: value == null ? _muted : Colors.black87),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 主体 ----------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('轮径修改回执'),
        backgroundColor: _primary,
        foregroundColor: Colors.white,
        actions: [
          TextButton.icon(
            onPressed: _openFilterSheet,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.tune, size: 20),
                if (_hasActiveFilter)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFFD666),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
            label: const Text('搜索', style: TextStyle(fontSize: 14)),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.grey[50],
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Text(
                  '共 $_total 条 · 已按接收时间倒序',
                  style: const TextStyle(fontSize: 12, color: _muted),
                ),
                const Spacer(),
                const Text('点击卡片查看详情',
                    style: TextStyle(fontSize: 12, color: _primary)),
                const Icon(Icons.chevron_right, size: 14, color: _primary),
              ],
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_rows.isEmpty && !_loading) {
      return RefreshIndicator(
        onRefresh: _onRefresh,
        child: ListView(
          children: [
            SizedBox(height: MediaQuery.of(context).size.height * 0.3),
            const Center(
              child: Column(
                children: [
                  Icon(Icons.inbox_outlined, size: 56, color: _muted),
                  SizedBox(height: 12),
                  Text('暂无回执，对方验收完成后会自动回传',
                      style: TextStyle(color: _muted)),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _onRefresh,
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _rows.length + 1,
        itemBuilder: (ctx, i) {
          if (i < _rows.length) {
            return _buildCard(_rows[i]);
          }
          return _buildFooter();
        },
      ),
    );
  }

  Widget _buildFooter() {
    if (_loading && _rows.isNotEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_rows.length >= _total && _rows.isNotEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(
          child: Text('已到底', style: TextStyle(color: _muted, fontSize: 12)),
        ),
      );
    }
    return const SizedBox(height: 16);
  }
}

// ===================================================================
// 回执详情：打开时调 selectOne 取通知单基本信息（置顶）与签收情况
// ===================================================================
class _ReceiptDetailSheet extends StatefulWidget {
  final Map<String, dynamic> row;
  const _ReceiptDetailSheet({required this.row});

  @override
  State<_ReceiptDetailSheet> createState() => _ReceiptDetailSheetState();
}

class _ReceiptDetailSheetState extends State<_ReceiptDetailSheet> {
  static const Color _primary = Color(0xFF2F6FED);
  static const Color _problem = Color(0xFFE6A23C);
  static const Color _muted = Color(0xFF909399);
  static const Color _cellBg = Color(0xFFF5F7FA);
  static const Color _line = Color(0xFFEBEEF5);

  Map<String, dynamic>? _notice;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetchNotice();
  }

  Future<void> _fetchNotice() async {
    final code = _txt(widget.row['wheelModifyCode']);
    if (code.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final res = await ProductApi().getWheelModifyShuntingDetail(code);
      if (res is Map) {
        if (mounted) {
          setState(() => _notice = Map<String, dynamic>.from(res));
        }
      }
    } catch (_) {
      // 接口异常不阻塞详情展示
    }
    if (mounted) setState(() => _loading = false);
  }

  /// 优先用通知单详情字段，缺失则回退到回执行
  dynamic _field(String key) {
    final n = _notice;
    if (n != null && n[key] != null) return n[key];
    return widget.row[key];
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: (ctx, scrollController) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _grabber(),
            const SizedBox(height: 12),
            const Text('回执详情',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            // 基本信息（查询到的，放最上面，仿网页两列表格）
            _sectionHeader('基本信息'),
            _infoTable(),
            // 推送结果
            _pushResultSection(),
            // 轮径回执（按节分卡，来自通知单详情 receipts）
            _receiptsSection(),
            // 签收情况（来自通知单详情 shuntingNoticeList，放最下方）
            _signOffSection(),
            if (_unmatched(widget.row)) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _muted.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  '未匹配到通知单：对方推来的 missionNo 在库中找不到对应通知单，'
                  '通知单补建后对方重推同一 missionNo 会自动补上关联。',
                  style: TextStyle(fontSize: 12, color: _muted, height: 1.4),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _signOffSection() {
    if (_loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: const [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 8),
            Text('加载签收情况…',
                style: TextStyle(fontSize: 12, color: _muted)),
          ],
        ),
      );
    }
    final list = _notice?['shuntingNoticeList'];
    final rows = (list is List)
        ? list
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('签收情况'),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('暂无签收记录',
                style: TextStyle(color: _muted, fontSize: 12)),
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              border: TableBorder.all(color: _line, width: 0.5),
              columnWidths: const {
                0: FixedColumnWidth(90),
                1: FixedColumnWidth(130),
                2: FixedColumnWidth(120),
                3: FixedColumnWidth(80),
                4: FixedColumnWidth(130),
              },
              children: [
                _signRow(const ['调令发布人', '发布时间', '签收部门', '签收人', '签收时间'],
                    isHeader: true),
                ...rows.map((r) => _signRow([
                      _txt(r['applyUserName']),
                      _txt(r['applyTime']),
                      _txt(r['auditDeptName']),
                      _txt(r['auditUserName']),
                      _txt(r['auditTime']),
                    ])),
              ],
            ),
          ),
      ],
    );
  }

  TableRow _signRow(List<String> cells, {bool isHeader = false}) {
    return TableRow(
      decoration:
          isHeader ? const BoxDecoration(color: _cellBg) : null,
      children: cells
          .map((c) => Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Text(
                  c.isEmpty ? '—' : c,
                  style: TextStyle(
                      fontSize: 12,
                      color: isHeader ? Colors.black87 : Colors.black54,
                      fontWeight:
                          isHeader ? FontWeight.bold : FontWeight.normal),
                ),
              ))
          .toList(),
    );
  }

  // ---------------- 基本信息：两列表格 ----------------
  Widget _infoTable() {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: _line),
        borderRadius: BorderRadius.circular(6),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _infoRow('车号', _valueText(_txt(_field('trainName'))), '电务单号',
              _valueText(_txt(_field('oddNumber')))),
          _hDivider(),
          _infoRow(
              '填报人',
              _valueText(_txt(_field('reportUserName'))),
              '推送状态',
              _deliverStatusWidget(_field('deliverStatus'))),
        ],
      ),
    );
  }

  Widget _infoRow(String l1, Widget v1, String l2, Widget v2) {
    return IntrinsicHeight(
      child: Row(
        children: [
          Expanded(child: _infoCell(l1, v1)),
          _vDivider(),
          Expanded(child: _infoCell(l2, v2)),
        ],
      ),
    );
  }

  Widget _infoCell(String label, Widget value) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(label,
                style: const TextStyle(fontSize: 12, color: _muted)),
          ),
          Expanded(child: value),
        ],
      ),
    );
  }

  Widget _valueText(String s) => Text(s.isEmpty ? '—' : s,
      style: const TextStyle(fontSize: 12, color: Colors.black87));

  Widget _deliverStatusWidget(dynamic v) {
    final s = _txt(v);
    String t;
    Color c;
    if (s == '2') {
      t = '已推送';
      c = const Color(0xFF67C23A);
    } else if (s == '1') {
      t = '推送失败';
      c = const Color(0xFFF56C6C);
    } else if (s == '0') {
      t = '未推送';
      c = _muted;
    } else {
      t = '—';
      c = _muted;
    }
    return Text(t,
        style:
            TextStyle(fontSize: 12, color: c, fontWeight: FontWeight.w600));
  }

  // ---------------- 推送结果 ----------------
  Widget _pushResultSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('推送结果'),
        const Text('对方返回原因',
            style: TextStyle(fontSize: 12, color: _muted)),
        const SizedBox(height: 4),
        _remarkBlock(),
        const SizedBox(height: 10),
        const Text('推送返回文案',
            style: TextStyle(fontSize: 12, color: _muted)),
        const SizedBox(height: 4),
        _dwResultBlock(),
      ],
    );
  }

  Widget _dwResultBlock() {
    final text = _txt(_field('dwResult'));
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _cellBg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text.isEmpty ? '—' : text,
        style: const TextStyle(
            fontSize: 12, color: Colors.black54, height: 1.4),
      ),
    );
  }

  // ---------------- 轮径回执：按节分卡（receipts） ----------------
  Widget _receiptsSection() {
    final list = _notice?['receipts'];
    List<Map<String, dynamic>> receipts = [];
    if (list is List) {
      receipts = list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (receipts.isEmpty) {
      receipts = [widget.row];
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('轮径回执'),
        ...receipts.map((r) => _receiptCard(r)),
      ],
    );
  }

  Widget _receiptCard(Map<String, dynamic> r) {
    final ends = _txt(r['ends']);
    final mission = _txt(r['missionNo']);
    final title = ends.isEmpty ? mission : ends + '节 · ' + mission;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        border: Border.all(color: _line),
        borderRadius: BorderRadius.circular(6),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            color: _cellBg,
            child: Text(title,
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87)),
          ),
          _kvRow2('作业人', _displayPerson(r['actioner']), '作业时间',
              _txt(r['actionDate'])),
          _hDivider(),
          _kvRow2('分析人', _displayPerson(r['analystName']), '分析时间',
              _txt(r['analysisDate'])),
          _hDivider(),
          _kvRow2('验收人', _displayPerson(r['checker']), '验收时间',
              _txt(r['checkDate'])),
          _hDivider(),
          _kvRow2(
              '作业后主轮径',
              _displayWheel(r['wheelSizeOneAfter']),
              '作业后备轮径',
              _displayWheel(r['wheelSizeTwoAfter'])),
          _hDivider(),
          _kvRowFull('接收时间', _txt(r['receiptTime'])),
        ],
      ),
    );
  }

  Widget _kvRow2(String l1, String v1, String l2, String v2) {
    return IntrinsicHeight(
      child: Row(
        children: [
          Expanded(child: _kvCell(l1, v1)),
          _vDivider(),
          Expanded(child: _kvCell(l2, v2)),
        ],
      ),
    );
  }

  Widget _kvCell(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(label,
                style: const TextStyle(fontSize: 12, color: _muted)),
          ),
          Expanded(
            child: Text(value.isEmpty ? '—' : value,
                style: const TextStyle(fontSize: 12, color: Colors.black87)),
          ),
        ],
      ),
    );
  }

  Widget _kvRowFull(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(label,
                style: const TextStyle(fontSize: 12, color: _muted)),
          ),
          Expanded(
            child: Text(value.isEmpty ? '—' : value,
                style: const TextStyle(fontSize: 12, color: Colors.black87)),
          ),
        ],
      ),
    );
  }

  Widget _hDivider() => Container(height: 0.5, color: _line);

  Widget _vDivider() => Container(width: 0.5, color: _line);

  Widget _remarkBlock() {
    final problem = _hasProblem(_notice ?? widget.row);
    final text = _txt(_field('dwRemark'));
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: problem ? _problem.withOpacity(0.12) : _cellBg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text.isEmpty ? '—' : text,
        style: TextStyle(
            fontSize: 13,
            color: problem ? const Color(0xFFB88230) : _muted,
            height: 1.4),
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Row(
        children: [
          Container(width: 3, height: 14, color: _primary),
          const SizedBox(width: 6),
          Text(title,
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: _primary)),
        ],
      ),
    );
  }

  Widget _grabber() {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: Colors.grey[300],
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

}
