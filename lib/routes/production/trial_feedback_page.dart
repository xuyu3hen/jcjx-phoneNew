import 'dart:typed_data';

import 'package:camera/camera.dart' show ResolutionPreset;

import '../../index.dart';

const Color _fbPrimary = Color(0xFF2F6FED);
const Color _fbBg = Color(0xFFF5F6F8);

String _fbStr(dynamic v) => v == null ? '' : v.toString().trim();

String _fbStatusText(dynamic status) {
  switch (int.tryParse('$status')) {
    case 0:
      return '待评审';
    case 1:
      return '待完成';
    case 2:
      return '已完成';
    default:
      return '未知';
  }
}

Color _fbStatusColor(dynamic status) {
  switch (int.tryParse('$status')) {
    case 0:
      return const Color(0xFFF59E0B);
    case 1:
      return const Color(0xFF2563EB);
    case 2:
      return const Color(0xFF10B981);
    default:
      return const Color(0xFF94A3B8);
  }
}

// ============================================================================
// 主页面：提报表单（右上角小按钮进入全部反馈）
// ============================================================================
class TrialFeedbackPage extends StatefulWidget {
  const TrialFeedbackPage({super.key});

  @override
  State<TrialFeedbackPage> createState() => _TrialFeedbackPageState();
}

class _TrialFeedbackPageState extends State<TrialFeedbackPage> {
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _planCtrl = TextEditingController();
  final TextEditingController _contactCtrl = TextEditingController();
  final TextEditingController _infoCtrl = TextEditingController();
  final List<XFile> _images = [];

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // 输入变化时刷新各条目的完成状态与提交按钮
    for (final c in [_descCtrl, _planCtrl, _contactCtrl, _infoCtrl]) {
      c.addListener(_onFieldChanged);
    }
  }

  void _onFieldChanged() {
    if (!mounted) return;
    setState(() {});
  }

  bool _stepFilled(int index) {
    switch (index) {
      case 0:
        return _descCtrl.text.trim().isNotEmpty;
      case 1:
        return _planCtrl.text.trim().isNotEmpty;
      case 2:
        return _contactCtrl.text.trim().isNotEmpty;
      case 3:
        return _infoCtrl.text.trim().isNotEmpty;
      case 4:
        return _images.isNotEmpty;
      default:
        return true;
    }
  }

  bool get _allFilled => _stepFilled(0) &&
      _stepFilled(1) &&
      _stepFilled(2) &&
      _stepFilled(3) &&
      _stepFilled(4);

  /// 条目填写完成后的对勾标记
  Widget _doneMark(int index) {
    if (!_stepFilled(index)) return const SizedBox.shrink();
    return const Icon(Icons.check_circle, size: 16, color: Color(0xFF10B981));
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    _planCtrl.dispose();
    _contactCtrl.dispose();
    _infoCtrl.dispose();
    super.dispose();
  }

  Future<void> _takePhoto() async {
    if (_images.length >= 9) {
      showToast('最多上传 9 张照片');
      return;
    }
    // 与其他作业页保持一致：只允许现场拍照，采集端压缩
    final result = await ZjcCommonUtils.openWechatCamera(
      context,
      resolutionPreset: ResolutionPreset.high,
      compressImageMaxSide: 1280,
      compressImageQuality: 75,
      enableRecording: false,
    );
    if (result == null || !mounted) return;
    final XFile picked = result['file'];
    setState(() => _images.add(picked));
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_allFilled) {
      showToast('请完成所有必填项');
      return;
    }
    setState(() => _saving = true);
    try {
      final payload = <String, dynamic>{
        'problemDescription': _descCtrl.text.trim(),
        'proposedPlan': _planCtrl.text.trim(),
        'contact': _contactCtrl.text.trim(),
        'contactInformation': _infoCtrl.text.trim(),
      };
      final result = await ProductApi().saveTrialOpinion(payload);
      if (!mounted) return;
      if (result['ok'] != true) {
        final msg = _fbStr(result['message']);
        showToast(msg.isNotEmpty ? msg : '提报失败');
        return;
      }
      final data = result['data'];
      final code = data is Map ? _fbStr(data['code']) : '';
      var uploadOk = true;
      if (_images.isNotEmpty && code.isNotEmpty) {
        uploadOk = await ProductApi().uploadTrialOpinionFiles(
          fileCode: code,
          files: _images.map((e) => File(e.path)).toList(),
        );
      }
      if (!mounted) return;
      // 主页面保持停留，清空表单方便继续提报下一条
      _descCtrl.clear();
      _planCtrl.clear();
      _contactCtrl.clear();
      _infoCtrl.clear();
      setState(() {
        _images.clear();
      });
      FocusScope.of(context).unfocus();
      showToast(uploadOk ? '提报成功' : '提报成功，部分图片上传失败');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openList() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const _TrialFeedbackListPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _fbBg,
      appBar: AppBar(
        title: const Text('试用反馈'),
        centerTitle: true,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextButton.icon(
              onPressed: _openList,
              icon: const Icon(Icons.list_alt, size: 16),
              label: const Text('查看全部',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              style: TextButton.styleFrom(
                foregroundColor: _fbPrimary,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: [
          _sectionCard(
            title: '问题描述',
            isRequired: true,
            icon: Icons.edit_note,
            trailing: _doneMark(0),
            child: _input(
              controller: _descCtrl,
              maxLines: 5,
              maxLength: 1000,
            ),
          ),
          const SizedBox(height: 10),
          _sectionCard(
            title: '建议方案',
            isRequired: true,
            icon: Icons.lightbulb_outline,
            trailing: _doneMark(1),
            child: _input(
              controller: _planCtrl,
              maxLines: 4,
              maxLength: 1300,
            ),
          ),
          const SizedBox(height: 10),
          _sectionCard(
            title: '联系人',
            isRequired: true,
            icon: Icons.person_outline,
            trailing: _doneMark(2),
            child: _input(
              controller: _contactCtrl,
              maxLines: 1,
              maxLength: 50,
            ),
          ),
          const SizedBox(height: 10),
          _sectionCard(
            title: '联系方式',
            isRequired: true,
            icon: Icons.phone_outlined,
            trailing: _doneMark(3),
            child: _input(
              controller: _infoCtrl,
              maxLines: 1,
              maxLength: 50,
            ),
          ),
          const SizedBox(height: 10),
          _sectionCard(
            title: '现场照片',
            isRequired: true,
            icon: Icons.photo_camera_outlined,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${_images.length}/9',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                ),
                if (_stepFilled(4)) ...[
                  const SizedBox(width: 6),
                  const Icon(Icons.check_circle,
                      size: 16, color: Color(0xFF10B981)),
                ],
              ],
            ),
            child: _buildImagePicker(),
          ),
          if (_allFilled)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                '已填写完整，可提交反馈',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Color(0xFF10B981)),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
          ),
          child: SizedBox(
            height: 48,
            child: ElevatedButton(
              onPressed: (_allFilled && !_saving) ? _submit : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: _fbPrimary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: _fbPrimary.withOpacity(0.5),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : const Text('提交反馈',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildImagePicker() {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        ..._images.asMap().entries.map((entry) {
          return Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(
                  File(entry.value.path),
                  width: 78,
                  height: 78,
                  fit: BoxFit.cover,
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                child: GestureDetector(
                  onTap: () => setState(() => _images.removeAt(entry.key)),
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.only(
                        bottomLeft: Radius.circular(8),
                        topRight: Radius.circular(8),
                      ),
                    ),
                    child:
                        const Icon(Icons.close, size: 12, color: Colors.white),
                  ),
                ),
              ),
            ],
          );
        }),
        if (_images.length < 9)
          GestureDetector(
            onTap: _takePhoto,
            child: Container(
              width: 78,
              height: 78,
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.photo_camera_outlined,
                      size: 22, color: Color(0xFF94A3B8)),
                  SizedBox(height: 4),
                  Text('拍照',
                      style:
                          TextStyle(fontSize: 10, color: Color(0xFF94A3B8))),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _input({
    required TextEditingController controller,
    required int maxLines,
    required int maxLength,
  }) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      maxLength: maxLength,
      style: const TextStyle(fontSize: 14, height: 1.4),
      decoration: InputDecoration(
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        counterStyle: const TextStyle(fontSize: 11, color: Color(0xFFB6C2D2)),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: _fbPrimary, width: 1),
        ),
      ),
    );
  }
}

// ============================================================================
// 全部反馈列表
// ============================================================================
class _TrialFeedbackListPage extends StatefulWidget {
  const _TrialFeedbackListPage();

  @override
  State<_TrialFeedbackListPage> createState() => _TrialFeedbackListPageState();
}

class _TrialFeedbackListPageState extends State<_TrialFeedbackListPage> {
  final TextEditingController _searchCtrl = TextEditingController();

  List<Map<String, dynamic>> _rows = const [];
  int? _statusFilter;
  bool _mine = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final page = await ProductApi().getTrialOpinionList(
      status: _statusFilter,
      mine: _mine,
      keyword: _searchCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      final rows = page?['rows'];
      _rows = rows is List
          ? rows
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : const [];
      _loading = false;
    });
  }

  void _setStatus(int? status) {
    if (_statusFilter == status) return;
    setState(() => _statusFilter = status);
    _load();
  }

  Future<void> _openDetail(Map<String, dynamic> row) async {
    final code = _fbStr(row['code']);
    if (code.isEmpty) {
      showToast('该记录缺少主键，无法查看详情');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _TrialFeedbackDetailPage(code: code, initial: row),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _fbBg,
      appBar: AppBar(
        title: const Text('全部反馈'),
        centerTitle: true,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: Column(
        children: [
          _buildFilterBar(),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Column(
        children: [
          TextField(
            controller: _searchCtrl,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _load(),
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              hintText: '搜索问题描述 / 建议方案 / 原因 / 解决方案',
              hintStyle:
                  const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
              prefixIcon:
                  const Icon(Icons.search, size: 18, color: Color(0xFF94A3B8)),
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close,
                          size: 16, color: Color(0xFF94A3B8)),
                      onPressed: () {
                        _searchCtrl.clear();
                        _load();
                      },
                    ),
              filled: true,
              fillColor: const Color(0xFFF1F5F9),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _chip('全部', _statusFilter == null, () => _setStatus(null)),
                  _chip('待评审', _statusFilter == 0, () => _setStatus(0)),
                  _chip('待完成', _statusFilter == 1, () => _setStatus(1)),
                  _chip('已完成', _statusFilter == 2, () => _setStatus(2)),
                  _chip('我的提报', _mine, () {
                    setState(() => _mine = !_mine);
                    _load();
                  }),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String text, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? _fbPrimary.withOpacity(0.1)
                : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? _fbPrimary : const Color(0xFFE2E8F0),
            ),
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? _fbPrimary : const Color(0xFF475569),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _rows.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_rows.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inbox_outlined, size: 56, color: Colors.grey[400]),
            const SizedBox(height: 12),
            Text('暂无试用反馈数据',
                style: TextStyle(fontSize: 15, color: Colors.grey[600])),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        itemCount: _rows.length,
        itemBuilder: (context, index) => _buildCard(_rows[index]),
      ),
    );
  }

  Widget _buildCard(Map<String, dynamic> row) {
    final desc = _fbStr(row['problemDescription']);
    final plan = _fbStr(row['proposedPlan']);
    final category = _fbStr(row['responsibilityCategory']);
    final creator = _fbStr(row['createdBy']);
    final createdTime = _fbStr(row['createdTime']);
    final status = row['status'];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openDetail(row),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    desc.isEmpty ? '（无问题描述）' : desc,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: _fbStatusColor(status).withOpacity(0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    _fbStatusText(status),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: _fbStatusColor(status),
                    ),
                  ),
                ),
              ],
            ),
            if (plan.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '建议：$plan',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
            ],
            if (category.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '责任类别：$category',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      creator.isEmpty ? '' : '提出人：$creator',
                      createdTime,
                    ].where((e) => e.isNotEmpty).join('  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF94A3B8)),
                  ),
                ),
                const Icon(Icons.chevron_right,
                    size: 16, color: Color(0xFF94A3B8)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 详情：selectOne + 完成评审（仅 canCompleteReview=true 展示按钮）
// ============================================================================
class _TrialFeedbackDetailPage extends StatefulWidget {
  final String code;
  final Map<String, dynamic>? initial;

  const _TrialFeedbackDetailPage({required this.code, this.initial});

  @override
  State<_TrialFeedbackDetailPage> createState() =>
      _TrialFeedbackDetailPageState();
}

class _TrialFeedbackDetailPageState extends State<_TrialFeedbackDetailPage> {
  Map<String, dynamic>? _detail;
  bool _loading = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _detail = widget.initial;
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    if (mounted) setState(() => _loading = true);
    final detail = await ProductApi().getTrialOpinionDetail(widget.code);
    if (!mounted) return;
    setState(() {
      if (detail != null && detail.isNotEmpty) _detail = detail;
      _loading = false;
    });
  }

  Future<void> _completeReview() async {
    final commentCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('完成评审'),
        content: TextField(
          controller: commentCtrl,
          maxLines: 3,
          decoration: const InputDecoration(hintText: '确认意见（选填）'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    final comment = commentCtrl.text.trim();
    commentCtrl.dispose();
    if (confirmed != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      final result = await ProductApi().completeTrialOpinionReview(
        code: widget.code,
        reviewComments: comment,
      );
      if (!mounted) return;
      if (result['ok'] != true) {
        final msg = _fbStr(result['message']);
        showToast(msg.isNotEmpty ? msg : '完成评审失败');
        return;
      }
      showToast('已完成评审');
      await _loadDetail();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail ?? const <String, dynamic>{};
    final canComplete = detail['canCompleteReview'] == true;
    final files = detail['trialOpinionFileList'];

    return Scaffold(
      backgroundColor: _fbBg,
      appBar: AppBar(
        title: const Text('反馈详情'),
        centerTitle: true,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: _loading ? null : _loadDetail,
          ),
        ],
      ),
      bottomNavigationBar: canComplete
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: _submitting ? null : _completeReview,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : const Text('完成评审',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            )
          : null,
      body: _loading && detail.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                _headerCard(detail),
                const SizedBox(height: 10),
                _sectionCard(
                  title: '提报内容',
                  children: [
                    _kv('问题描述', _fbStr(detail['problemDescription'])),
                    _kv('建议方案', _fbStr(detail['proposedPlan'])),
                    _kv('联系人', _fbStr(detail['contact'])),
                    _kv('联系方式', _fbStr(detail['contactInformation'])),
                    _kv('提出人', _fbStr(detail['createdBy'])),
                    _kv('提报时间', _fbStr(detail['createdTime'])),
                  ],
                ),
                const SizedBox(height: 10),
                _sectionCard(
                  title: '评审结果',
                  children: [
                    _kv('责任类别', _fbStr(detail['responsibilityCategory'])),
                    _kv('评审时间', _fbStr(detail['reviewTime'])),
                    _kv('原因', _fbStr(detail['causeReason'])),
                    _kv('解决方案', _fbStr(detail['solution'])),
                    _kv('填写时间', _fbStr(detail['reasonSolutionTime'])),
                    _kv('评审意见', _fbStr(detail['reviewComments'])),
                    _kv('完成时间', _fbStr(detail['completeTime'])),
                  ],
                ),
                if (files is List && files.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _sectionCard(
                    title: '附件',
                    children: _buildFileWidgets(files),
                  ),
                ],
                if (canComplete) ...[
                  const SizedBox(height: 10),
                  const Text(
                    '你是该反馈的提出人，确认问题已解决后点击下方「完成评审」闭环。',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                  ),
                ],
                const SizedBox(height: 20),
              ],
            ),
    );
  }

  /// 附件展示：图片按缩略图平铺，点击统一预览；非图片保留文件名
  List<Widget> _buildFileWidgets(List files) {
    final maps = files
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    if (maps.isEmpty) return const [];
    final images = maps.where(_isImageFile).toList();
    final others = maps.where((f) => !_isImageFile(f)).toList();
    return [
      if (images.isNotEmpty)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: images
              .map(
                (f) => _TrialThumb(
                  path: _filePath(f),
                  onTap: () => PhotoPreviewDialog.show2(
                    context,
                    images,
                    title: '图片（${images.length}）',
                  ),
                ),
              )
              .toList(),
        ),
      if (others.isNotEmpty) ...[
        if (images.isNotEmpty) const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: others.map((f) {
            final name = _fbStr(f['fileName']);
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.attach_file,
                      size: 14, color: Color(0xFF64748B)),
                  const SizedBox(width: 4),
                  Text(
                    name.isEmpty ? '附件' : name,
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF475569)),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ],
    ];
  }

  String _filePath(Map<String, dynamic> file) {
    for (final key in const [
      'downloadUrl',
      'url',
      'filePath',
      'path',
      'fileName',
      'name',
    ]) {
      final v = (file[key] ?? '').toString().trim();
      if (v.isNotEmpty && v != 'null') return v;
    }
    return '';
  }

  bool _isImageFile(Map<String, dynamic> file) {
    final text = '${_filePath(file)} ${_fbStr(file['fileName'])}'.toLowerCase();
    return ['.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp']
        .any(text.contains);
  }

  Widget _headerCard(Map<String, dynamic> detail) {
    final status = detail['status'];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: _fbStatusColor(status).withOpacity(0.12),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              _fbStatusText(status),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: _fbStatusColor(status),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _fbStr(detail['problemDescription']).isEmpty
                  ? '（无问题描述）'
                  : _fbStr(detail['problemDescription']),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _kv(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: const TextStyle(fontSize: 13, color: Color(0xFF334155)),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 表单卡片：标题（带图标/必填标记）+ 内容
// ============================================================================
Widget _sectionCard({
  required String title,
  required Widget child,
  bool isRequired = false,
  IconData? icon,
  Widget? trailing,
}) {
  return Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFEDF1F7)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0F0F172A),
          blurRadius: 8,
          offset: Offset(0, 2),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: _fbPrimary),
              const SizedBox(width: 6),
            ],
            Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
            ),
            if (isRequired)
              const Text(' *',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFEF4444))),
            const Spacer(),
            if (trailing != null) trailing,
          ],
        ),
        const SizedBox(height: 10),
        child,
      ],
    ),
  );
}

/// 远程图片缩略图：与其他作业页一致，走项目统一图片加载（dio）
class _TrialThumb extends StatefulWidget {
  final String path;
  final VoidCallback onTap;

  const _TrialThumb({required this.path, required this.onTap});

  @override
  State<_TrialThumb> createState() => _TrialThumbState();
}

class _TrialThumbState extends State<_TrialThumb> {
  late final Future<Uint8List?> _future =
      ZjcCommonUtils.loadImageBytes(widget.path);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 80,
          height: 80,
          child: FutureBuilder<Uint8List?>(
            future: _future,
            builder: (context, snapshot) {
              final bytes = snapshot.data;
              if (bytes != null) {
                return Image.memory(bytes, fit: BoxFit.cover);
              }
              return Container(
                color: const Color(0xFFF1F5F9),
                child: const Icon(Icons.image_outlined,
                    size: 22, color: Color(0xFF94A3B8)),
              );
            },
          ),
        ),
      ),
    );
  }
}
