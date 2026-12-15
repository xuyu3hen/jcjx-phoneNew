import 'dart:typed_data';

import 'package:camera/camera.dart' show ResolutionPreset;

import '../../index.dart';

const Color _wsPrimary = Color(0xFF2F6FED);

int? _toInt(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString());
}

String _str(dynamic v) => v == null ? '' : v.toString();

/// 取第一个非空字段值，兼容线上线下字段名差异
dynamic _pickValue(Map<String, dynamic> map, List<String> keys) {
  for (final key in keys) {
    final v = map[key];
    if (v == null) continue;
    if (v is String && v.trim().isEmpty) continue;
    return v;
  }
  return null;
}

/// 工位编码：兼容线上线下不同的编码字段名
String _wsCode(Map<String, dynamic> ws) {
  final v = _pickValue(ws, const [
    'workstationCode',
    'stationCode',
    'workstationNo',
    'code',
    'workstationId',
    'id',
  ]);
  return _str(v).trim();
}

/// 与主编码不同的备用编码（线上编码字段不一致时重查用）
String _altWsCode(Map<String, dynamic> ws) {
  final primary = _wsCode(ws);
  for (final key in const [
    'workstationCode',
    'code',
    'stationCode',
    'workstationNo',
    'workstationId',
    'id',
  ]) {
    final v = _str(ws[key]).trim();
    if (v.isNotEmpty && v != primary) return v;
  }
  return '';
}

/// 按已选机型/修程，从工位 typeProcList 里取 workstationTypeProcCode
String _wsTypeProcCodeOf(
  Map<String, dynamic> ws,
  String? typeCode,
  String? repairProcCode,
) {
  final raw = ws['typeProcList'];
  if (raw is! List) return '';
  for (final e in raw) {
    if (e is! Map) continue;
    final m = Map<String, dynamic>.from(e);
    final t = _str(m['typeCode']).trim();
    final p = _str(m['repairProcCode']).trim();
    if (t == (typeCode ?? '') && p == (repairProcCode ?? '')) {
      return _str(m['workstationTypeProcCode']).trim();
    }
  }
  return '';
}

/// 解析台账记录里的作业项集合。
/// 线上网关可能把 itemList 二次序列化为字符串，字段名也可能不同，统一兜底。
List<Map<String, dynamic>> _ledgerItems(Map<String, dynamic> ledger) {
  dynamic raw = _pickValue(ledger, const [
    'itemList',
    'itemInfoList',
    'itemDtoList',
    'ledgerItemList',
    'detailList',
    'contentList',
    'items',
    'content',
  ]);
  if (raw is String) {
    final text = raw.trim();
    if (text.startsWith('[') || text.startsWith('{')) {
      try {
        raw = jsonDecode(text);
      } catch (_) {}
    }
  }
  if (raw is Map) {
    for (final key in const ['data', 'rows', 'list', 'records', 'items']) {
      if (raw[key] is List) {
        raw = raw[key];
        break;
      }
    }
  }
  if (raw is List) {
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  return const <Map<String, dynamic>>[];
}

/// 解析图片/视频地址集合，兼容数组、JSON 字符串、逗号分隔字符串
List<String> _mediaList(dynamic raw) {
  if (raw is String) {
    final text = raw.trim();
    if (text.isEmpty) return const <String>[];
    if (text.startsWith('[') || text.startsWith('{')) {
      try {
        raw = jsonDecode(text);
      } catch (_) {
        raw = text.split(',');
      }
    } else {
      raw = text.split(',');
    }
  }
  if (raw is Map) raw = <dynamic>[raw];
  if (raw is List) {
    return raw
        .map((e) {
          if (e is Map) {
            final v = _pickValue(Map<String, dynamic>.from(e),
                const ['url', 'path', 'fileName', 'fileUrl']);
            return _str(v).trim();
          }
          return _str(e).trim();
        })
        .where((e) => e.isNotEmpty)
        .toList();
  }
  return const <String>[];
}

/// 需记录数据名称：优先取数组 dataItemNameList，回退英文/中文逗号分隔文本
List<String> _dataItemNames(Map<String, dynamic> item) =>
    _nameList(item, const ['dataItemNameList', 'dataItemNames']);

/// 名称列表：优先取数组字段，回退中英文逗号 / 顿号分隔文本
List<String> _nameList(Map<String, dynamic> item, List<String> keys) {
  final raw = _pickValue(item, keys);
  if (raw is List) {
    return raw
        .map((e) => _str(e).trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }
  final text = _str(raw).trim();
  if (text.isEmpty) return const <String>[];
  return text
      .split(RegExp(r'[,，、]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

String _fmtTime(dynamic v) {
  if (v == null) return '';
  if (v is num) {
    final raw = v.toInt();
    final ms = raw > 1000000000000 ? raw : raw * 1000;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}';
  }
  final s = v.toString().trim();
  return s.isEmpty ? '' : s.replaceFirst('T', ' ');
}

String _wsLocation(Map<String, dynamic> ws) {
  final text = _str(ws['location']).trim();
  if (text.isNotEmpty) return text;
  final area = _str(ws['area']).trim();
  final house = _str(ws['workHouseName']).trim();
  if (area.isEmpty && house.isEmpty) return _str(ws['locationText']).trim();
  return [house, area].where((e) => e.isNotEmpty).join(' ');
}

/// 工位提报：单页面完成
/// 选择工位（仅展示车间/工位名称/工位地点）→ 填作业内容 → 确认 → 提报
class StationSubmitPage extends StatefulWidget {
  const StationSubmitPage({super.key});

  @override
  State<StationSubmitPage> createState() => _StationSubmitPageState();
}

class _StationSubmitPageState extends State<StationSubmitPage> {
  final ProductApi _api = ProductApi();
  /// 单条工位作业的现场照片数量上限
  static const int _maxPhotos = 10;
  final List<_MissingItemDraft> _items = [_MissingItemDraft()];

  List<Map<String, dynamic>> _workstations = const [];
  Map<String, dynamic>? _selectedWs;
  bool _loadingWs = true;
  String? _wsError;

  List<Map<String, dynamic>> _jcTypes = const [];
  List<Map<String, dynamic>> _repairProcs = const [];
  /// 范围域的检修作业类型字典（category=0 或不传）
  List<Map<String, dynamic>> _itemTypes = const [];
  /// 工艺域的工艺类型字典（T_CRAFT_TYPE，/subparts/craftType/selectAll）
  List<Map<String, dynamic>> _craftTypes = const [];
  String? _typeCode;
  String? _repairProcCode;
  bool _submitting = false;

  /// 页面滚动控制器（新增零部件后滚到底部）
  final ScrollController _pageController = ScrollController();

  /// 当前展开编辑的条目：已填完的条目默认折叠成一行，点它或新增时才展开
  _MissingItemDraft? _editing;

  /// 卡片左侧色条（按序号循环）
  static const List<Color> _itemAccentColors = [
    Color(0xFF2F6FED),
    Color(0xFF14A3A3),
    Color(0xFFF59E0B),
    Color(0xFF8B5CF6),
  ];

  int? get _deptId =>
      Global.profile.permissions?.user.deptId ??
      Global.profile.permissions?.user.dept?.deptId;

  @override
  void initState() {
    super.initState();
    _editing = _items.first;
    _loadWorkstations();
    _loadJcTypes();
    _loadRepairProcs();
    _loadItemTypes();
    _loadCraftTypes();
  }

  @override
  void dispose() {
    for (final item in _items) {
      item.dispose();
    }
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadWorkstations() async {
    setState(() {
      _loadingWs = true;
      _wsError = null;
    });
    try {
      var list = await _api.getWorkstationMissingWorkstations(
        deptId: _deptId,
      );
      // 当前车间查不到工位时回退为全部车间（接口文档：deptId 不确定可不传）
      if (list.isEmpty && _deptId != null) {
        final all = await _api.getWorkstationMissingWorkstations();
        if (all.isNotEmpty) {
          AppLogger.logger.i(
              '[工位提报] 车间 $_deptId 无工位，已回退为全部车间，共 ${all.length} 个');
          list = all;
        }
      }
      if (!mounted) return;
      setState(() {
        _workstations = list;
        _loadingWs = false;
        // 刷新后同步已选工位的最新数据
        final code = _wsCode(_selectedWs ?? const {});
        if (code.isNotEmpty) {
          for (final ws in list) {
            if (_wsCode(ws) == code) {
              _selectedWs = ws;
              break;
            }
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _wsError = '工位加载失败，请重试';
        _loadingWs = false;
      });
    }
  }

  /// 拉取范围域的检修作业类型字典
  Future<void> _loadItemTypes() async {
    final list = await _api.getWorkstationMissingItemTypes();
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

  /// 拉取工艺域工艺类型下拉（T_CRAFT_TYPE），按当前机型/修程过滤
  Future<void> _loadCraftTypes() async {
    final list = await _api.getWorkstationCraftTypes(
      typeCode: _typeCode,
      repairProcCode: _repairProcCode,
    );
    if (!mounted) return;
    final seen = <String>{};
    final result = <Map<String, dynamic>>[];
    for (final e in list) {
      final code = _str(e['craftTypeCode'] ?? e['code']).trim();
      final name = _str(e['craftTypeName'] ?? e['name']).trim();
      if (code.isEmpty || name.isEmpty || !seen.add(code)) continue;
      result.add({'code': code, 'name': name});
    }
    setState(() {
      _craftTypes = result;
      // 机型/修程切换后，已选工艺类型不在新列表里则清空，避免提交非法值
      final valid = result.map((e) => e['code']).toSet();
      for (final d in _items) {
        if (d.isCraft &&
            (d.craftTypeCode ?? '').isNotEmpty &&
            !valid.contains(d.craftTypeCode)) {
          d.craftTypeCode = null;
          d.craftTypeName = '';
        }
      }
    });
  }

  String _craftTypeLabel(String? code) {
    if (code == null || code.isEmpty) return '';
    for (final e in _craftTypes) {
      if (e['code'] == code) return _str(e['name']);
    }
    return '';
  }

  /// 机型：/subparts/jcType/selectAll
  Future<void> _loadJcTypes() async {
    final r = await _api.getJcType(
      queryParametrs: {'pageNum': 0, 'pageSize': 0},
    );
    if (!mounted) return;
    final seen = <String>{};
    final result = <Map<String, dynamic>>[];
    for (final e in r.toMapList()) {
      final code = _str(e['code']);
      final name = _str(e['name']);
      if (code.isEmpty || name.isEmpty || !seen.add(code)) continue;
      result.add({'code': code, 'name': name});
    }
    setState(() => _jcTypes = result);
  }

  /// 修程：/subparts/repairProc/selectAll
  Future<void> _loadRepairProcs() async {
    final r = await _api.getRepairProc(
      queryParametrs: {'pageNum': 0, 'pageSize': 0},
    );
    if (!mounted) return;
    final seen = <String>{};
    final result = <Map<String, dynamic>>[];
    for (final e in r.toMapList()) {
      final code = _str(e['code']);
      final name = _str(e['name']);
      if (code.isEmpty || name.isEmpty || !seen.add(code)) continue;
      result.add({'code': code, 'name': name});
    }
    setState(() => _repairProcs = result);
  }

  void _selectWorkstation(Map<String, dynamic> ws) {
    setState(() => _selectedWs = ws);
  }

  Future<void> _pickWorkstation() async {
    if (_loadingWs) {
      showToast('工位加载中，请稍候');
      return;
    }
    if (_wsError != null || _workstations.isEmpty) {
      await _loadWorkstations();
      if (!mounted) return;
      if (_workstations.isEmpty) {
        showToast('暂无可选工位');
        return;
      }
    }
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => _WorkstationPickerSheet(
        workstations: _workstations,
        current: _selectedWs,
      ),
    );
    if (picked != null && mounted) _selectWorkstation(picked);
  }

  String _itemTypeLabel(int? code) {
    if (code == null) return '';
    for (final e in _itemTypes) {
      if (e['dictCode'] == code) return e['dictLabel'] as String;
    }
    return '';
  }

  Map<int, String> get _itemTypeLabels => {
        for (final e in _itemTypes) e['dictCode'] as int: e['dictLabel'] as String,
      };

  void _onTypeChanged(String? code) {
    setState(() {
      _typeCode = code;
      _repairProcCode = null;
    });
    _loadCraftTypes();
  }

  void _onProcChanged(String? code) {
    setState(() => _repairProcCode = code);
    _loadCraftTypes();
  }

  void _addItem() {
    final draft = _MissingItemDraft();
    setState(() {
      _items.add(draft);
      _editing = draft;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pageController.hasClients) {
        _pageController.animateTo(
          _pageController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
      draft.nameFocus.requestFocus();
    });
  }

  bool _isItemComplete(_MissingItemDraft draft) =>
      draft.nameController.text.trim().isNotEmpty &&
      draft.imagePaths.isNotEmpty &&
      (!draft.isCraft || (draft.craftTypeCode ?? '').isNotEmpty);

  /// 已完成（零部件名称 + 检修作业项 + 现场照片）的条数
  int get _completeCount => _items.where(_isItemComplete).length;

  void _removeItem(int index) {
    if (_items.length <= 1) {
      showToast('至少保留一条工位作业内容');
      return;
    }
    setState(() {
      final removed = _items.removeAt(index);
      if (identical(removed, _editing)) _editing = null;
      removed.dispose();
    });
  }

  Future<void> _pickImage(_MissingItemDraft draft) async {
    if (draft.uploading) return;
    if (draft.imagePaths.length >= _maxPhotos) {
      showToast('最多只能拍摄 $_maxPhotos 张照片');
      return;
    }
    if (draft.imagePaths.join().length >= 2000) {
      showToast('照片过多，请减少照片数量');
      return;
    }
    // 与检修作业项点保持一致：只能现场拍照，不支持相册/录像；采集端压缩
    final result = await ZjcCommonUtils.openWechatCamera(
      context,
      resolutionPreset: ResolutionPreset.high,
      compressImageMaxSide: 1280,
      compressImageQuality: 75,
      enableRecording: false,
    );
    if (result == null || !mounted) return;
    final XFile picked = result['file'];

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

  Future<bool> _checkConfigured(
    Map<String, dynamic> ws,
    List<Map<String, dynamic>> rows,
  ) async {
    if (_typeCode == null || _repairProcCode == null) return true;
    SmartDialog.showLoading(msg: '核对工位配置...');
    final configured = await _api.getWorkstationMissingConfigured(
      workstationCode: _wsCode(ws),
      typeCode: _typeCode,
      repairProcCode: _repairProcCode,
    );
    SmartDialog.dismiss();
    if (!mounted) return false;

    final hits = <String>[];
    for (final row in rows) {
      // 工艺域不做本地查重：configured/list 是范围域清单，工艺域由后台按工艺目录判定
      if (row['reportDomain'] == 'CRAFT') continue;
      final name = _str(row['partName']).trim();
      final type = row['itemType'] as int?;
      final matched = configured.any((c) {
        if (_str(c['partName']).trim() != name) return false;
        // 只报零部件（未选作业类型）时，按零部件是否存在判断
        if (type == null) return true;
        return _toInt(c['itemType']) == type;
      });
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
    final ws = _selectedWs;
    if (ws == null) {
      showToast('请先选择工位');
      return;
    }

    final rows = <Map<String, dynamic>>[];
    final confirmRows = <Map<String, dynamic>>[];
    for (var i = 0; i < _items.length; i++) {
      final draft = _items[i];
      final name = draft.nameController.text.trim();
      final dataName = draft.dataNameController.text.trim();
      final craftContent = draft.craftContentController.text.trim();
      final craftTypeCode = (draft.craftTypeCode ?? '').trim();
      final hasOther = (draft.isScope
              ? draft.itemType != null
              : craftTypeCode.isNotEmpty) ||
          draft.imagePaths.isNotEmpty ||
          dataName.isNotEmpty ||
          craftContent.isNotEmpty;
      if (name.isEmpty && !hasOther) continue;
      if (name.isEmpty) {
        showToast('第 ${i + 1} 条：请填写零部件名称');
        return;
      }
      // 范围域：itemType 可空（为空按"零部件缺失"提报）；工艺域：工艺类型必填
      if (draft.isCraft && craftTypeCode.isEmpty) {
        showToast('第 ${i + 1} 条：请选择工艺类型');
        return;
      }
      // 工艺域：缺失工艺内容 / 缺失工艺数据 至少填一项
      if (draft.isCraft && craftContent.isEmpty && dataName.isEmpty) {
        showToast('第 ${i + 1} 条：请至少填写一条缺失的工艺内容或工艺数据名称');
        return;
      }
      if (draft.imagePaths.isEmpty) {
        showToast('第 ${i + 1} 条：请上传现场照片');
        return;
      }
      // 按 reportDomain 组装提报字段（手持机对接说明 3.3）
      final row = <String, dynamic>{
        'partName': name,
        'reportDomain': draft.domain, // SCOPE / CRAFT
        'imageUrlList': List<String>.from(draft.imagePaths),
        if (draft.isScope && draft.itemType != null) 'itemType': draft.itemType,
        if (draft.isCraft) 'craftTypeCode': craftTypeCode,
        if (draft.isCraft && craftContent.isNotEmpty)
          'craftContentNames': craftContent,
        if (dataName.isNotEmpty) 'dataItemNames': dataName,
      };
      rows.add(row);
      confirmRows.add({
        'partName': name,
        'domain': draft.domain,
        'domainName': draft.isScope ? '范围写实' : '工艺写实',
        if (draft.isScope)
          'itemTypeName': draft.itemType == null
              ? '未选（按零部件缺失提报）'
              : _itemTypeLabel(draft.itemType),
        if (draft.isCraft) 'craftTypeName': draft.craftTypeName,
        'craftContent': craftContent,
        'images': List<String>.from(draft.imagePaths),
        'dataName': dataName,
      });
    }
    if (rows.isEmpty) {
      showToast('请至少填写一条工位作业内容');
      return;
    }
    if (_typeCode == null) {
      showToast('请选择机型');
      return;
    }
    if (_repairProcCode == null) {
      showToast('请选择修程');
      return;
    }
    for (final row in rows) {
      final images = row['imageUrlList'] as List<String>?;
      if (images != null && images.join().length > 2000) {
        showToast('现场照片过多，请减少照片数量');
        return;
      }
    }

    // 提交前确认：先汇总展示本次要提报的内容，确认后才真正提交
    final confirmed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _ReportConfirmPage(rows: confirmRows),
      ),
    );
    if (!mounted || confirmed != true) return;

    setState(() => _submitting = true);
    try {
      final canSubmit = await _checkConfigured(ws, rows);
      if (!canSubmit || !mounted) return;

      final data = <String, dynamic>{
        'workstationCode': _wsCode(ws),
        if (_wsTypeProcCodeOf(ws, _typeCode, _repairProcCode).isNotEmpty)
          'workstationTypeProcCode':
              _wsTypeProcCodeOf(ws, _typeCode, _repairProcCode),
        'typeCode': _typeCode,
        'repairProcCode': _repairProcCode,
        // 台账冗余主域（取首行明细，仅列表标签用）
        'reportDomain': rows.first['reportDomain'],
        'itemList': rows,
      };
      SmartDialog.showLoading(msg: '提交中...');
      await _api.submitWorkstationMissingReport(data);
      SmartDialog.dismiss();
      if (!mounted) return;
      showToast('提报成功');
      // 单页流程：清空作业内容，保留已选工位，可继续提报下一条
      _resetForm();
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

  void _resetForm() {
    setState(() {
      for (final item in _items) {
        item.dispose();
      }
      _items
        ..clear()
        ..add(_MissingItemDraft());
      _typeCode = null;
      _repairProcCode = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      appBar: AppBar(
        title: const Text('工位写实'),
        centerTitle: true,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadingWs ? null : _loadWorkstations,
          ),
        ],
      ),
      body: ListView(
        controller: _pageController,
        padding: const EdgeInsets.all(12),
        children: [
          _buildWorkstationCard(),
          const SizedBox(height: 10),
          _sectionCard(
            title: '机型修程',
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _typeDropdown()),
                  const SizedBox(width: 8),
                  Expanded(child: _procDropdown()),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          _sectionCard(
            title: '工位作业内容',
            trailing: Text(
              '已填 $_completeCount/${_items.length}',
              style: const TextStyle(fontSize: 12, color: Colors.black45),
            ),
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Text(
                  '零部件名称、检修作业项、现场照片均为必填',
                  style: TextStyle(fontSize: 11, color: Colors.black45),
                ),
              ),
              ...List.generate(_items.length, _buildItemEditor),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 40,
                child: OutlinedButton.icon(
                  onPressed: _addItem,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text('新增第 ${_items.length + 1} 条'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _wsPrimary,
                    side: const BorderSide(color: Color(0xFFBBD0F5)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Text(
                _items.length == _completeCount
                    ? '共 ${_items.length} 项'
                    : '共 ${_items.length} 项 · ${_items.length - _completeCount} 项未填完整',
                style: const TextStyle(fontSize: 12, color: Colors.black45),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: _submitting ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _wsPrimary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: const Color(0xFFC6D6F2),
                      disabledForegroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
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
                        : Text(
                            '提交（$_completeCount/${_items.length}）',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 工位选择卡：未选时点击选择；已选时只展示车间/工位名称/工位地点
  Widget _buildWorkstationCard() {
    final ws = _selectedWs;
    return _sectionCard(
      title: '工位',
      trailing: ws == null
          ? null
          : InkWell(
              onTap: _pickWorkstation,
              child: const Text(
                '更换',
                style: TextStyle(fontSize: 13, color: _wsPrimary),
              ),
            ),
      children: [
        if (ws == null)
          InkWell(
            onTap: _pickWorkstation,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  const Icon(Icons.place_outlined, size: 18, color: _wsPrimary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _wsError ?? (_loadingWs ? '工位加载中...' : '请选择工位'),
                      style: const TextStyle(fontSize: 14, color: Colors.black54),
                    ),
                  ),
                  if (_loadingWs)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    const Icon(Icons.chevron_right, color: Colors.black26),
                ],
              ),
            ),
          )
        else ...[
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(Icons.place_outlined, size: 15, color: Colors.black45),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  [_str(ws['deptName']), _str(ws['workstationName'])]
                      .where((e) => e.isNotEmpty)
                      .join(' · '),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (_wsLocation(ws).isNotEmpty)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF2F4F7),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      // 地点完整展示，过长时换行而不是省略
                      child: Text(
                        '地点：${_wsLocation(ws)}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black45,
                        ),
                      ),
                    ),
                  ),
                )
              else
                const Spacer(),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => _WorkstationLedgerPage(
                      workstation: ws,
                      itemTypeLabels: _itemTypeLabels,
                      jcTypes: _jcTypes,
                      itemTypes: _itemTypes,
                    ),
                  ),
                ),
                icon: const Icon(Icons.receipt_long_outlined, size: 14),
                label: const Text('提报记录'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  foregroundColor: const Color(0xFF2F6FED),
                  side: const BorderSide(color: Color(0x332F6FED)),
                  textStyle: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w500),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _sectionCard({
    required String title,
    required List<Widget> children,
    Widget? trailing,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEDF0F5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 12,
                decoration: BoxDecoration(
                  color: _wsPrimary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (trailing != null) ...[
                const Spacer(),
                trailing,
              ],
            ],
          ),
          const SizedBox(height: 4),
          ...children,
        ],
      ),
    );
  }

  Widget _typeDropdown() {
    return DropdownButtonFormField<String>(
      value: _typeCode,
      isExpanded: true,
      decoration: _dropdownDecoration('机型（必填）'),
      items: _jcTypes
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
    return DropdownButtonFormField<String>(
      value: _repairProcCode,
      isExpanded: true,
      decoration: _dropdownDecoration('修程（必填）'),
      items: _repairProcs
          .map(
            (e) => DropdownMenuItem<String>(
              value: e['code'] as String,
              child:
                  Text(e['name'] as String, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: _onProcChanged,
    );
  }

  InputDecoration _dropdownDecoration(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(fontSize: 12, color: Colors.black45),
      isDense: true,
      filled: true,
      fillColor: const Color(0xFFF4F6F9),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
    );
  }

  /// 需记录数据名称输入框，样式与机型修程下拉保持一致
  InputDecoration _dataFieldDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 12, color: Colors.black38),
      isDense: true,
      filled: true,
      fillColor: const Color(0xFFF4F6F9),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
    );
  }

  /// 状态标签：已完成 / 未填名称 / 未选工艺类型 / 未拍照 / 按零部件缺失提报
  Widget _statusChip(_MissingItemDraft draft) {
    final name = draft.nameController.text.trim();
    final complete = _isItemComplete(draft);
    final String text;
    var isHint = false;
    if (complete) {
      text = '已完成';
    } else if (name.isEmpty) {
      text = '未填名称';
    } else if (draft.isCraft && (draft.craftTypeCode ?? '').isEmpty) {
      text = '未选工艺类型';
    } else if (draft.imagePaths.isEmpty) {
      text = '未拍照';
    } else {
      // 范围域未选作业类型：按"零部件缺失"提报
      text = '按零部件缺失提报';
      isHint = true;
    }
    final bg = complete
        ? const Color(0xFFE7F7EE)
        : isHint
            ? const Color(0xFFEAF1FE)
            : const Color(0xFFFDECEC);
    final fg = complete
        ? const Color(0xFF18A058)
        : isHint
            ? _wsPrimary
            : const Color(0xFFE5484D);
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: fg)),
    );
  }

  /// 域切换分段控件：范围写实 · 工艺写实
  Widget _domainSwitch(_MissingItemDraft draft) {
    final items = [
      _DomainSwitchItem(domain: 'SCOPE', label: '范围写实'),
      _DomainSwitchItem(domain: 'CRAFT', label: '工艺写实'),
    ];
    return Container(
      height: 28,
      decoration: BoxDecoration(
        color: const Color(0xFFF2F4F7),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: items.map((it) {
          final selected = draft.domain == it.domain;
          return Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() {
                  draft.domain = it.domain;
                  if (it.domain == 'SCOPE') {
                    draft.craftTypeCode = null;
                    draft.craftTypeName = '';
                  } else {
                    draft.itemType = null;
                  }
                });
              },
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: selected
                      ? const [
                          BoxShadow(
                            color: Color(0x1F000000),
                            blurRadius: 2,
                            offset: Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  it.label,
                  style: TextStyle(
                    fontSize: 12,
                    color: selected ? _wsPrimary : Colors.black54,
                    fontWeight:
                        selected ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  /// 作业项下拉：浅蓝底的小下拉。按域分别渲染
  Widget _typePill(_MissingItemDraft draft) {
    // 范围域 → 检修作业类型；工艺域 → 工艺作业类型
    if (draft.isCraft) {
      return _craftTypePill(draft);
    }
    return _scopeTypePill(draft);
  }

  /// 范围域 - 检修作业类型下拉
  Widget _scopeTypePill(_MissingItemDraft draft) {
    return Container(
      width: 86,
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF1FE),
        borderRadius: BorderRadius.circular(6),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: draft.itemType,
          isExpanded: true,
          isDense: true,
          icon: const Icon(
            Icons.keyboard_arrow_down,
            size: 16,
            color: Colors.black45,
          ),
          hint: const Text(
            '检修作业项',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: Colors.black45),
          ),
          style: const TextStyle(fontSize: 11, color: Colors.black87),
          items: _itemTypes
              .map(
                (e) => DropdownMenuItem<int>(
                  value: _toInt(e['dictCode']),
                  child: Text(
                    _str(e['dictLabel']),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (v) => setState(() => draft.itemType = v),
        ),
      ),
    );
  }

  /// 工艺域 - 工艺类型下拉（T_CRAFT_TYPE）
  Widget _craftTypePill(_MissingItemDraft draft) {
    return Container(
      width: 86,
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFE7F7EE),
        borderRadius: BorderRadius.circular(6),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: (draft.craftTypeCode ?? '').isEmpty
              ? null
              : draft.craftTypeCode,
          isExpanded: true,
          isDense: true,
          icon: const Icon(
            Icons.keyboard_arrow_down,
            size: 16,
            color: Colors.black45,
          ),
          hint: const Text(
            '工艺类型',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: Colors.black45),
          ),
          style: const TextStyle(fontSize: 11, color: Colors.black87),
          items: _craftTypes
              .map(
                (e) => DropdownMenuItem<String>(
                  value: _str(e['code']),
                  child: Text(
                    _str(e['name']),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (v) => setState(() {
            draft.craftTypeCode = v;
            draft.craftTypeName = _craftTypeLabel(v);
          }),
        ),
      ),
    );
  }

  /// 现场照片区：无照片显示“去拍照”，有照片显示缩略图 + 补拍
  Widget _photoArea(_MissingItemDraft draft) {
    if (draft.uploading) {
      return Container(
        width: 88,
        height: 44,
        decoration: BoxDecoration(
          color: const Color(0xFFF2F5F9),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFCBD5E1)),
        ),
        child: const Center(
          child: SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (draft.imagePaths.isEmpty) {
      return InkWell(
        onTap: () => _pickImage(draft),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 88,
          height: 44,
          decoration: BoxDecoration(
            color: _wsPrimary,
            borderRadius: BorderRadius.circular(6),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.photo_camera_outlined,
                size: 15,
                color: Colors.white,
              ),
              SizedBox(width: 3),
              Text(
                '拍照',
                style: TextStyle(fontSize: 12, color: Colors.white),
              ),
            ],
          ),
        ),
      );
    }
    return SizedBox(
      width: 88,
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        alignment: WrapAlignment.end,
        children: [
          // 多张时只展示第一张，点击进入图集左右翻看
          _RemoteThumb(
            path: draft.imagePaths.first,
            size: 42,
            isVideo: ZjcCommonUtils.isVideoMedia(
              downloadUrl: draft.imagePaths.first,
            ),
            count: draft.imagePaths.length,
            onTap: () => ZjcCommonUtils.previewNetworkImages(
              context,
              draft.imagePaths,
            ),
            onRemove: () => setState(() => draft.imagePaths.removeAt(0)),
          ),
          if (draft.imagePaths.length < _maxPhotos)
            InkWell(
              onTap: () => _pickImage(draft),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.photo_camera_outlined,
                      size: 14,
                      color: Colors.black45,
                    ),
                    SizedBox(height: 1),
                    Text(
                      '补拍',
                      style: TextStyle(fontSize: 9, color: Colors.black45),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildItemEditor(int index) {
    final draft = _items[index];
    // 已填完且不是当前编辑项 → 折叠成一行
    if (_isItemComplete(draft) && !identical(draft, _editing)) {
      return _buildCollapsedItem(index, draft);
    }
    return _buildEditingItem(index, draft);
  }

  /// 已填完的条目：一行展示 序号 / 名称 / 域标签 / 作业项 / 照片张数 / 已填，
  /// 点击重新展开修改
  Widget _buildCollapsedItem(int index, _MissingItemDraft draft) {
    final typeName = draft.isScope
        ? _itemTypeLabel(draft.itemType)
        : draft.craftTypeName;
    final domainLabel = draft.isScope ? '范围' : '工艺';
    final domainColor =
        draft.isScope ? const Color(0xFF2F6FED) : const Color(0xFF14A3A3);
    final accent = _itemAccentColors[index % _itemAccentColors.length];
    return Container(
      margin: const EdgeInsets.only(top: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE9EDF3)),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: accent),
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _editing = draft),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 16,
                        child: Text(
                          '${index + 1}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: domainColor.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          domainLabel,
                          style: TextStyle(
                            fontSize: 10,
                            color: domainColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          draft.nameController.text.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (typeName.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Container(
                          constraints: const BoxConstraints(maxWidth: 80),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF2F4F7),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            typeName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 6),
                      Text(
                        '${draft.imagePaths.length}张',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black45,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE7F7EE),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          '已填 ✓',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF18A058),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 正在编辑的条目：蓝色边框，名称 / 检修作业项 / 现场照片
  Widget _buildEditingItem(int index, _MissingItemDraft draft) {
    final complete = _isItemComplete(draft);
    final accent = complete
        ? _itemAccentColors[index % _itemAccentColors.length]
        : const Color(0xFFC9D2DE);
    return Container(
      key: draft.key,
      margin: const EdgeInsets.only(top: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _wsPrimary, width: 1.2),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: accent),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 8, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 顶部：序号 + 域切换 + 折叠/关闭按钮
                    Row(
                      children: [
                        Text(
                          '${index + 1}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: _domainSwitch(draft)),
                        const SizedBox(width: 6),
                        if (complete)
                          InkWell(
                            onTap: () => setState(() => _editing = null),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(
                                Icons.keyboard_arrow_up,
                                size: 16,
                                color: Colors.black38,
                              ),
                            ),
                          ),
                        InkWell(
                          onTap: () => _removeItem(index),
                          child: const Icon(
                            Icons.close,
                            size: 14,
                            color: Colors.black26,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // 零部件名称 + 作业类型下拉 + 照片
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextField(
                                controller: draft.nameController,
                                focusNode: draft.nameFocus,
                                maxLength: 255,
                                minLines: 1,
                                maxLines: 3,
                                keyboardType: TextInputType.multiline,
                                textInputAction: TextInputAction.done,
                                onChanged: (_) => setState(() {}),
                                onSubmitted: (_) {
                                  draft.nameFocus.unfocus();
                                },
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                                decoration: const InputDecoration(
                                  hintText: '零部件名称（必填）',
                                  hintStyle: TextStyle(
                                    fontSize: 14,
                                    color: Colors.black26,
                                  ),
                                  isDense: true,
                                  border: InputBorder.none,
                                  contentPadding: EdgeInsets.zero,
                                  counterText: '',
                                ),
                              ),
                              _statusChip(draft),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        _typePill(draft),
                        const SizedBox(width: 6),
                        _photoArea(draft),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // 需记录数据项名称：范围域 → 范围数据项；工艺域 → 工艺数据项
                    TextField(
                      controller: draft.dataNameController,
                      style: const TextStyle(fontSize: 13),
                      textInputAction: TextInputAction.done,
                      decoration: _dataFieldDecoration(
                        draft.isScope
                            ? '范围数据项（选填，多个用逗号分隔，如：质量，高度）'
                            : '工艺数据项（选填，多个用逗号分隔，如：速度，电流）',
                      ),
                    ),
                    // 工艺域专用：缺失工艺内容名称
                    if (draft.isCraft) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: draft.craftContentController,
                        style: const TextStyle(fontSize: 13),
                        textInputAction: TextInputAction.done,
                        decoration: _dataFieldDecoration(
                          '缺失工艺内容名称（选填，多个用逗号分隔）',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 工位选择弹窗（支持名称/车间关键字过滤）
class _WorkstationPickerSheet extends StatefulWidget {
  final List<Map<String, dynamic>> workstations;
  final Map<String, dynamic>? current;

  const _WorkstationPickerSheet({
    required this.workstations,
    this.current,
  });

  @override
  State<_WorkstationPickerSheet> createState() =>
      _WorkstationPickerSheetState();
}

class _WorkstationPickerSheetState extends State<_WorkstationPickerSheet> {
  final TextEditingController _keywordController = TextEditingController();
  String _keyword = '';

  @override
  void dispose() {
    _keywordController.dispose();
    super.dispose();
  }

  String get _currentCode => _wsCode(widget.current ?? const {});

  @override
  Widget build(BuildContext context) {
    final keyword = _keyword.trim();
    final list = widget.workstations.where((ws) {
      if (keyword.isEmpty) return true;
      final name = _str(ws['workstationName']);
      final dept = _str(ws['deptName']);
      final location = _wsLocation(ws);
      return name.contains(keyword) ||
          dept.contains(keyword) ||
          location.contains(keyword);
    }).toList();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '选择工位',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _keywordController,
                autofocus: false,
                onChanged: (v) => setState(() => _keyword = v),
                decoration: InputDecoration(
                  hintText: '搜索工位名称 / 车间 / 地点',
                  isDense: true,
                  filled: true,
                  fillColor: const Color(0xFFF5F6F8),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  prefixIcon: const Icon(Icons.search, size: 20),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: list.isEmpty
                  ? const Center(
                      child: Text(
                        '暂无匹配工位',
                        style: TextStyle(color: Colors.grey, fontSize: 13),
                      ),
                    )
                  : ListView.separated(
                      itemCount: list.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, indent: 16, endIndent: 16),
                      itemBuilder: (context, index) {
                        final ws = list[index];
                        final selected = _wsCode(ws) == _currentCode;
                        final dept = _str(ws['deptName']);
                        final location = _wsLocation(ws);
                        return ListTile(
                          title: Text(
                            _str(ws['workstationName']),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            [dept, location]
                                .where((e) => e.isNotEmpty)
                                .join(' · '),
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: selected
                              ? const Icon(Icons.check_circle,
                                  size: 20, color: _wsPrimary)
                              : null,
                          onTap: () => Navigator.pop(context, ws),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 域切换分段控件项
class _DomainSwitchItem {
  final String domain;
  final String label;
  const _DomainSwitchItem({required this.domain, required this.label});
}

/// 结论级别：缺失（红色） / 上游未核对（灰色）
enum _ConclusionLevel { missing, unchecked }

/// 单条核对结论（六类之一或未核对）
class _MissingConclusion {
  final int kind; // 1零部件缺失 2范围缺失 3范围数据项缺失 4工艺缺失 5工艺内容缺失 6工艺数据项缺失 99上游未核对
  final String label;
  final _ConclusionLevel level;
  final String? detail;
  const _MissingConclusion({
    required this.kind,
    required this.label,
    required this.level,
    this.detail,
  });
}

class _MissingItemDraft {
  final TextEditingController nameController = TextEditingController();
  final FocusNode nameFocus = FocusNode();

  /// 需记录数据名称，多个名称用逗号分隔（如：质量，高度）
  final TextEditingController dataNameController = TextEditingController();

  /// 缺失工艺内容名称（仅工艺域），多个用逗号分隔
  final TextEditingController craftContentController = TextEditingController();

  final GlobalKey key = GlobalKey();

  /// 写实域：SCOPE 范围写实（检修作业类型） / CRAFT 工艺写实（工艺作业类型）
  String domain = 'SCOPE';

  /// 范围域的检修作业类型 dictCode
  int? itemType;

  /// 工艺域的工艺类型 code（T_CRAFT_TYPE）
  String? craftTypeCode;

  /// 工艺域的工艺类型名称（显示用）
  String craftTypeName = '';

  final List<String> imagePaths = [];
  bool uploading = false;

  bool get isScope => domain == 'SCOPE';
  bool get isCraft => domain == 'CRAFT';

  void dispose() {
    nameController.dispose();
    nameFocus.dispose();
    dataNameController.dispose();
    craftContentController.dispose();
  }
}

/// 提交前确认页：汇总展示本次要提报的工位作业内容
class _ReportConfirmPage extends StatelessWidget {
  final List<Map<String, dynamic>> rows;

  const _ReportConfirmPage({required this.rows});

  static const List<Color> _accentColors = [
    Color(0xFF2F6FED),
    Color(0xFF14A3A3),
    Color(0xFFF59E0B),
    Color(0xFF8B5CF6),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      appBar: AppBar(
        title: const Text('确认工位作业内容'),
        centerTitle: true,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF1FE),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  '工位作业内容',
                  style: TextStyle(fontSize: 13, color: _wsPrimary),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '共 ${rows.length} 条',
                style: const TextStyle(fontSize: 12, color: Colors.black45),
              ),
            ],
          ),
          for (var i = 0; i < rows.length; i++) _itemBlock(context, i, rows[i]),
          const SizedBox(height: 20),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.black87,
                      side: const BorderSide(color: Color(0xFFD5DCE5)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                    child: const Text('返回修改'),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context, true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _wsPrimary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                    child: const Text(
                      '确认填报',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _itemBlock(
    BuildContext context,
    int index,
    Map<String, dynamic> row,
  ) {
    final partName = _str(row['partName']);
    final domainName = _str(row['domainName']);
    final domain = _str(row['domain']);
    final isScope = domain != 'CRAFT';
    final typeName = _str(
      isScope ? row['itemTypeName'] : row['craftTypeName'],
    );
    final craftContent = _str(row['craftContent']).trim();
    final dataName = _str(row['dataName']).trim();
    final images = (row['images'] is List)
        ? (row['images'] as List)
            .map((e) => _str(e))
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];
    final domainColor =
        isScope ? const Color(0xFF2F6FED) : const Color(0xFF14A3A3);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE9EDF3)),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 4,
              color: _accentColors[index % _accentColors.length],
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 16,
                          child: Text(
                            '${index + 1}',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: domainColor.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            domainName.isEmpty
                                ? (isScope ? '范围写实' : '工艺写实')
                                : domainName,
                            style: TextStyle(
                              fontSize: 10,
                              color: domainColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            partName.isEmpty ? '（未填写零部件）' : partName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          constraints: const BoxConstraints(maxWidth: 100),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF2F4F7),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            typeName.isEmpty ? '未选类型' : typeName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          '照片',
                          style: TextStyle(fontSize: 11, color: Colors.black45),
                        ),
                        const SizedBox(width: 6),
                        if (images.isEmpty)
                          Container(
                            width: 34,
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xFFE9EDF2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              '0张',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.black54,
                              ),
                            ),
                          )
                        else
                          _RemoteThumb(
                            path: images.first,
                            size: 34,
                            isVideo: ZjcCommonUtils.isVideoMedia(
                              downloadUrl: images.first,
                            ),
                            count: images.length,
                            onTap: () => ZjcCommonUtils.previewNetworkImages(
                              context,
                              images,
                            ),
                          ),
                      ],
                    ),
                    if (dataName.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, left: 24),
                        child: Text(
                          '${isScope ? '范围' : '工艺'}数据项：$dataName',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                      ),
                    if (!isScope && craftContent.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, left: 24),
                        child: Text(
                          '缺失工艺内容：$craftContent',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 某工位的缺失台账（提报记录）
class _WorkstationLedgerPage extends StatefulWidget {
  final Map<String, dynamic> workstation;
  final Map<int, String> itemTypeLabels;
  final List<Map<String, dynamic>> jcTypes;
  final List<Map<String, dynamic>> itemTypes;

  const _WorkstationLedgerPage({
    required this.workstation,
    required this.itemTypeLabels,
    required this.jcTypes,
    required this.itemTypes,
  });

  @override
  State<_WorkstationLedgerPage> createState() => _WorkstationLedgerPageState();
}

class _WorkstationLedgerPageState extends State<_WorkstationLedgerPage> {
  final ProductApi _api = ProductApi();
  List<Map<String, dynamic>> _ledgers = const [];
  bool _loading = true;
  String? _error;

  /// 查询条件：机型编码、作业内容（检修作业项）字典编码
  String _filterTypeCode = '';
  int _filterItemType = 0;

  bool get _hasFilter =>
      _filterTypeCode.isNotEmpty || _filterItemType != 0;

  String get _workstationCode => _wsCode(widget.workstation);

  String _typeNameOfCode(String code) {
    for (final e in widget.jcTypes) {
      if (_str(e['code']) == code) return _str(e['name']);
    }
    return '';
  }

  /// 按机型、作业内容过滤后的提报记录
  List<Map<String, dynamic>> get _visibleLedgers {
    final typeName = _typeNameOfCode(_filterTypeCode);
    final itemLabel = widget.itemTypeLabels[_filterItemType] ?? '';
    return _ledgers.where((e) {
      if (_filterTypeCode.isNotEmpty) {
        final code = _str(_pickValue(e, const ['typeCode', 'trainTypeCode'])).trim();
        final name = _str(_pickValue(e, const ['typeName', 'trainTypeName'])).trim();
        final matched = (code.isNotEmpty && code == _filterTypeCode) ||
            (typeName.isNotEmpty && name == typeName);
        if (!matched) return false;
      }
      if (_filterItemType != 0) {
        final matched = _ledgerItems(e).any((item) {
          final type = _toInt(
              _pickValue(item, const ['itemType', 'itemTypeCode', 'type']));
          if (type == _filterItemType) return true;
          final label = _str(
                  _pickValue(item, const ['itemTypeName', 'typeName']))
              .trim();
          return itemLabel.isNotEmpty && label == itemLabel;
        });
        if (!matched) return false;
      }
      return true;
    }).toList();
  }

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
      var list = await _api.getWorkstationMissingLedgers(
        workstationCode: _workstationCode,
      );
      // 线上工位编码字段与本地不一致时，主编码会查不到记录，用备用编码再查一次
      if (list.isEmpty) {
        final alt = _altWsCode(widget.workstation);
        if (alt.isNotEmpty) {
          AppLogger.logger.w(
              '[工位提报记录] 主编码 "$_workstationCode" 无记录，改用备用编码 "$alt" 重查');
          list = await _api.getWorkstationMissingLedgers(
            workstationCode: alt,
          );
        }
      }
      if (!mounted) return;
      AppLogger.logger.i('[工位提报记录] 工位=$_workstationCode 返回记录数=${list.length}');
      setState(() {
        _ledgers = list;
        _loading = false;
      });
    } catch (e) {
      AppLogger.logger.e('[工位提报记录] 加载失败 工位=$_workstationCode 错误=$e');
      if (!mounted) return;
      setState(() {
        _error = '加载失败，请重试';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      appBar: AppBar(title: const Text('提报记录'), centerTitle: true),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            color: Colors.white,
            child: Text(
              _str(widget.workstation['workstationName']),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
          _buildFilterBar(),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  /// 机型 / 作业内容查询条件
  Widget _buildFilterBar() {
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              value: _filterTypeCode,
              isExpanded: true,
              isDense: true,
              style: const TextStyle(fontSize: 13, color: Colors.black87),
              decoration: _filterDecoration(),
              items: [
                const DropdownMenuItem<String>(
                  value: '',
                  child: Text('全部机型', overflow: TextOverflow.ellipsis),
                ),
                ...widget.jcTypes.map(
                  (e) => DropdownMenuItem<String>(
                    value: _str(e['code']),
                    child: Text(_str(e['name']),
                        overflow: TextOverflow.ellipsis),
                  ),
                ),
              ],
              onChanged: (v) =>
                  setState(() => _filterTypeCode = v ?? ''),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<int>(
              value: _filterItemType,
              isExpanded: true,
              isDense: true,
              style: const TextStyle(fontSize: 13, color: Colors.black87),
              decoration: _filterDecoration(),
              items: [
                const DropdownMenuItem<int>(
                  value: 0,
                  child: Text('全部作业内容', overflow: TextOverflow.ellipsis),
                ),
                ...widget.itemTypes
                    .where((e) =>
                        _toInt(e['dictCode']) != null &&
                        _toInt(e['dictCode']) != 0)
                    .map(
                      (e) => DropdownMenuItem<int>(
                        value: _toInt(e['dictCode']),
                        child: Text(_str(e['dictLabel'] ?? e['dictName']),
                            overflow: TextOverflow.ellipsis),
                      ),
                    ),
              ],
              onChanged: (v) => setState(() => _filterItemType = v ?? 0),
            ),
          ),
          if (_hasFilter)
            IconButton(
              tooltip: '重置筛选',
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() {
                _filterTypeCode = '';
                _filterItemType = 0;
              }),
              icon: const Icon(Icons.restart_alt, size: 20),
            ),
        ],
      ),
    );
  }

  InputDecoration _filterDecoration() {
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: const Color(0xFFF5F6F8),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: const TextStyle(color: Colors.black45)),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    final list = _visibleLedgers;
    if (list.isEmpty) {
      return Center(
        child: Text(
          _hasFilter ? '暂无匹配记录' : '暂无提报记录',
          style: const TextStyle(color: Colors.grey, fontSize: 13),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: list.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) =>
            _ledgerCard(list[index], _itemOffset(list, index)),
      ),
    );
  }

  /// 当前记录之前所有记录的作业项数量，用于跨记录连续编号
  int _itemOffset(List<Map<String, dynamic>> list, int index) {
    var offset = 0;
    for (var i = 0; i < index && i < list.length; i++) {
      offset += _ledgerItems(list[i]).length;
    }
    return offset;
  }

  Widget _ledgerCard(Map<String, dynamic> e, int startNo) {
    final statusValue =
        _pickValue(e, const ['ledgerStatus', 'handleStatus', 'status']);
    final handled = _toInt(statusValue) == 1 ||
        _str(_pickValue(e, const ['statusName', 'ledgerStatusName'])) == '已处理';
    final items = _ledgerItems(e);
    final feature = [
      _str(_pickValue(e, const ['typeName', 'trainTypeName', 'typeCode'])),
      _str(_pickValue(e, const ['repairProcName', 'repairProcCode'])),
    ].where((x) => x.isNotEmpty).join(' - ');
    // 台账查询接口实际返回：createdBy = 提报人，createdTime = 提报时间
    final reportUser = _str(_pickValue(e, const [
      'createdBy',
      'reportUserName',
      'reportUser',
      'reportByName',
      'createByName',
    ])).trim();
    // 后端如有独立账号字段再展示；当前台账接口仅返回 createdBy
    final reportAccount = _str(_pickValue(e, const [
      'reportUserAccount',
      'reportAccount',
      'createUserAccount',
      'createByAccount',
      'userAccount',
      'loginName',
      'account',
    ])).trim();
    final uploadTime = _fmtTime(_pickValue(e, const [
      'createdTime',
      'createTime',
      'uploadTime',
      'reportTime',
      'reportDate',
      'createDate',
    ]));
    final remark =
        _str(_pickValue(e, const ['remark', 'remarks', 'reportRemark'])).trim();
    final handleTime =
        _fmtTime(_pickValue(e, const ['handleTime', 'processTime', 'handleDate']));

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: handled
                      ? const Color(0x1F18A058)
                      : const Color(0x1FE8912D),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  handled ? '已处理' : '待处理',
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.3,
                    color: handled
                        ? const Color(0xFF18A058)
                        : const Color(0xFFE8912D),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: uploadTime.isEmpty
                    ? const SizedBox.shrink()
                    : Text(
                        '提报时间：$uploadTime',
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11, color: Colors.black38),
                      ),
              ),
            ],
          ),
          if (reportAccount.isNotEmpty && reportAccount != reportUser)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '写实人账号：$reportAccount',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          if (reportUser.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '提报人：$reportUser',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          if (feature.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '机型/修程：$feature',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          const Divider(height: 14),
          ...List.generate(
              items.length, (i) => _ledgerItem(startNo + i + 1, items[i])),
          if (remark.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '备注：$remark',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          if (handled) ...[
            const Divider(height: 18),
            Text(
              '处理人：${_str(_pickValue(e, const ['handlerName', 'handleUserName', 'processorName']))}'
              '${handleTime.isEmpty ? '' : '  $handleTime'}',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            if (_str(_pickValue(e, const ['handleRemark', 'processRemark']))
                .trim()
                .isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  '处理说明：${_str(_pickValue(e, const ['handleRemark', 'processRemark'])).trim()}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _ledgerItem(int number, Map<String, dynamic> item) {
    final partName =
        _str(_pickValue(item, const ['partName', 'name', 'partContent']))
            .trim();

    // 域：范围 SCOPE / 工艺 CRAFT（明细级权威值）
    final domain =
        _str(_pickValue(item, const ['reportDomain', 'domain'])).trim();
    final isScope = domain.isEmpty || domain == 'SCOPE';
    final domainName = _str(item['reportDomainName']).trim();
    final domainLabel =
        domainName.isNotEmpty ? domainName : (isScope ? '范围' : '工艺');
    final domainColor =
        isScope ? const Color(0xFF2F6FED) : const Color(0xFF14A3A3);

    // 类型名：范围域取作业类型，工艺域取工艺类型
    final itemType =
        _toInt(_pickValue(item, const ['itemType', 'itemTypeCode']));
    final itemTypeName = _str(item['itemTypeName']).trim();
    final craftTypeCode =
        _str(_pickValue(item, const ['craftTypeCode', 'craftType'])).trim();
    final craftTypeName = _str(item['craftTypeName']).trim();
    final typeLabel = isScope
        ? (itemTypeName.isNotEmpty
            ? itemTypeName
            : (itemType == null
                ? ''
                : (widget.itemTypeLabels[itemType] ?? '')))
        : (craftTypeName.isNotEmpty ? craftTypeName : craftTypeCode);

    // 提报类型（服务端推导）：1 零部件缺失 / 2 作业类型缺失 / 3 工艺内容缺失 / 4 工艺数据缺失
    final missingTypeLabel = switch (_toInt(item['missingType'])) {
      1 => '零部件缺失',
      2 => '作业类型缺失',
      3 => '工艺内容缺失',
      4 => '工艺数据缺失',
      _ => '',
    };

    // 工艺内容（提报值 / 后台核对未命中）、工艺数据项（后台核对未命中）
    final craftContents =
        _nameList(item, const ['craftContentNameList', 'craftContentNames']);
    final craftMissContents =
        _nameList(item, const ['craftMissContentNames']);
    final craftMissDataItems =
        _nameList(item, const ['craftMissDataItemNames']);

    final images = _mediaList(_pickValue(item, const [
      'imageUrlList',
      'imageList',
      'images',
      'fileList',
      'urlList',
      'mediaList',
    ]));
    final dataNames = _dataItemNames(item);

    // 六类核对结论（checkSummary / resultList）
    final conclusions = _parseLedgerConclusions(item);
    final summaryText = _str(item['checkSummary']).trim();
    final checked =
        (_toInt(item['checkStatus']) ?? 0) == 1 || summaryText.isNotEmpty;

    // configured 三态：true 已存在 / false 缺失 / null 无法核对
    final configured = _pickValue(
        item, const ['configured', 'isConfigured', 'configExist']);
    final configuredText = _str(configured).trim().toLowerCase();
    final isConfigured = configured == true ||
        configured == 1 ||
        configuredText == 'true' ||
        configuredText == '1';
    final isMissing = configured == false ||
        configured == 0 ||
        configuredText == 'false' ||
        configuredText == '0';

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: domainColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      domainLabel,
                      style: TextStyle(
                        fontSize: 10,
                        height: 1.3,
                        color: domainColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                TextSpan(
                  text:
                      '$number. ${partName.isEmpty ? '（未填写零部件）' : partName}',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w500),
                ),
                if (typeLabel.isNotEmpty)
                  TextSpan(
                    text: '  $typeLabel',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF1F2329)),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          // 提报类型（现场写实结论：零部件缺失 / 作业类型缺失 / 工艺内容缺失 / 工艺数据缺失）
          if (missingTypeLabel.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '提报类型：$missingTypeLabel',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          // 六类后台核对结论
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (conclusions.isNotEmpty)
                  ...conclusions.map((c) => _conclusionChip(c))
                else if (!checked)
                  _plainChip(
                    '待后台核对',
                    const Color(0xFFF2F4F7),
                    const Color(0xFF8F959E),
                  )
                else
                  _plainChip(
                    '无缺失',
                    const Color(0xFFE7F7EE),
                    const Color(0xFF18A058),
                  ),
                if (isMissing)
                  _plainChip(
                    '工位配置中不存在',
                    const Color(0x1FE34D59),
                    const Color(0xFFE34D59),
                  )
                else if (isConfigured)
                  _plainChip(
                    '工位配置中已存在',
                    const Color(0xFFF2F4F7),
                    const Color(0xFF8F959E),
                  ),
              ],
            ),
          ),
          if (!isScope && craftContents.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '缺失工艺内容：${craftContents.join('、')}',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          if (dataNames.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '${isScope ? '范围' : '工艺'}数据项：${dataNames.join('、')}',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          if (!isScope && craftMissContents.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '核对未命中工艺内容：${craftMissContents.join('、')}',
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFFE34D59),
                ),
              ),
            ),
          if (!isScope && craftMissDataItems.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '核对未命中工艺数据：${craftMissDataItems.join('、')}',
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFFE34D59),
                ),
              ),
            ),
          if (images.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: images
                    .map(
                      (p) => _RemoteThumb(
                        path: p,
                        isVideo: ZjcCommonUtils.isVideoMedia(downloadUrl: p),
                        size: 56,
                      ),
                    )
                    .toList(),
              ),
            ),
        ],
      ),
    );
  }

  /// 从后端返回的 resultList / checkSummary 解析六类结论（零部件/范围/范围数据项/工艺/工艺内容/工艺数据项缺失）
  static List<_MissingConclusion> _parseLedgerConclusions(Map<String, dynamic> item) {
    final out = <_MissingConclusion>[];
    final seen = <int>{};

    // 先拿 checkSummary（手持机接口返回的结论摘要文本，如"作业范围缺失"）
    final summaryRaw = item['checkSummary'];
    final summaryText = summaryRaw is String ? summaryRaw.trim() : '';

    // 再拿 resultList（明细列表，每条含 reasonCode / checkDimension / missingStatus）
    final resultList =
        item['resultList'] ?? item['results'] ?? item['checkResultList'];
    List? list;
    if (resultList is List) list = resultList;

    final domain =
        _str(_pickValue(item, const ['reportDomain', 'domain'])).trim();
    final isCraft = domain == 'CRAFT';

    void emit({
      required int kind,
      required String label,
      _ConclusionLevel level = _ConclusionLevel.missing,
      String? detail,
    }) {
      if (!seen.add(kind)) return;
      out.add(_MissingConclusion(
        kind: kind,
        label: label,
        level: level,
        detail: detail,
      ));
    }

    // 结论摘要文本 → 六类结论
    void emitByToken(String token) {
      final t = token.trim();
      if (t.isEmpty || t.contains('无缺失')) return;
      if (t.contains('零部件')) {
        emit(kind: 1, label: '零部件缺失');
      } else if (t.contains('工艺内容')) {
        emit(kind: 5, label: '工艺内容缺失');
      } else if (t.contains('数据')) {
        if (isCraft) {
          emit(kind: 6, label: '工艺数据项缺失');
        } else {
          emit(kind: 3, label: '范围数据项缺失');
        }
      } else if (t.contains('工艺')) {
        emit(kind: 4, label: '工艺缺失');
      } else if (t.contains('范围') || t.contains('作业项')) {
        // 后端 ITEM_MISSING（缺作业项）归并到范围缺失
        emit(kind: 2, label: '范围缺失');
      }
    }

    // ---- checkSummary 文本优先 ----
    if (summaryText.isNotEmpty) {
      final text = summaryText.replaceAll('，', '、').replaceAll(',', '、');
      for (final token in text.split('、')) {
        emitByToken(token);
      }
    }

    // ---- 工艺核对未命中名单补充 ----
    if (isCraft) {
      if (_nameList(item, const ['craftMissContentNames']).isNotEmpty) {
        emit(kind: 5, label: '工艺内容缺失');
      }
      if (_nameList(item, const ['craftMissDataItemNames']).isNotEmpty) {
        emit(kind: 6, label: '工艺数据项缺失');
      }
    }

    // ---- resultList 兜底 ----
    if (list != null && list.isNotEmpty) {
      for (final raw in list) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        // 只取判缺失的维度；上游缺失不重复展示
        if (_toInt(_pickValue(m, const ['missingStatus'])) != 1) continue;
        final configured = _boolOf(m, 'configured', 'configExist');
        if (configured) continue; // 已命中的维度不算缺失

        final reasonCode =
            _str(_pickValue(m, const ['reasonCode', 'reason', 'code'])).trim();
        final checkDim = _toInt(_pickValue(
            m, const ['checkDimension', 'dimension', 'dim'])) ?? 0;
        final missingType = _toInt(_pickValue(
            m, const ['missingType', 'subType', 'type'])) ?? 0;
        final rowDomain =
            _str(_pickValue(m, const ['reportDomain', 'domain'])).trim();
        final rowIsCraft = rowDomain == 'CRAFT' || isCraft;
        final detail =
            _str(_pickValue(m, const ['description', 'detail', 'msg'])).trim();

        // 优先 reasonCode
        switch (reasonCode) {
          case 'PART_MISSING':
            emit(kind: 1, label: '零部件缺失', level: _ConclusionLevel.missing, detail: detail);
            continue;
          case 'SCOPE_MISSING':
          case 'ITEM_MISSING':
            emit(kind: 2, label: '范围缺失', level: _ConclusionLevel.missing, detail: detail);
            continue;
          case 'CRAFT_CATALOG_MISSING':
          case 'CRAFT_TYPE_MISSING':
            emit(kind: 4, label: '工艺缺失', level: _ConclusionLevel.missing, detail: detail);
            continue;
          case 'CRAFT_CONTENT_MISSING':
            emit(kind: 5, label: '工艺内容缺失', level: _ConclusionLevel.missing, detail: detail);
            continue;
          case 'UPSTREAM_MISSING':
            emit(kind: 99, label: '上游未核对', level: _ConclusionLevel.unchecked, detail: detail);
            continue;
          case 'DATA_ITEM_MISSING':
            // DATA_ITEM_MISSING 按域区分：工艺域→工艺数据项，范围域→范围数据项
            if (missingType == 4 || rowIsCraft) {
              emit(kind: 6, label: '工艺数据项缺失', level: _ConclusionLevel.missing, detail: detail);
            } else {
              emit(kind: 3, label: '范围数据项缺失', level: _ConclusionLevel.missing, detail: detail);
            }
            continue;
        }

        // 再按 checkDimension + missingType 兜底
        switch (checkDim) {
          case 1:
            emit(kind: 1, label: '零部件缺失', level: _ConclusionLevel.missing, detail: detail);
            break;
          case 2:
            emit(kind: 2, label: '范围缺失', level: _ConclusionLevel.missing, detail: detail);
            break;
          case 4:
            if (rowIsCraft && missingType == 3) {
              emit(kind: 5, label: '工艺内容缺失', level: _ConclusionLevel.missing, detail: detail);
            } else if (rowIsCraft && missingType == 4) {
              emit(kind: 6, label: '工艺数据项缺失', level: _ConclusionLevel.missing, detail: detail);
            } else {
              emit(kind: 4, label: '工艺缺失', level: _ConclusionLevel.missing, detail: detail);
            }
            break;
          case 5:
            if (missingType == 4 || rowIsCraft) {
              emit(kind: 6, label: '工艺数据项缺失', level: _ConclusionLevel.missing, detail: detail);
            } else {
              emit(kind: 3, label: '范围数据项缺失', level: _ConclusionLevel.missing, detail: detail);
            }
            break;
        }
      }
    }

    // 固定顺序：零部件 → 范围 → 范围数据项 → 工艺 → 工艺内容 → 工艺数据项
    out.sort((a, b) => a.kind.compareTo(b.kind));
    return out;
  }

  /// 普通结论徽标
  Widget _plainChip(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, height: 1.3, color: fg),
      ),
    );
  }

  /// 结论徽标（缺失红色、未核对灰色）
  Widget _conclusionChip(_MissingConclusion c) {
    final bg = c.level == _ConclusionLevel.missing
        ? const Color(0x1FE34D59)
        : const Color(0xFFF2F4F7);
    final fg = c.level == _ConclusionLevel.missing
        ? const Color(0xFFE34D59)
        : const Color(0xFF8F959E);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        c.label,
        style: TextStyle(fontSize: 11, height: 1.3, color: fg),
      ),
    );
  }

  static bool _boolOf(Map<String, dynamic> m, String key, [String? codeKey]) {
    final v = m[key];
    if (v == true || v == 1) return true;
    if (v is String && v.toLowerCase() == 'true') return true;
    if (codeKey != null && (m['reasonCode'] == codeKey || m['code'] == codeKey))
      return true;
    return false;
  }
}

/// 远程图片/视频缩略图
class _RemoteThumb extends StatefulWidget {
  final String path;
  final bool isVideo;
  final double size;

  /// 非空时在缩略图右上角显示删除按钮
  final VoidCallback? onRemove;

  /// 点击回调；为空时按单张预览
  final VoidCallback? onTap;

  /// 大于 1 时在右下角显示数量角标
  final int count;

  const _RemoteThumb({
    required this.path,
    this.isVideo = false,
    this.size = 64,
    this.onRemove,
    this.onTap,
    this.count = 1,
  });

  @override
  State<_RemoteThumb> createState() => _RemoteThumbState();
}

class _RemoteThumbState extends State<_RemoteThumb> {
  late final Future<Uint8List?> _future =
      ZjcCommonUtils.loadImageBytes(widget.path);

  @override
  Widget build(BuildContext context) {
    final thumb = GestureDetector(
      onTap: widget.onTap ??
          () => ZjcCommonUtils.previewNetworkMedia(
                context,
                widget.path,
                isVideo: widget.isVideo,
              ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.isVideo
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
              if (widget.count > 1)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 1,
                    ),
                    decoration: const BoxDecoration(
                      color: Color(0x99000000),
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(4),
                        bottomRight: Radius.circular(6),
                      ),
                    ),
                    child: Text(
                      '${widget.count}',
                      style: const TextStyle(
                        fontSize: 9,
                        height: 1.1,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (widget.onRemove == null) return thumb;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          thumb,
          Positioned(
            right: -4,
            top: -4,
            child: GestureDetector(
              onTap: widget.onRemove,
              child: Container(
                width: 18,
                height: 18,
                decoration: const BoxDecoration(
                  color: Color(0xCC000000),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close, size: 13, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
