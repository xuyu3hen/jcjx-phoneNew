import 'package:url_launcher/url_launcher.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart' hide AssetType;

import '../../index.dart';
import '../../models/duigui/dg_models.dart';
import '../../services/duigui_local_service.dart';
import 'widgets/duigui_widgets.dart';

/// 项点 / 工艺内容填报（P1）
///
/// 普通对规与工艺写实共用本页，按 sourceType 分支展示字段。
class DuiguiItemDetailPage extends StatefulWidget {
  const DuiguiItemDetailPage({
    super.key,
    required this.planItemId,
    required this.planId,
    this.item,
    this.readOnly = false,
  });

  final String planItemId;
  final String planId;
  final Map<String, dynamic>? item;
  final bool readOnly;

  @override
  State<DuiguiItemDetailPage> createState() => _DuiguiItemDetailPageState();
}

class _DuiguiItemDetailPageState extends State<DuiguiItemDetailPage> {
  final _logger = AppLogger.logger;
  final _local = DuiguiLocalService();

  final _actualCtrl = TextEditingController();
  final _deductCtrl = TextEditingController();
  final _remarkCtrl = TextEditingController();
  final _problemCtrl = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _submitting = false;
  String? _error;

  Map<String, dynamic> _detail = {};
  List<Map<String, dynamic>> _craftItemList = [];
  List<Map<String, dynamic>> _problems = [];
  List<AssetEntity> _assets = [];
  List<String> _serverFileCodes = [];
  int _serverPhotoCount = 0;
  int? _revision;
  String _result = '';
  String _problemLevel = 'NORMAL';

  late final String _clientUuid;

  /// 上传成功后缓存的 fileCodes，强制重提时复用，避免重复上传
  List<String>? _uploadedCodes;

  bool get _isCraft {
    final source = dgText(_detail, ['sourceType']).toUpperCase();
    if (source == 'CRAFT') return true;
    if (source == 'STANDARD') return false;
    return dgText(_detail, ['craftDirectoryName']).isNotEmpty ||
        dgText(_detail, ['craftContentCode']).isNotEmpty;
  }

  bool get _needPhoto => dgText(_detail, ['needPhoto']) == '1';

  bool get _readOnly => widget.readOnly;

  @override
  void initState() {
    super.initState();
    _clientUuid = _local.newClientUuid();
    _load();
  }

  @override
  void dispose() {
    _actualCtrl.dispose();
    _deductCtrl.dispose();
    _remarkCtrl.dispose();
    _problemCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      Map<String, dynamic> detail = {};
      try {
        detail = await DuiguiApi().taskItem(widget.planItemId);
      } catch (e) {
        if (widget.item == null) rethrow;
        _logger.e('[对规填报] 详情加载失败，使用列表数据: $e');
        detail = Map<String, dynamic>.from(widget.item!);
      }
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _craftItemList = dgMapList(detail['craftItemList']);
        _problems = dgMapList(detail['problems']);
        _serverFileCodes =
            (detail['fileCodes'] as List? ?? []).map((e) => e.toString()).toList();
        _serverPhotoCount = dgInt(detail, ['photoCount']) ?? 0;
        _revision = dgInt(detail, ['revision']);
        _result = dgText(detail, ['result']);
        final level = dgText(
          detail,
          ['problemLevel'],
          fallback: _result == '3' ? 'SERIOUS' : 'NORMAL',
        );
        _problemLevel =
            DgProblemLevel.labels.containsKey(level) ? level : 'NORMAL';
        _actualCtrl.text = dgText(detail, ['actualContent']);
        final deduct = dgNum(detail, ['deductScore']);
        _deductCtrl.text = deduct == null ? '' : _trimZero(deduct);
        _remarkCtrl.text = dgText(detail, ['remark']);
        _problemCtrl.text = dgText(detail, ['problemDesc']);
        _loading = false;
      });
      await _restoreDraft();
    } on DgBizException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      _logger.e('[对规填报] 加载失败 $e');
      if (!mounted) return;
      setState(() {
        _error = '加载失败，请检查网络后重试';
        _loading = false;
      });
    }
  }

  String _trimZero(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toString();
  }

  Future<void> _restoreDraft() async {
    final draft = await _local.loadDraft(widget.planItemId);
    if (draft == null || !mounted) return;
    setState(() {
      _result = dgText(draft, ['result'], fallback: _result);
      _actualCtrl.text = dgText(draft, ['actualContent'], fallback: _actualCtrl.text);
      _deductCtrl.text = dgText(draft, ['deductScore'], fallback: _deductCtrl.text);
      _remarkCtrl.text = dgText(draft, ['remark'], fallback: _remarkCtrl.text);
      _problemCtrl.text = dgText(draft, ['problemDesc'], fallback: _problemCtrl.text);
      _problemLevel = dgText(draft, ['problemLevel'], fallback: _problemLevel);
      final revision = dgInt(draft, ['revision']);
      if (revision != null) _revision = revision;
    });
    final ids = (draft['assetIds'] as List? ?? []).cast<String>();
    for (final id in ids) {
      try {
        final asset = await AssetEntity.fromId(id);
        if (asset != null && mounted) {
          setState(() => _assets.add(asset));
        }
      } catch (_) {}
    }
  }

  Map<String, dynamic> _draftJson() {
    return {
      'result': _result,
      'actualContent': _actualCtrl.text.trim(),
      'deductScore': _deductCtrl.text.trim(),
      'remark': _remarkCtrl.text.trim(),
      'problemDesc': _problemCtrl.text.trim(),
      'problemLevel': _problemLevel,
      'assetIds': _assets.map((e) => e.id).toList(),
      'revision': _revision,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    };
  }

  Map<String, dynamic> _buildPayload({
    List<String>? fileCodes,
    bool force = false,
    String? forceReason,
  }) {
    final payload = <String, dynamic>{
      'planId': widget.planId,
      'planItemId': widget.planItemId,
      'result': _result,
      'actualContent': _actualCtrl.text.trim(),
      'deductScore': _isCraft
          ? 0
          : (double.tryParse(_deductCtrl.text.trim()) ?? 0),
      'remark': _remarkCtrl.text.trim(),
      'clientUuid': _clientUuid,
    };
    if (fileCodes != null && fileCodes.isNotEmpty) {
      payload['fileCodes'] = fileCodes;
    }
    if (_result != DgResult.fit) {
      payload['problemDesc'] = _problemCtrl.text.trim();
      payload['problemLevel'] = _problemLevel;
    }
    if (_revision != null) payload['baseRevision'] = _revision;
    if (force) {
      payload['forceSubmit'] = true;
      if (forceReason != null && forceReason.isNotEmpty) {
        payload['forceReason'] = forceReason;
      }
    }
    return payload;
  }

  Future<List<String>> _ensureUploaded() async {
    if (_uploadedCodes != null) return _uploadedCodes!;
    final codes = <String>[..._serverFileCodes];
    if (_assets.isNotEmpty) {
      final files = <File>[];
      for (final asset in _assets) {
        final file = await asset.file;
        if (file != null && await file.exists()) files.add(file);
      }
      if (files.isNotEmpty) {
        final uploaded = await DuiguiApi().uploadFiles(
          files: files,
          bizType: 'CHECK',
          bizCode: 'TEMP',
          planId: widget.planId,
          itemId: widget.planItemId,
        );
        for (final f in uploaded) {
          final code = dgText(f, ['code']);
          if (code.isNotEmpty) codes.add(code);
        }
      }
    }
    _uploadedCodes = codes;
    return codes;
  }

  Future<void> _saveDraft() async {
    if (_saving || _submitting) return;
    setState(() => _saving = true);
    await _local.saveDraft(widget.planItemId, _draftJson());
    try {
      final result = await DuiguiApi().checkDraft(_buildPayload());
      final revision = dgInt(result, ['revision']);
      if (revision != null) {
        _revision = revision;
        await _local.saveDraft(widget.planItemId, _draftJson());
      }
      if (!mounted) return;
      showToast('已暂存');
    } on DgBizException catch (e) {
      if (!mounted) return;
      showToast('已保存到本地（${e.message}）');
    } catch (e) {
      _logger.e('[对规填报] 暂存失败 $e');
      if (!mounted) return;
      showToast('已保存到本地，联网后再提交');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _validate() {
    if (_result.isEmpty) return '请选择检查结论';
    if (_isCraft && _actualCtrl.text.trim().isEmpty) {
      return '请填写写实内容/实测情况';
    }
    if (_result != DgResult.fit && _problemCtrl.text.trim().isEmpty) {
      return '结论非“符合”时必须填写问题描述';
    }
    if (_needPhoto && _assets.isEmpty && _serverPhotoCount == 0) {
      return '该项点必须上传现场照片';
    }
    if (!_isCraft) {
      final deduct = double.tryParse(_deductCtrl.text.trim());
      if (deduct != null && deduct < 0) return '扣分不能为负数';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_readOnly || _submitting) return;
    final error = _validate();
    if (error != null) {
      showToast(error);
      return;
    }
    setState(() => _submitting = true);
    SmartDialog.showLoading(msg: '正在提交...');
    try {
      final codes = await _ensureUploaded();
      if (_needPhoto && codes.isEmpty && _serverPhotoCount == 0) {
        SmartDialog.dismiss();
        if (mounted) setState(() => _submitting = false);
        showToast('照片上传失败，请重试');
        return;
      }
      final result = await DuiguiApi().checkSubmit(_buildPayload(fileCodes: codes));
      await _onSubmitSuccess(result);
    } on DgBizException catch (e) {
      SmartDialog.dismiss();
      if (!mounted) return;
      if (_needForceSubmit(e.message)) {
        await _submitWithForce(e.message);
        return;
      }
      showToast(e.message);
      await _local.saveDraft(widget.planItemId, _draftJson());
    } catch (e) {
      SmartDialog.dismiss();
      _logger.e('[对规填报] 提交失败，转离线 $e');
      await _saveOffline();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  bool _needForceSubmit(String message) {
    return message.contains('扣分不能超过标准分') ||
        message.contains('不在计划起止时间');
  }

  Future<void> _submitWithForce(String message) async {
    final reason = await _askForceReason(message);
    if (reason == null || reason.trim().isEmpty) {
      setState(() => _submitting = false);
      return;
    }
    setState(() => _submitting = true);
    SmartDialog.showLoading(msg: '正在提交...');
    try {
      final codes = await _ensureUploaded();
      final result = await DuiguiApi().checkSubmit(
        _buildPayload(fileCodes: codes, force: true, forceReason: reason.trim()),
      );
      await _onSubmitSuccess(result);
    } on DgBizException catch (e) {
      SmartDialog.dismiss();
      if (mounted) showToast(e.message);
      await _local.saveDraft(widget.planItemId, _draftJson());
    } catch (e) {
      SmartDialog.dismiss();
      _logger.e('[对规填报] 强制提交失败，转离线 $e');
      await _saveOffline();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<String?> _askForceReason(String message) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('需要强制提交'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message,
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              maxLines: 2,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: '请填写强制提交原因',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('强制提交'),
          ),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  Future<void> _onSubmitSuccess(Map<String, dynamic> result) async {
    SmartDialog.dismiss();
    await _local.clearDraft(widget.planItemId);
    await _local.removePendingByItem(widget.planItemId);
    final revision = dgInt(result, ['revision']);
    if (revision != null) _revision = revision;
    if (!mounted) return;
    final problemCount = dgInt(result, ['problemCount']) ?? 0;
    showToast(problemCount > 0 ? '提交成功，已生成 $problemCount 个问题' : '提交成功');
    Navigator.pop(context, true);
  }

  Future<void> _saveOffline() async {
    final paths = await _local.copyAssetsToSandbox(_assets);
    final payload = _buildPayload(
      fileCodes: [],
      force: false,
    );
    await _local.enqueuePending(
      planId: widget.planId,
      planItemId: widget.planItemId,
      payload: payload,
      imagePaths: paths,
      baseRevision: _revision,
    );
    await _local.clearDraft(widget.planItemId);
    if (!mounted) return;
    showToast('已离线保存，联网后自动补传');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kDgBg,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: kDgPrimary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          _isCraft ? '工艺内容填报' : '项点填报',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      body: _buildBody(),
      bottomNavigationBar: _readOnly ? null : _buildBottomBar(),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return DgErrorState(message: _error!, onRetry: _load);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return ListView(
      padding: EdgeInsets.fromLTRB(10, 10, 10, bottomInset + 100),
      children: [
        _buildInfoCard(),
        if (_isCraft && _craftItemList.isNotEmpty) _buildDataItemCard(),
        if (_problems.isNotEmpty) _buildProblemsCard(),
        if (!_readOnly) _buildResultCard(),
        if (!_readOnly) _buildPhotoCard(),
        if (!_readOnly) _buildRemarkCard(),
        if (_readOnly) _buildReadOnlySummaryCard(),
      ],
    );
  }

  Widget _buildInfoCard() {
    final itemNo = dgText(_detail, ['itemNo']);
    final content = dgText(_detail, ['content']);
    final rows = <Widget>[];
    if (itemNo.isNotEmpty) rows.add(DgInfoRow(label: '项点编号', value: itemNo));
    if (_isCraft) {
      final model = dgText(_detail, ['modelName'], fallback: dgText(_detail, ['modelCode']));
      if (model.isNotEmpty) rows.add(DgInfoRow(label: '机型', value: model));
      final craftName = dgText(_detail, ['craftDirectoryName']);
      if (craftName.isNotEmpty) rows.add(DgInfoRow(label: '工艺名称', value: craftName));
      if (content.isNotEmpty) rows.add(DgInfoRow(label: '工艺内容', value: content));
      final dataContent = dgText(_detail, ['dataContent']);
      if (dataContent.isNotEmpty) rows.add(DgInfoRow(label: '数据内容', value: dataContent));
      final workContent = dgText(_detail, ['workContent']);
      if (workContent.isNotEmpty && workContent != content) {
        rows.add(DgInfoRow(label: '作业内容', value: workContent));
      }
      final reference = dgText(_detail, ['referenceStandard']);
      if (reference.isNotEmpty) rows.add(DgInfoRow(label: '引用标准', value: reference));
      final tool = dgText(_detail, ['toolName']);
      final instrument = dgText(_detail, ['instrumentName']);
      final aux = dgText(_detail, ['auxMaterial']);
      final toolText = [
        if (tool.isNotEmpty) '工具:$tool',
        if (instrument.isNotEmpty) '工装:$instrument',
        if (aux.isNotEmpty) '辅料:$aux',
      ].join('  ');
      if (toolText.isNotEmpty) rows.add(DgInfoRow(label: '工具/工装', value: toolText));
      rows.add(_buildLinkRow('标准照片', dgText(_detail, ['standardPhoto'])));
      rows.add(_buildLinkRow('操作工艺附件', dgText(_detail, ['opTechnic'])));
    } else {
      if (content.isNotEmpty) rows.add(DgInfoRow(label: '检查内容', value: content));
      final method = dgText(_detail, ['checkMethod']);
      if (method.isNotEmpty) rows.add(DgInfoRow(label: '检查方法', value: method));
      final rule = dgText(_detail, ['deductRule']);
      if (rule.isNotEmpty) rows.add(DgInfoRow(label: '扣分标准', value: rule));
      final score = dgNum(_detail, ['standardScore']);
      if (score != null) rows.add(DgInfoRow(label: '标准分', value: _trimZero(score)));
      final node = dgText(_detail, ['nodePath']);
      if (node.isNotEmpty) rows.add(DgInfoRow(label: '层级路径', value: node));
    }
    if (_needPhoto) {
      rows.add(const DgInfoRow(
        label: '拍照要求',
        value: '必须上传现场照片',
        valueColor: Color(0xFFDC2626),
      ));
    }
    if (_readOnly && _result.isNotEmpty) {
      rows.add(DgInfoRow(
        label: '我的结论',
        value: DgResult.labelOf(_result),
        valueColor: dgResultColor(_result),
      ));
    }
    return DgSectionCard(
      title: _isCraft ? '工艺内容' : '检查项点',
      icon: Icons.description_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: rows.isEmpty
            ? const [Text('暂无明细', style: TextStyle(fontSize: 12.5, color: kDgSub))]
            : rows,
      ),
    );
  }

  Widget _buildLinkRow(String label, String url) {
    if (url.isEmpty) return DgInfoRow(label: label, value: '');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Text(label, style: const TextStyle(fontSize: 12.5, color: kDgSub)),
          ),
          Expanded(
            child: InkWell(
              onTap: () async {
                final uri = Uri.tryParse(url);
                if (uri == null) return;
                if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
                  showToast('无法打开链接');
                }
              },
              child: Text(
                url,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: kDgPrimary,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDataItemCard() {
    return DgSectionCard(
      title: '数据项（仅展示）',
      icon: Icons.table_chart_outlined,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 34,
          dataRowMinHeight: 30,
          dataRowMaxHeight: 42,
          columnSpacing: 18,
          horizontalMargin: 4,
          headingTextStyle: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: kDgTitle,
          ),
          dataTextStyle: const TextStyle(fontSize: 12, color: kDgTitle),
          columns: const [
            DataColumn(label: Text('数据名称')),
            DataColumn(label: Text('下限')),
            DataColumn(label: Text('上限')),
            DataColumn(label: Text('单位')),
            DataColumn(label: Text('类型')),
          ],
          rows: _craftItemList.map((e) {
            final isFlag = dgBool(e['flag']);
            return DataRow(cells: [
              DataCell(Text(dgText(e, ['dataName']))),
              DataCell(Text(dgText(e, ['limitMin']))),
              DataCell(Text(dgText(e, ['limitMax']))),
              DataCell(Text(dgText(e, ['limitUnit']))),
              DataCell(DgStatusBadge(
                text: isFlag ? '数据项' : '登记项',
                color: isFlag ? kDgPrimary : const Color(0xFF64748B),
              )),
            ]);
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildProblemsCard() {
    return DgSectionCard(
      title: '已生成问题',
      icon: Icons.report_problem_outlined,
      accent: const Color(0xFFDC2626),
      child: Column(
        children: _problems.map((p) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        dgText(p, ['problemNo'], fallback: '问题'),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: kDgTitle,
                        ),
                      ),
                    ),
                    DgStatusBadge(
                      text: DgProblemLevel.labelOf(dgText(p, ['problemLevel'])),
                      color: dgProblemColor(dgText(p, ['problemLevel'])),
                    ),
                    const SizedBox(width: 4),
                    DgStatusBadge(
                      text: DgProblemStatus.labelOf(dgText(p, ['status'])),
                      color: const Color(0xFFD97706),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  dgText(p, ['problemDesc']),
                  style: const TextStyle(fontSize: 12, height: 1.4, color: kDgSub),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildResultCard() {
    return DgSectionCard(
      title: '检查结论',
      icon: Icons.rule_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: DgResult.labels.entries.map((e) {
              final selected = _result == e.key;
              final color = dgResultColor(e.key);
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: InkWell(
                    onTap: () => setState(() {
                      _result = e.key;
                      if (_result != '3' && _problemLevel == 'SERIOUS') {
                        _problemLevel = 'NORMAL';
                      }
                    }),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: selected ? color.withOpacity(0.12) : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: selected ? color : kDgBorder,
                          width: selected ? 1.2 : 0.8,
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            e.key == '1'
                                ? Icons.check_circle_outline
                                : e.key == '2'
                                    ? Icons.remove_circle_outline
                                    : Icons.cancel_outlined,
                            size: 20,
                            color: selected ? color : const Color(0xFF94A3B8),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            e.value,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w400,
                              color: selected ? color : kDgSub,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          if (_isCraft) ...[
            const SizedBox(height: 12),
            const Text(
              '写实内容 / 实测情况',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: kDgTitle,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _actualCtrl,
              maxLines: 3,
              minLines: 2,
              maxLength: 2000,
              textInputAction: TextInputAction.done,
              decoration: _inputDecoration('记录实际执行、实测数据等情况'),
            ),
          ],
          if (!_isCraft) ...[
            const SizedBox(height: 12),
            const Text(
              '扣分',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: kDgTitle,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _deductCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              decoration: _inputDecoration('不扣分填 0').copyWith(suffixText: '分'),
            ),
          ],
          if (_result.isNotEmpty && _result != DgResult.fit) ...[
            const SizedBox(height: 12),
            const Text(
              '问题描述',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFFDC2626),
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _problemCtrl,
              maxLines: 3,
              minLines: 2,
              textInputAction: TextInputAction.done,
              decoration: _inputDecoration('请描述发现的问题'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text(
                  '问题等级',
                  style: TextStyle(fontSize: 12.5, color: kDgSub),
                ),
                const SizedBox(width: 12),
                DropdownButton<String>(
                  value: _problemLevel,
                  underline: const SizedBox.shrink(),
                  style: const TextStyle(fontSize: 12.5, color: kDgTitle),
                  items: DgProblemLevel.labels.entries
                      .map((e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(e.value),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _problemLevel = v);
                  },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
      isDense: true,
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: kDgBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: kDgBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: kDgPrimary),
      ),
    );
  }

  Widget _buildPhotoCard() {
    return DgSectionCard(
      title: '现场照片',
      icon: Icons.photo_camera_outlined,
      accent: const Color(0xFFDB2777),
      trailing: (_needPhoto || _serverPhotoCount > 0)
          ? DgStatusBadge(
              text: _needPhoto ? '必传' : dgPhotoCountText(_serverPhotoCount),
              color: _needPhoto ? const Color(0xFFDC2626) : const Color(0xFF64748B),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_serverPhotoCount > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                dgPhotoCountText(_serverPhotoCount),
                style: const TextStyle(fontSize: 12, color: kDgSub),
              ),
            ),
          ZjcAssetPicker(
            assetType: AssetType.image,
            maxAssets: 6,
            selectedAssets: _assets,
            allowAlbum: true,
            callBack: (list) {
              setState(() {
                _assets = list;
                _uploadedCodes = null;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _buildRemarkCard() {
    return DgSectionCard(
      title: '备注',
      icon: Icons.edit_note_outlined,
      accent: const Color(0xFF0EA5E9),
      child: TextField(
        controller: _remarkCtrl,
        maxLines: 2,
        minLines: 1,
        textInputAction: TextInputAction.done,
        decoration: _inputDecoration('选填'),
      ),
    );
  }

  Widget _buildReadOnlySummaryCard() {
    return DgSectionCard(
      title: '我的填报',
      icon: Icons.assignment_turned_in_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DgInfoRow(label: '结论', value: DgResult.labelOf(_result)),
          if (_isCraft)
            DgInfoRow(label: '写实内容', value: _actualCtrl.text),
          if (!_isCraft)
            DgInfoRow(label: '扣分', value: _deductCtrl.text),
          DgInfoRow(label: '备注', value: _remarkCtrl.text),
          DgInfoRow(label: '照片', value: dgPhotoCountText(_serverPhotoCount)),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    return DgBottomBar(
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: SizedBox(
              height: 44,
              child: OutlinedButton(
                onPressed: _saving ? null : _saveDraft,
                style: OutlinedButton.styleFrom(
                  foregroundColor: kDgPrimary,
                  side: const BorderSide(color: kDgPrimary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                  ),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('暂存', style: TextStyle(fontSize: 14.5)),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: DgPrimaryButton(
              text: '提交',
              loading: _submitting,
              onPressed: _submit,
            ),
          ),
        ],
      ),
    );
  }
}
