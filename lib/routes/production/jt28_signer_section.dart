import '../../index.dart';

/// 机统28签收人选择区
///
/// 逻辑：先查询角色列表，按「岗位名 + 括号后缀」匹配角色 id，
/// 再按角色 id（可带责任车间 deptId）查询人员。
/// 默认岗位可删减，也可新增岗位；[deptId] 变化时自动按新车间重查人员。
class Jt28SignerSection extends StatefulWidget {
  /// 默认岗位配置：roleName 为基础岗位名，suffix 为括号后缀（可空）
  final List<Map<String, String>> defaultRoles;

  /// 责任车间部门 id；为空时暂不查询车间范围人员
  final int? deptId;

  /// 施修班组部门 id；岗位配置 scope=team 时按班组查询
  final int? teamDeptId;

  /// 日志标识
  final String logTag;

  /// 签收人变化回调，返回 auditDeptId/auditUserId/auditUserName
  final ValueChanged<List<Map<String, dynamic>>>? onChanged;

  const Jt28SignerSection({
    Key? key,
    required this.defaultRoles,
    this.deptId,
    this.teamDeptId,
    this.logTag = '机统28签收人',
    this.onChanged,
  }) : super(key: key);

  @override
  State<Jt28SignerSection> createState() => _Jt28SignerSectionState();
}

class _Jt28SignerSectionState extends State<Jt28SignerSection> {
  final _logger = AppLogger.logger;

  final List<Map<String, dynamic>> _allRoles = [];
  final List<Map<String, dynamic>> _rows = [];
  bool _loadingRoles = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void didUpdateWidget(covariant Jt28SignerSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 责任车间/施修班组变化后，签收人跟着重新查
    if (oldWidget.deptId != widget.deptId ||
        oldWidget.teamDeptId != widget.teamDeptId) {
      _reloadPeople();
    }
  }

  Future<void> _init() async {
    try {
      final roles = await ProductApi().listAllRole();
      _allRoles.clear();
      for (final r in roles) {
        if (r is Map) {
          _allRoles.add({
            'roleId': r['roleId']?.toString() ?? '',
            'roleName': r['roleName']?.toString() ?? '',
          });
        }
      }
    } catch (e, stackTrace) {
      _logger.e('${widget.logTag}-角色加载失败: $e', e, stackTrace);
    }

    _rows.clear();
    for (final cfg in widget.defaultRoles) {
      final role = _matchRole(cfg['roleName'] ?? '', cfg['suffix'] ?? '');
      final fallbackName = (cfg['suffix'] ?? '').isEmpty
          ? (cfg['roleName'] ?? '')
          : '${cfg['roleName']}（${cfg['suffix']}）';
      _rows.add({
        'roleId': role['roleId'] ?? '',
        'roleName': role['roleName'] ?? fallbackName,
        'scope': cfg['scope'] ?? 'dept',
        'peopleList': <Map<String, dynamic>>[],
        'peopleSelected': <Map<String, dynamic>>[],
      });
    }
    if (mounted) setState(() => _loadingRoles = false);
    await _reloadPeople();
  }

  /// 按当前责任车间重新查询所有岗位人员，并默认全选
  Future<void> _reloadPeople() async {
    for (final row in _rows) {
      row['peopleList'] = <Map<String, dynamic>>[];
      row['peopleSelected'] = <Map<String, dynamic>>[];
    }
    if (mounted) setState(() {});
    if (widget.deptId == null && widget.teamDeptId == null) {
      _notify();
      return;
    }
    // 按角色 id 并发查人（班组范围取 teamDeptId，车间范围取 deptId）
    await Future.wait(_rows.map(_loadRowPeople));
    _notify();
  }

  Future<void> _loadRowPeople(Map<String, dynamic> row) async {
    final roleId = int.tryParse('${row['roleId'] ?? ''}');
    if (roleId == null || roleId <= 0) return;
    final isTeam = (row['scope']?.toString() ?? 'dept') == 'team';
    final queryDeptId = isTeam ? widget.teamDeptId : widget.deptId;
    if (queryDeptId == null) return;
    try {
      final result = await ProductApi().getUserListByRoleIdList(
        <int>[roleId],
        deptId: queryDeptId,
      );
      final list = result['$roleId'] ?? result[roleId] ?? [];
      final people = <Map<String, dynamic>>[];
      if (list is List) {
        for (final e in list) {
          if (e is Map) {
            people.add({
              'userId': e['userId'] is num
                  ? (e['userId'] as num).toInt()
                  : int.tryParse('${e['userId'] ?? ''}') ?? e['userId'],
              'nickName': e['nickName']?.toString() ?? '',
              'deptId': int.tryParse('${e['deptId'] ?? ''}'),
            });
          }
        }
      }
      row['peopleList'] = people;
      row['peopleSelected'] = List<Map<String, dynamic>>.from(people);
      _logger.i('${widget.logTag}[签收人] ${row['roleName']} '
          'roleId=$roleId deptId=$queryDeptId 人员 ${people.length} 人: '
          '${people.map((e) => e['nickName']).toList()}');
      if (mounted) setState(() {});
    } catch (e, stackTrace) {
      _logger.e('${widget.logTag}-签收人查询失败: $e', e, stackTrace);
    }
  }

  String _normalizeRoleName(String name) => name
      .replaceAll(RegExp(r'[（(][^）)]*[）)]'), '')
      .replaceAll(' ', '')
      .trim();

  String _roleSuffixOf(String name) {
    final m = RegExp(r'[（(]([^）)]*)[）)]').firstMatch(name);
    return (m?.group(1) ?? '').trim();
  }

  Map<String, dynamic> _matchRole(String baseName, String suffix) {
    Map<String, dynamic>? withSuffix;
    Map<String, dynamic>? exact;
    for (final r in _allRoles) {
      final raw = (r['roleName'] ?? '').toString();
      if (_normalizeRoleName(raw) != baseName) continue;
      final s = _roleSuffixOf(raw);
      if (suffix.isNotEmpty && s == suffix) {
        withSuffix ??= r;
      } else if (suffix.isEmpty) {
        exact ??= r;
      }
    }
    return withSuffix ?? exact ?? <String, dynamic>{};
  }

  void _notify() {
    if (!mounted) return;
    final list = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final row in _rows) {
      final selected = row['peopleSelected'] as List? ?? [];
      for (final p in selected) {
        if (p is! Map) continue;
        if (!seen.add('${p['userId']}')) continue;
        list.add({
          'auditDeptId': p['deptId'],
          'auditUserId': p['userId'],
          'auditUserName': p['nickName'] ?? '',
        });
      }
    }
    widget.onChanged?.call(list);
  }

  Future<void> _selectPeople(int index) async {
    if (widget.deptId == null) {
      showToast('请先选择责任车间');
      return;
    }
    final row = _rows[index];
    var people = (row['peopleList'] as List).cast<Map<String, dynamic>>();
    if (people.isEmpty) {
      await _loadRowPeople(row);
      if (!mounted) return;
      people = (row['peopleList'] as List).cast<Map<String, dynamic>>();
    }
    if (people.isEmpty) {
      showToast('该岗位在该车间暂无可选人员');
      return;
    }
    final selected = await _pickPeople(
      row['roleName']?.toString() ?? '选择签收人',
      people,
      (row['peopleSelected'] as List).cast<Map<String, dynamic>>(),
    );
    if (selected != null && mounted) {
      setState(() => row['peopleSelected'] = selected);
      _notify();
    }
  }

  Future<List<Map<String, dynamic>>?> _pickPeople(
    String title,
    List<Map<String, dynamic>> people,
    List<Map<String, dynamic>> selected,
  ) {
    final chosen = selected.map((e) => '${e['userId']}').toSet();
    return showModalBottomSheet<List<Map<String, dynamic>>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.6,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(title,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView.builder(
                        itemCount: people.length,
                        itemBuilder: (_, i) {
                          final p = people[i];
                          return CheckboxListTile(
                            value: chosen.contains('${p['userId']}'),
                            title: Text(p['nickName']?.toString() ?? ''),
                            onChanged: (v) {
                              setSheetState(() {
                                if (v == true) {
                                  chosen.add('${p['userId']}');
                                } else {
                                  chosen.remove('${p['userId']}');
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('取消'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.pop(
                                  ctx,
                                  people
                                      .where((e) =>
                                          chosen.contains('${e['userId']}'))
                                      .toList(),
                                );
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF1E40AF),
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('确定'),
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

  Future<void> _addRow() async {
    if (widget.deptId == null) {
      showToast('请先选择责任车间');
      return;
    }
    final used = _rows.map((e) => '${e['roleId']}').toSet();
    final options = _allRoles
        .where((r) =>
            (r['roleId'] ?? '').toString().isNotEmpty &&
            !used.contains('${r['roleId']}'))
        .toList();
    if (options.isEmpty) {
      showToast('暂无可添加的岗位');
      return;
    }
    final keywordCtrl = TextEditingController();
    final role = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final keyword = keywordCtrl.text.trim();
            final filtered = options
                .where((r) =>
                    keyword.isEmpty ||
                    (r['roleName']?.toString() ?? '').contains(keyword))
                .toList();
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.6,
                child: Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 14, bottom: 8),
                      child: Text('添加签收岗位',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: TextField(
                        controller: keywordCtrl,
                        onChanged: (_) => setSheetState(() {}),
                        decoration: const InputDecoration(
                          hintText: '搜索岗位',
                          prefixIcon: Icon(Icons.search, size: 18),
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Divider(height: 1),
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(child: Text('无匹配岗位'))
                          : ListView.separated(
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, i) {
                                final r = filtered[i];
                                return ListTile(
                                  title:
                                      Text(r['roleName']?.toString() ?? ''),
                                  onTap: () => Navigator.pop(ctx, r),
                                );
                              },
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
    keywordCtrl.dispose();
    if (role == null || !mounted) return;
    final row = <String, dynamic>{
      'roleId': role['roleId'],
      'roleName': role['roleName'],
      'scope': 'dept',
      'peopleList': <Map<String, dynamic>>[],
      'peopleSelected': <Map<String, dynamic>>[],
    };
    setState(() => _rows.add(row));
    // 先取角色 id，再按角色 id + 责任车间查人
    await _loadRowPeople(row);
    _notify();
  }

  Widget _rowWidget(int index) {
    final row = _rows[index];
    final selected =
        (row['peopleSelected'] as List).cast<Map<String, dynamic>>();
    final names = selected.map((e) => e['nickName']).join('、');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Text(
              row['roleName']?.toString() ?? '',
              style: const TextStyle(fontSize: 13),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: () => _selectPeople(index),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        names.isEmpty ? '请选择人' : names,
                        style: TextStyle(
                          fontSize: 13,
                          color: names.isEmpty
                              ? Colors.grey.shade500
                              : Colors.black87,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Icon(Icons.arrow_drop_down, size: 18),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: '删除该签收岗位',
            onPressed: () {
              setState(() => _rows.removeAt(index));
              _notify();
            },
            icon: const Icon(Icons.remove_circle_outline,
                color: Colors.red, size: 20),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '签收人',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        if (_loadingRoles)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        for (var i = 0; i < _rows.length; i++) _rowWidget(i),
        if (widget.deptId == null)
          Text(
            '选择责任车间后自动带出该车间签收人',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _addRow,
            icon: const Icon(Icons.add, size: 16),
            label: const Text('添加签收岗位'),
          ),
        ),
      ],
    );
  }
}
