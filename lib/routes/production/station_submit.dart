import 'package:intl/intl.dart';
import '../../index.dart';

/// 工位提报页面
/// 说明：后端暂未提供工位提报接口，当前版本提报后先保存在本机
class StationSubmitPage extends StatefulWidget {
  const StationSubmitPage({super.key});

  @override
  State<StationSubmitPage> createState() => _StationSubmitPageState();
}

/// 单条工位作业项
class _WorkItem {
  _WorkItem() : nameController = TextEditingController();

  final TextEditingController nameController;
  String? workType;
  final List<String> images = [];

  void dispose() {
    nameController.dispose();
  }
}

class _StationSubmitPageState extends State<StationSubmitPage> {
  var logger = AppLogger.logger;

  static const String _recordKey = 'station_submit_records';
  static const List<String> _workTypes = ['拆卸', '安装', '检修', '更换'];

  final TextEditingController _workshopController = TextEditingController();
  final TextEditingController _stationNameController = TextEditingController();
  final TextEditingController _baseController = TextEditingController();
  final TextEditingController _coordinateController = TextEditingController();

  final List<_WorkItem> _items = [];

  // 机型、修程选项（code -> name）
  List<Map<String, String>> _jcTypes = [];
  List<Map<String, String>> _repairProcs = [];
  String? _jcTypeCode;
  String? _repairProcCode;
  bool _loadingOptions = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    // 用当前登录人的部门做车间默认值，可修改
    final user = Global.profile.permissions?.user;
    _workshopController.text = user?.dept?.deptName ?? '';
    _items.add(_WorkItem());
    _loadOptions();
  }

  @override
  void dispose() {
    _workshopController.dispose();
    _stationNameController.dispose();
    _baseController.dispose();
    _coordinateController.dispose();
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  /// 加载机型、修程下拉数据
  Future<void> _loadOptions() async {
    try {
      await Global.ensureRepairProcInfoLoaded();
      final jcType = await ProductApi()
          .getJcType(queryParametrs: {'pageNum': 0, 'pageSize': 0});
      final types = (jcType.rows ?? [])
          .map((e) => {'code': e.code ?? '', 'name': e.name ?? ''})
          .where((e) => e['name']!.isNotEmpty)
          .toList();
      final procs = Global.repairProcInfo
          .map((e) => {
                'code': (e['code'] ?? '').toString(),
                'name': (e['name'] ?? e['repairProcName'] ?? '').toString(),
              })
          .where((e) => e['name']!.isNotEmpty)
          .toList();
      if (!mounted) return;
      setState(() {
        _jcTypes = types;
        _repairProcs = procs;
        _loadingOptions = false;
      });
      logger.i('[工位提报] 机型数=${_jcTypes.length} 修程数=${_repairProcs.length}');
    } catch (e, stack) {
      logger.e('[工位提报] 加载机型/修程失败: $e', e, stack);
      if (mounted) setState(() => _loadingOptions = false);
    }
  }

  void _addItem() {
    setState(() {
      _items.add(_WorkItem());
    });
  }

  void _removeItem(int index) {
    if (_items.length <= 1) {
      SmartDialog.showToast('至少保留一条作业项');
      return;
    }
    setState(() {
      _items.removeAt(index).dispose();
    });
  }

  /// 选择图片：拍照 / 相册
  Future<void> _pickImage(_WorkItem item) async {
    if (item.images.length >= 6) {
      SmartDialog.showToast('每条作业项最多 6 张图片');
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
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        imageQuality: 70,
        maxWidth: 1920,
      );
      if (picked == null) return;
      setState(() {
        item.images.add(picked.path);
      });
    } catch (e) {
      logger.e('[工位提报] 选择图片失败: $e');
      SmartDialog.showToast('选择图片失败');
    }
  }

  /// 校验表单，返回错误提示；通过返回 null
  String? _validate() {
    if (_workshopController.text.trim().isEmpty) return '请填写车间';
    if (_stationNameController.text.trim().isEmpty) return '请填写工位名称';
    if (_baseController.text.trim().isEmpty) return '请填写底座';
    if (_coordinateController.text.trim().isEmpty) return '请填写地面坐标';
    if (_jcTypeCode == null || _jcTypeCode!.isEmpty) return '请选择机型';
    if (_repairProcCode == null || _repairProcCode!.isEmpty) return '请选择修程';
    for (var i = 0; i < _items.length; i++) {
      final item = _items[i];
      if (item.nameController.text.trim().isEmpty) {
        return '请填写第 ${i + 1} 条作业项的零部件名称';
      }
      if (item.workType == null || item.workType!.isEmpty) {
        return '请选择第 ${i + 1} 条作业项的作业类型';
      }
    }
    return null;
  }

  String _nameOf(List<Map<String, String>> options, String? code) {
    for (final option in options) {
      if (option['code'] == code) return option['name'] ?? '';
    }
    return '';
  }

  Future<void> _submit() async {
    final error = _validate();
    if (error != null) {
      SmartDialog.showToast(error);
      return;
    }
    setState(() => _submitting = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final records = _readRecords(prefs);
      final user = Global.profile.permissions?.user;
      records.add({
        'id': DateTime.now().millisecondsSinceEpoch.toString(),
        'createTime': DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
        'reporter': user?.nickName ?? user?.userName ?? '',
        'workshop': _workshopController.text.trim(),
        'stationName': _stationNameController.text.trim(),
        'base': _baseController.text.trim(),
        'coordinate': _coordinateController.text.trim(),
        'jcTypeCode': _jcTypeCode,
        'jcTypeName': _nameOf(_jcTypes, _jcTypeCode),
        'repairProcCode': _repairProcCode,
        'repairProcName': _nameOf(_repairProcs, _repairProcCode),
        'items': _items
            .map((item) => {
                  'name': item.nameController.text.trim(),
                  'workType': item.workType ?? '',
                  'images': item.images,
                })
            .toList(),
      });
      await prefs.setString(_recordKey, jsonEncode(records));
      logger.i('[工位提报] 提报成功，工位=${_stationNameController.text.trim()} '
          '机型=${_nameOf(_jcTypes, _jcTypeCode)} '
          '修程=${_nameOf(_repairProcs, _repairProcCode)} '
          '作业项数=${_items.length}');
      if (!mounted) return;
      SmartDialog.showToast('提报成功');
      Navigator.pop(context);
    } catch (e, stack) {
      logger.e('[工位提报] 提报失败: $e', e, stack);
      SmartDialog.showToast('提报失败');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  List<dynamic> _readRecords(SharedPreferences prefs) {
    final raw = prefs.getString(_recordKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded : [];
    } catch (_) {
      return [];
    }
  }

  /// 查看本机提报记录
  Future<void> _showRecords() async {
    final prefs = await SharedPreferences.getInstance();
    final records = _readRecords(prefs);
    if (!mounted) return;
    if (records.isEmpty) {
      SmartDialog.showToast('暂无提报记录');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('提报记录（${records.length}）'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: records.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, index) {
              final record =
                  records[index] is Map ? records[index] as Map : const {};
              final items = record['items'] is List ? record['items'] as List : [];
              return ListTile(
                dense: true,
                leading: const Icon(Icons.assignment_outlined),
                title: Text(
                  '${record['workshop'] ?? ''} · ${record['stationName'] ?? ''}',
                ),
                subtitle: Text(
                  '${record['createTime'] ?? ''}  '
                  '${record['jcTypeName'] ?? ''} / ${record['repairProcName'] ?? ''}\n'
                  '作业项 ${items.length} 条  提报人 ${record['reporter'] ?? ''}',
                ),
                isThreeLine: true,
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('工位提报'),
        actions: [
          IconButton(
            tooltip: '提报记录',
            onPressed: _showRecords,
            icon: const Icon(Icons.history),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loadingOptions) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildBaseInfoCard(),
                  const SizedBox(height: 12),
                  _buildWorkItemCard(),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  onPressed: _submitting ? null : _submit,
                  child: Text(_submitting ? '提报中...' : '提报'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 工位基本信息
  Widget _buildBaseInfoCard() {
    return _card(
      title: '工位信息',
      child: Column(
        children: [
          _twoColumn(
            _input(_workshopController, '车间', required: true),
            _input(_stationNameController, '工位名称', required: true),
          ),
          const SizedBox(height: 10),
          _twoColumn(
            _input(_baseController, '底座', required: true),
            _input(_coordinateController, '地面坐标', required: true),
          ),
          const SizedBox(height: 10),
          _twoColumn(
            _dropdown(
              label: '机型',
              value: _jcTypeCode,
              options: _jcTypes,
              required: true,
              onChanged: (value) => setState(() => _jcTypeCode = value),
            ),
            _dropdown(
              label: '修程',
              value: _repairProcCode,
              options: _repairProcs,
              required: true,
              onChanged: (value) => setState(() => _repairProcCode = value),
            ),
          ),
        ],
      ),
    );
  }

  /// 作业内容
  Widget _buildWorkItemCard() {
    return _card(
      title: '作业内容',
      trailing: TextButton.icon(
        onPressed: _addItem,
        icon: const Icon(Icons.add, size: 18),
        label: const Text('添加作业项'),
      ),
      child: Column(
        children: [
          for (var i = 0; i < _items.length; i++)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
              child: _buildWorkItem(i),
            ),
        ],
      ),
    );
  }

  Widget _buildWorkItem(int index) {
    final item = _items[index];
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '作业项 ${index + 1}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              InkWell(
                onTap: () => _removeItem(index),
                child: const Icon(Icons.delete_outline,
                    size: 20, color: Colors.red),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _input(item.nameController, '零部件名称', required: true),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: item.workType,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: '作业类型 *',
              isDense: true,
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            ),
            items: _workTypes
                .map((type) => DropdownMenuItem<String>(
                      value: type,
                      child: Text(type),
                    ))
                .toList(),
            onChanged: (value) {
              setState(() => item.workType = value);
            },
          ),
          const SizedBox(height: 10),
          _buildImageArea(item),
        ],
      ),
    );
  }

  Widget _buildImageArea(_WorkItem item) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < item.images.length; i++)
          Stack(
            clipBehavior: Clip.none,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.file(
                  File(item.images[i]),
                  width: 64,
                  height: 64,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    width: 64,
                    height: 64,
                    color: const Color(0xFFEEF2F7),
                    child: const Icon(Icons.broken_image, size: 20),
                  ),
                ),
              ),
              Positioned(
                right: -6,
                top: -6,
                child: InkWell(
                  onTap: () => setState(() => item.images.removeAt(i)),
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child:
                        const Icon(Icons.close, size: 12, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        InkWell(
          onTap: () => _pickImage(item),
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2F7),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_a_photo_outlined, size: 20),
                SizedBox(height: 2),
                Text('图片', style: TextStyle(fontSize: 11)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _card({
    required String title,
    required Widget child,
    Widget? trailing,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
              color: Color(0x11000000), blurRadius: 4, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _twoColumn(Widget left, Widget right) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 10),
        Expanded(child: right),
      ],
    );
  }

  Widget _dropdown({
    required String label,
    required String? value,
    required List<Map<String, String>> options,
    required ValueChanged<String?> onChanged,
    bool required = false,
  }) {
    return DropdownButtonFormField<String>(
      value: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        isDense: true,
        border: const OutlineInputBorder(),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      ),
      items: options
          .map((option) => DropdownMenuItem<String>(
                value: option['code'],
                child: Text(
                  option['name'] ?? '',
                  overflow: TextOverflow.ellipsis,
                ),
              ))
          .toList(),
      onChanged: onChanged,
    );
  }

  Widget _input(
    TextEditingController controller,
    String label, {
    bool required = false,
  }) {
    return TextField(
      controller: controller,
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        isDense: true,
        border: const OutlineInputBorder(),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      ),
    );
  }
}
