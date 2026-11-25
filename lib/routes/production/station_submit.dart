import 'dart:typed_data';

import '../../index.dart';

const Color _wsPrimary = Color(0xFF2F6FED);
const Color _wsMissing = Color(0xFFE34D59);

int? _toInt(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString());
}

String _str(dynamic v) => v == null ? '' : v.toString();

String _fmtTime(dynamic v) {
  var s = _str(v);
  if (s.isEmpty) return '';
  s = s.replaceFirst('T', ' ');
  if (s.length > 19) s = s.substring(0, 19);
  return s;
}

List<Map<String, dynamic>> _asList(dynamic v) {
  if (v is List) {
    return v
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  return const <Map<String, dynamic>>[];
}

String _wsLocation(Map<String, dynamic> ws) {
  final text = _str(ws['location']).trim();
  if (text.isNotEmpty) return text;
  final area = _str(ws['area']).trim();
  final house = _str(ws['workHouseName']).trim();
  if (area.isEmpty && house.isEmpty) return _str(ws['locationText']).trim();
  return [house, area].where((e) => e.isNotEmpty).join(' ');
}

/// 工位提报：工位列表 → 工位台账 → 新增提报
class StationSubmitPage extends StatefulWidget {
  const StationSubmitPage({super.key});

  @override
  State<StationSubmitPage> createState() => _StationSubmitPageState();
}

class _StationSubmitPageState extends State<StationSubmitPage> {
  final ProductApi _api = ProductApi();
  final TextEditingController _keywordController = TextEditingController();

  bool _onlyMissing = false;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _workstations = const [];

  int? get _deptId =>
      Global.profile.permissions?.user.deptId ??
      Global.profile.permissions?.user.dept?.deptId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _keywordController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _api.getWorkstationMissingWorkstations(
        deptId: _deptId,
        keyword: _keywordController.text,
        onlyMissing: _onlyMissing,
      );
      if (!mounted) return;
      setState(() {
        _workstations = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '工位加载失败，请稍后重试';
        _loading = false;
      });
    }
  }

  Future<void> _openDetail(Map<String, dynamic> ws) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _WorkstationDetailPage(workstation: ws),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      appBar: AppBar(
        title: const Text('工位提报'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _keywordController,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _load(),
                    decoration: InputDecoration(
                      hintText: '搜索工位名称',
                      isDense: true,
                      filled: true,
                      fillColor: const Color(0xFFF5F6F8),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      prefixIcon: const Icon(Icons.search, size: 20),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('只看有缺失', style: TextStyle(fontSize: 12)),
                  selected: _onlyMissing,
                  selectedColor: const Color(0xFFFFF1E6),
                  checkmarkColor: Colors.orange,
                  onSelected: (v) {
                    setState(() => _onlyMissing = v);
                    _load();
                  },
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
    if (_loading && _workstations.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _workstations.isEmpty) {
      return _wsErrorView(_error!, _load);
    }
    if (_workstations.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 140),
            Center(child: Text('暂无工位', style: TextStyle(color: Colors.grey))),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        itemCount: _workstations.length,
        itemBuilder: (context, index) => _buildWorkstationCard(
          _workstations[index],
        ),
      ),
    );
  }

  Widget _buildWorkstationCard(Map<String, dynamic> ws) {
    final name = _str(ws['workstationName']);
    final dept = _str(ws['deptName']);
    final location = _wsLocation(ws);
    final count = _toInt(ws['itemCount']) ?? 0;
    final lastTime = _fmtTime(ws['lastReportTime']);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openDetail(ws),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF3FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.place_outlined, color: _wsPrimary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (count > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFECE8),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '缺失 $count',
                              style: const TextStyle(
                                fontSize: 11,
                                color: _wsMissing,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (dept.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          dept,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                      ),
                    if (location.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          location,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        lastTime.isEmpty ? '暂无提报记录' : '最近提报 $lastTime',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black38,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.black26),
            ],
          ),
        ),
      ),
    );
  }
}

/// 工位详情：缺失台账列表
class _WorkstationDetailPage extends StatefulWidget {
  final Map<String, dynamic> workstation;

  const _WorkstationDetailPage({required this.workstation});

  @override
  State<_WorkstationDetailPage> createState() => _WorkstationDetailPageState();
}

class _WorkstationDetailPageState extends State<_WorkstationDetailPage> {
  final ProductApi _api = ProductApi();

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _ledgers = const [];

  String get _workstationCode => _str(widget.workstation['workstationCode']);
  String get _workstationName => _str(widget.workstation['workstationName']);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _api.getWorkstationMissingLedgers(
        workstationCode: _workstationCode,
      );
      if (!mounted) return;
      setState(() {
        _ledgers = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '缺失台账加载失败，请稍后重试';
        _loading = false;
      });
    }
  }

  Future<void> _openReport() async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _MissingReportPage(workstation: widget.workstation),
      ),
    );
    if (ok == true) {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dept = _str(widget.workstation['deptName']);
    final location = _wsLocation(widget.workstation);
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      appBar: AppBar(title: Text(_workstationName), centerTitle: true),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.precision_manufacturing_outlined,
                      size: 18,
                      color: _wsPrimary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _workstationName,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                if (dept.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _infoRow('车间', dept),
                  ),
                if (location.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: _infoRow('地点', location),
                  ),
              ],
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: SizedBox(
            height: 46,
            child: ElevatedButton.icon(
              onPressed: _openReport,
              icon: const Icon(Icons.add, size: 20),
              label: const Text('新增提报'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _wsPrimary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 64,
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, color: Colors.black45),
          ),
        ),
        Expanded(
          child: Text(value, style: const TextStyle(fontSize: 13)),
        ),
      ],
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _wsErrorView(_error!, _load);
    }
    if (_ledgers.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 100),
            Center(
              child: Text(
                '暂无缺失台账，点击下方按钮新增提报',
                style: TextStyle(color: Colors.grey, fontSize: 13),
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        itemCount: _ledgers.length,
        itemBuilder: (context, index) => _buildLedgerCard(_ledgers[index]),
      ),
    );
  }

  Widget _buildLedgerCard(Map<String, dynamic> ledger) {
    final status = _toInt(ledger['ledgerStatus']) ?? 0;
    final createdBy = _str(ledger['createdBy']);
    final createdTime = _fmtTime(ledger['createdTime']);
    final remark = _str(ledger['remark']);
    final items = _asList(ledger['itemList'])
      ..sort(
        (a, b) => (_toInt(a['sort']) ?? 0).compareTo(_toInt(b['sort']) ?? 0),
      );
    final typeName = _str(ledger['typeName']);
    final repairProcName = _str(ledger['repairProcName']);
    final handleBy = _str(ledger['handleBy']);
    final handleTime = _fmtTime(ledger['handleTime']);
    final handleRemark = _str(ledger['handleRemark']);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: status == 1
                        ? const Color(0xFFE8F6ED)
                        : const Color(0xFFFFF3E6),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    status == 1 ? '已处理' : '待处理',
                    style: TextStyle(
                      fontSize: 11,
                      color: status == 1
                          ? const Color(0xFF2BA471)
                          : const Color(0xFFED7B2F),
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  [createdBy, createdTime].where((e) => e.isNotEmpty).join('  '),
                  style: const TextStyle(fontSize: 11, color: Colors.black38),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Divider(height: 1),
            if (typeName.isNotEmpty || repairProcName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '机型/修程：${[typeName, repairProcName].where((e) => e.isNotEmpty).join(' - ')}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ),
            ...items.map(_buildItemRow),
            if (remark.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '备注：$remark',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ),
            if (status == 1)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F8FA),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  [
                    '处理人：${handleBy.isEmpty ? '-' : handleBy}',
                    if (handleTime.isNotEmpty) '处理时间：$handleTime',
                    if (handleRemark.isNotEmpty) '处理说明：$handleRemark',
                  ].join('\n'),
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemRow(Map<String, dynamic> item) {
    final partName = _str(item['partName']);
    final itemTypeName = _str(item['itemTypeName']);
    final missingType = _toInt(item['missingType']) ?? 1;
    final configured = item['configured'];
    final images = (item['imageUrlList'] is List)
        ? (item['imageUrlList'] as List).map((e) => _str(e)).where((e) => e.isNotEmpty).toList()
        : <String>[];
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            partName.isEmpty ? '（未填写零部件）' : partName,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (itemTypeName.isNotEmpty) _tag(itemTypeName),
              _tag(
                missingType == 2 ? '作业类型缺失' : '零部件缺失',
                color: _wsMissing,
              ),
              if (configured == false)
                _tag('核对：缺失', color: _wsMissing)
              else if (configured == true)
                _tag('工位配置中已存在', color: Colors.black45)
              else
                _tag('核对：—', color: Colors.black38),
            ],
          ),
          if (images.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: images
                    .map(
                      (p) => _RemoteThumb(
                        path: p,
                        isVideo: ZjcCommonUtils.isVideoMedia(downloadUrl: p),
                      ),
                    )
                    .toList(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tag(String text, {Color? color}) {
    final c = color ?? Colors.black54;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: c.withOpacity(0.08),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: c.withOpacity(0.25)),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: c)),
    );
  }
}

/// 新增工位缺失提报
class _MissingReportPage extends StatefulWidget {
  final Map<String, dynamic> workstation;

  const _MissingReportPage({required this.workstation});

  @override
  State<_MissingReportPage> createState() => _MissingReportPageState();
}

class _MissingItemDraft {
  final TextEditingController nameController = TextEditingController();
  int? itemType;
  final List<String> imagePaths = [];
  bool uploading = false;

  void dispose() => nameController.dispose();
}

class _MissingReportPageState extends State<_MissingReportPage> {
  final ProductApi _api = ProductApi();
  final TextEditingController _remarkController = TextEditingController();
  final List<_MissingItemDraft> _items = [_MissingItemDraft()];

  List<Map<String, dynamic>> _typeProcList = const [];
  List<Map<String, dynamic>> _itemTypes = const [];
  String? _typeCode;
  String? _repairProcCode;
  String? _typeProcCode;
  bool _submitting = false;

  String get _workstationCode => _str(widget.workstation['workstationCode']);

  @override
  void initState() {
    super.initState();
    _typeProcList = _asList(widget.workstation['typeProcList']);
    _loadItemTypes();
  }

  @override
  void dispose() {
    for (final item in _items) {
      item.dispose();
    }
    _remarkController.dispose();
    super.dispose();
  }

  Future<void> _loadItemTypes() async {
    final list = await _api.getWorkstationMissingItemTypes(category: 0);
    if (!mounted) return;
    final seen = <int>{};
    final result = <Map<String, dynamic>>[];
    for (final e in list) {
      final code = _toInt(e['dictCode']);
      final label = _str(e['dictLabel'] ?? e['dictName']);
      if (code == null || label.isEmpty || !seen.add(code)) continue;
      result.add({'dictCode': code, 'dictLabel': label});
    }
    setState(() => _itemTypes = result);
  }

  List<Map<String, dynamic>> get _typeOptions {
    final seen = <String>{};
    final result = <Map<String, dynamic>>[];
    for (final e in _typeProcList) {
      final code = _str(e['typeCode']);
      final name = _str(e['typeName']);
      if (code.isEmpty || name.isEmpty || !seen.add(code)) continue;
      result.add({'code': code, 'name': name});
    }
    return result;
  }

  List<Map<String, dynamic>> get _procOptions {
    final seen = <String>{};
    final result = <Map<String, dynamic>>[];
    for (final e in _typeProcList) {
      if (_str(e['typeCode']) != _typeCode) continue;
      final code = _str(e['repairProcCode']);
      final name = _str(e['repairProcName']);
      if (code.isEmpty || name.isEmpty || !seen.add(code)) continue;
      result.add({'code': code, 'name': name});
    }
    return result;
  }

  void _onTypeChanged(String? code) {
    setState(() {
      _typeCode = code;
      _repairProcCode = null;
      _typeProcCode = null;
    });
  }

  void _onProcChanged(String? code) {
    var typeProcCode = '';
    if (code != null) {
      for (final e in _typeProcList) {
        if (_str(e['typeCode']) == _typeCode &&
            _str(e['repairProcCode']) == code) {
          typeProcCode = _str(e['workstationTypeProcCode']);
          break;
        }
      }
    }
    setState(() {
      _repairProcCode = code;
      _typeProcCode = typeProcCode.isEmpty ? null : typeProcCode;
    });
  }

  void _addItem() {
    setState(() => _items.add(_MissingItemDraft()));
  }

  void _removeItem(int index) {
    if (_items.length <= 1) {
      showToast('至少保留一条作业内容');
      return;
    }
    setState(() {
      _items.removeAt(index).dispose();
    });
  }

  Future<void> _pickImage(_MissingItemDraft draft) async {
    if (draft.uploading) return;
    if (draft.imagePaths.join().length >= 2000) {
      showToast('照片过多，请减少照片数量');
      return;
    }
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('拍照'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('从相册选择'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    XFile? picked;
    try {
      picked = await ImagePicker().pickImage(
        source: source,
        imageQuality: 70,
        maxWidth: 1600,
        maxHeight: 1600,
      );
    } catch (e) {
      showToast('打开相机/相册失败');
      return;
    }
    if (picked == null) return;

    setState(() => draft.uploading = true);
    final path = await _api.uploadWorkstationMissingImage(picked);
    if (!mounted) return;
    if (path != null && draft.imagePaths.join().length + path.length > 2000) {
      setState(() => draft.uploading = false);
      showToast('照片过多，请减少照片数量');
      return;
    }
    setState(() {
      draft.uploading = false;
      if (path != null) draft.imagePaths.add(path);
    });
    if (path == null) {
      showToast('照片上传失败，请重试');
    }
  }

  Future<bool> _checkConfigured(List<Map<String, dynamic>> rows) async {
    if (_typeCode == null || _repairProcCode == null) return true;
    SmartDialog.showLoading(msg: '核对工位配置...');
    final configured = await _api.getWorkstationMissingConfigured(
      workstationCode: _workstationCode,
      typeCode: _typeCode,
      repairProcCode: _repairProcCode,
    );
    SmartDialog.dismiss();
    if (!mounted) return false;

    final hits = <String>[];
    for (final row in rows) {
      final name = _str(row['partName']).trim();
      final type = row['itemType'] as int?;
      final matched = configured.any(
        (c) =>
            _str(c['partName']).trim() == name &&
            _toInt(c['itemType']) == type,
      );
      if (matched) hits.add(name);
    }
    if (hits.isEmpty) return true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('提示'),
        content: Text('以下作业内容在工位配置中已存在：\n${hits.join('、')}\n\n确认仍然提报缺失？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('继续提报'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _submit() async {
    if (_submitting) return;

    final rows = <Map<String, dynamic>>[];
    for (var i = 0; i < _items.length; i++) {
      final draft = _items[i];
      final name = draft.nameController.text.trim();
      final hasOther = draft.itemType != null || draft.imagePaths.isNotEmpty;
      if (name.isEmpty && !hasOther) continue;
      if (name.isEmpty) {
        showToast('第 ${i + 1} 条作业内容的零部件名称不能为空');
        return;
      }
      rows.add({
        'partName': name,
        if (draft.itemType != null) 'itemType': draft.itemType,
        if (draft.imagePaths.isNotEmpty)
          'imageUrlList': List<String>.from(draft.imagePaths),
      });
    }
    if (rows.isEmpty) {
      showToast('请至少填写一条作业内容（零部件名称必填）');
      return;
    }
    if (_typeCode != null && _repairProcCode == null) {
      showToast('已选择机型，请同时选择修程');
      return;
    }
    for (final row in rows) {
      final images = row['imageUrlList'] as List<String>?;
      if (images != null && images.join().length > 2000) {
        showToast('现场照片过多，请减少照片数量');
        return;
      }
    }

    setState(() => _submitting = true);
    try {
      final canSubmit = await _checkConfigured(rows);
      if (!canSubmit || !mounted) return;

      final data = <String, dynamic>{
        'workstationCode': _workstationCode,
        if (_typeCode != null) 'typeCode': _typeCode,
        if (_repairProcCode != null) 'repairProcCode': _repairProcCode,
        if (_typeProcCode != null) 'workstationTypeProcCode': _typeProcCode,
        if (_remarkController.text.trim().isNotEmpty)
          'remark': _remarkController.text.trim(),
        'itemList': rows,
      };
      SmartDialog.showLoading(msg: '提交中...');
      await _api.submitWorkstationMissingReport(data);
      SmartDialog.dismiss();
      if (!mounted) return;
      showToast('提报成功');
      Navigator.pop(context, true);
    } catch (e) {
      SmartDialog.dismiss();
      if (!mounted) return;
      var msg = e.toString();
      if (msg.startsWith('Exception: ')) {
        msg = msg.substring('Exception: '.length);
      }
      if (msg.contains('DioException') || msg.isEmpty) {
        msg = '提报失败，请检查网络后重试';
      }
      showToast(msg);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dept = _str(widget.workstation['deptName']);
    final location = _wsLocation(widget.workstation);
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      appBar: AppBar(title: const Text('新增工位缺失提报'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _sectionCard(
            title: '工位信息',
            children: [
              _readonlyRow('车间', dept),
              _readonlyRow('工位名称', _str(widget.workstation['workstationName'])),
              if (location.isNotEmpty) _readonlyRow('工位地点', location),
            ],
          ),
          const SizedBox(height: 10),
          if (_typeOptions.isNotEmpty) ...[
            _sectionCard(
              title: '功能要素（选填）',
              children: [
                _typeDropdown(),
                if (_procOptions.isNotEmpty) _procDropdown(),
              ],
            ),
            const SizedBox(height: 10),
          ],
          _sectionCard(
            title: '作业内容',
            children: [
              ...List.generate(_items.length, _buildItemEditor),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _addItem,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('新增一条'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _sectionCard(
            title: '备注',
            children: [
              TextField(
                controller: _remarkController,
                maxLines: 3,
                maxLength: 1000,
                decoration: const InputDecoration(
                  hintText: '补充说明（选填）',
                  border: InputBorder.none,
                  counterText: '',
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: SizedBox(
            height: 46,
            child: ElevatedButton(
              onPressed: _submitting ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: _wsPrimary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('提交'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionCard({required String title, required List<Widget> children}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  Widget _readonlyRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: Colors.black45),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _typeDropdown() {
    return DropdownButtonFormField<String>(
      value: _typeCode,
      isExpanded: true,
      decoration: _dropdownDecoration('机型'),
      items: _typeOptions
          .map(
            (e) => DropdownMenuItem<String>(
              value: e['code'] as String,
              child: Text(e['name'] as String, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: _onTypeChanged,
    );
  }

  Widget _procDropdown() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DropdownButtonFormField<String>(
        value: _repairProcCode,
        isExpanded: true,
        decoration: _dropdownDecoration('修程'),
        items: _procOptions
            .map(
              (e) => DropdownMenuItem<String>(
                value: e['code'] as String,
                child:
                    Text(e['name'] as String, overflow: TextOverflow.ellipsis),
              ),
            )
            .toList(),
        onChanged: _onProcChanged,
      ),
    );
  }

  InputDecoration _dropdownDecoration(String label) {
    return InputDecoration(
      labelText: label,
      isDense: true,
      filled: true,
      fillColor: const Color(0xFFF7F8FA),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
    );
  }

  Widget _buildItemEditor(int index) {
    final draft = _items[index];
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFEDEFF2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '作业内容 ${index + 1}',
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.black54,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              InkWell(
                onTap: () => _removeItem(index),
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(Icons.delete_outline, size: 18, color: Colors.black38),
                ),
              ),
            ],
          ),
          TextField(
            controller: draft.nameController,
            maxLength: 255,
            decoration: const InputDecoration(
              hintText: '零部件名称（必填）',
              isDense: true,
              counterText: '',
              border: UnderlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            value: draft.itemType,
            isExpanded: true,
            decoration: _dropdownDecoration('作业类型（选填）'),
            items: _itemTypes
                .map(
                  (e) => DropdownMenuItem<int>(
                    value: e['dictCode'] as int,
                    child: Text(
                      e['dictLabel'] as String,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => draft.itemType = v),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ...draft.imagePaths.map(
                (p) => _RemoteThumb(
                  path: p,
                  isVideo: ZjcCommonUtils.isVideoMedia(downloadUrl: p),
                ),
              ),
              if (draft.uploading)
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFEFEF),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
              if (!draft.uploading)
                InkWell(
                  onTap: () => _pickImage(draft),
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2F4F7),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFE1E4E8)),
                    ),
                    child: const Icon(
                      Icons.add_a_photo_outlined,
                      size: 22,
                      color: Colors.black38,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 远程图片/视频缩略图
class _RemoteThumb extends StatefulWidget {
  final String path;
  final bool isVideo;
  final double size;

  const _RemoteThumb({
    required this.path,
    this.isVideo = false,
    this.size = 64,
  });

  @override
  State<_RemoteThumb> createState() => _RemoteThumbState();
}

class _RemoteThumbState extends State<_RemoteThumb> {
  late final Future<Uint8List?> _future =
      ZjcCommonUtils.loadImageBytes(widget.path);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => ZjcCommonUtils.previewNetworkMedia(
        context,
        widget.path,
        isVideo: widget.isVideo,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: widget.isVideo
              ? Container(
                  color: Colors.black87,
                  child: const Icon(
                    Icons.play_circle_outline,
                    color: Colors.white70,
                    size: 26,
                  ),
                )
              : FutureBuilder<Uint8List?>(
                  future: _future,
                  builder: (context, snapshot) {
                    final bytes = snapshot.data;
                    if (bytes != null) {
                      return Image.memory(bytes, fit: BoxFit.cover);
                    }
                    return Container(
                      color: const Color(0xFFEFEFEF),
                      child: const Icon(
                        Icons.image_outlined,
                        size: 22,
                        color: Colors.black26,
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

Widget _wsErrorView(String message, VoidCallback onRetry) {
  return Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, style: const TextStyle(color: Colors.black54)),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: onRetry, child: const Text('重试')),
      ],
    ),
  );
}
