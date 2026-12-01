import 'package:wechat_assets_picker/wechat_assets_picker.dart' hide AssetType;

import '../../index.dart';
import '../../models/duigui/dg_models.dart';
import 'widgets/duigui_widgets.dart';

/// 我的问题整改（P4）
///
/// - 全局：GET /problem/list
/// - 指定计划：GET /problem/byPlan?planId=
/// - 反馈：POST /problem/feedback?code=&content=，body 为 fileCodes
class DuiguiProblemPage extends StatefulWidget {
  const DuiguiProblemPage({super.key, this.planId});

  final String? planId;

  @override
  State<DuiguiProblemPage> createState() => _DuiguiProblemPageState();
}

class _DuiguiProblemPageState extends State<DuiguiProblemPage> {
  final _logger = AppLogger.logger;

  bool _loading = true;
  String? _error;
  String _filter = '';
  List<Map<String, dynamic>> _problems = [];

  static const Map<String, String> _statusTabs = {
    '': '全部',
    '0': '待整改',
    '1': '整改中',
    '2': '已验证',
  };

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
      final list = widget.planId != null && widget.planId!.isNotEmpty
          ? await DuiguiApi().problemByPlan(widget.planId!)
          : await DuiguiApi().problemList();
      if (!mounted) return;
      setState(() {
        _problems = list;
        _loading = false;
      });
    } on DgBizException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      _logger.e('[对规整改] 加载失败 $e');
      if (!mounted) return;
      setState(() {
        _error = '加载失败，请检查网络后重试';
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> get _filtered {
    if (_filter.isEmpty) return _problems;
    return _problems
        .where((e) => dgText(e, ['status']) == _filter)
        .toList();
  }

  Future<void> _showFeedback(Map<String, dynamic> problem) async {
    final code = dgText(problem, ['code', 'problemNo']);
    if (code.isEmpty) {
      showToast('缺少问题编号，无法反馈');
      return;
    }
    final contentCtrl = TextEditingController();
    final List<AssetEntity> assets = [];
    bool submitting = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
            return Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              '整改反馈',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: kDgTitle,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const Icon(Icons.close, size: 20),
                          ),
                        ],
                      ),
                      Text(
                        dgText(problem, ['problemDesc']),
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: kDgSub,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: contentCtrl,
                        maxLines: 4,
                        minLines: 3,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          hintText: '填写整改情况',
                          hintStyle: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF94A3B8),
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(color: kDgBorder),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(color: kDgBorder),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        '整改照片（选填）',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: kDgTitle,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ZjcAssetPicker(
                        assetType: AssetType.image,
                        maxAssets: 6,
                        selectedAssets: assets,
                        callBack: (list) {
                          setSheetState(() {
                            assets
                              ..clear()
                              ..addAll(list);
                          });
                        },
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: DgPrimaryButton(
                          text: '提交反馈',
                          loading: submitting,
                          onPressed: () async {
                            final content = contentCtrl.text.trim();
                            if (content.isEmpty) {
                              showToast('请填写整改情况');
                              return;
                            }
                            setSheetState(() => submitting = true);
                            try {
                              final codes = <String>[];
                              if (assets.isNotEmpty) {
                                final files = <File>[];
                                for (final a in assets) {
                                  final f = await a.file;
                                  if (f != null && await f.exists()) files.add(f);
                                }
                                if (files.isNotEmpty) {
                                  final uploaded = await DuiguiApi().uploadFiles(
                                    files: files,
                                    bizType: 'PROBLEM',
                                    bizCode: code,
                                  );
                                  for (final f in uploaded) {
                                    final c = dgText(f, ['code']);
                                    if (c.isNotEmpty) codes.add(c);
                                  }
                                }
                              }
                              await DuiguiApi().problemFeedback(
                                code: code,
                                content: content,
                                fileCodes: codes,
                              );
                              if (!ctx.mounted) return;
                              Navigator.of(ctx).pop();
                              showToast('反馈成功');
                              _load();
                            } on DgBizException catch (e) {
                              if (ctx.mounted) {
                                setSheetState(() => submitting = false);
                              }
                              showToast(e.message);
                            } catch (e) {
                              _logger.e('[对规整改] 反馈失败 $e');
                              if (ctx.mounted) {
                                setSheetState(() => submitting = false);
                              }
                              showToast('反馈失败，请检查网络');
                            }
                          },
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kDgBg,
      appBar: AppBar(
        backgroundColor: kDgPrimary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          '我的整改任务',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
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
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: _statusTabs.entries.map((e) {
            final selected = _filter == e.key;
            final count = e.key.isEmpty
                ? _problems.length
                : _problems
                    .where((p) => dgText(p, ['status']) == e.key)
                    .length;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text('${e.value} $count'),
                selected: selected,
                onSelected: (_) => setState(() => _filter = e.key),
                labelStyle: TextStyle(
                  fontSize: 12,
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

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return DgErrorState(message: _error!, onRetry: _load);
    final list = _filtered;
    if (list.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 40),
            DgEmptyState(
              icon: Icons.verified_outlined,
              text: '暂无整改任务',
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
        itemCount: list.length,
        itemBuilder: (context, index) => _buildCard(list[index]),
      ),
    );
  }

  Widget _buildCard(Map<String, dynamic> problem) {
    final status = dgText(problem, ['status']);
    final level = dgText(problem, ['problemLevel']);
    final overdue = dgBool(problem['isOverdue']);
    final statusColor = status == '2'
        ? const Color(0xFF16A34A)
        : status == '1'
            ? const Color(0xFF2563EB)
            : const Color(0xFFD97706);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  dgText(problem, ['problemNo'], fallback: '问题单'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: kDgTitle,
                  ),
                ),
              ),
              DgStatusBadge(
                text: DgProblemLevel.labelOf(level),
                color: dgProblemColor(level),
              ),
              const SizedBox(width: 4),
              DgStatusBadge(
                text: DgProblemStatus.labelOf(status),
                color: statusColor,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            dgText(problem, ['problemDesc']),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: kDgTitle,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              if (dgText(problem, ['planName']).isNotEmpty)
                _metaText(Icons.assignment_outlined,
                    dgText(problem, ['planName'])),
              if (dgText(problem, ['planItemNo']).isNotEmpty)
                _metaText(Icons.tag, dgText(problem, ['planItemNo'])),
              if (dgText(problem, ['respDeptName']).isNotEmpty)
                _metaText(Icons.apartment_outlined,
                    dgText(problem, ['respDeptName'])),
              if (dgText(problem, ['deadline']).isNotEmpty)
                _metaText(
                  Icons.schedule,
                  '截止 ${dgDateText(problem['deadline'])}',
                  color: overdue ? const Color(0xFFDC2626) : kDgSub,
                ),
              if (overdue)
                const DgStatusBadge(
                  text: '已逾期',
                  color: Color(0xFFDC2626),
                  filled: true,
                ),
            ],
          ),
          if (status != '2') ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () => _showFeedback(problem),
                style: FilledButton.styleFrom(
                  backgroundColor: kDgPrimary,
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text(
                  '整改反馈',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metaText(IconData icon, String text, {Color color = kDgSub}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 3),
        Text(text, style: TextStyle(fontSize: 11, color: color)),
      ],
    );
  }
}
