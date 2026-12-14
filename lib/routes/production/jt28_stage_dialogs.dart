import '../../index.dart';
import 'jt28_signer_section.dart';

/// 技术科填写技术方案（状态 10：待技术科修程）
///
/// 提报时选择「安指派工」的记录会先进入技术科修程环节，
/// 技术科在手持机填写技术方案后，记录进入 20 待安指派工。
class Jt28TechSchemeDialog extends StatefulWidget {
  final Map<String, dynamic> row;
  final VoidCallback onSaved;

  const Jt28TechSchemeDialog({
    Key? key,
    required this.row,
    required this.onSaved,
  }) : super(key: key);

  @override
  State<Jt28TechSchemeDialog> createState() => _Jt28TechSchemeDialogState();
}

class _Jt28TechSchemeDialogState extends State<Jt28TechSchemeDialog> {
  final _logger = AppLogger.logger;
  late final TextEditingController _controller;
  bool _submitting = false;

  /// 签收人（仿照车间派工：默认岗位可删减，也可新增岗位）
  final List<Map<String, dynamic>> _allRoles = [];
  final List<Map<String, dynamic>> _auditRows = [];

  /// 技术科修程阶段的默认签收岗位（与 Web 端「技术科填写施修方案」一致）
  static const List<Map<String, String>> _defaultAuditConfigs = [
    {'roleName': '车间主任', 'suffix': '安指'},
    {'roleName': '中心主任', 'suffix': '指挥中心'},
    {'roleName': '副主任', 'suffix': '指挥中心'},
    {'roleName': '检修工程师', 'suffix': ''},
    {'roleName': '日计划调度', 'suffix': ''},
    {'roleName': '调度工程师', 'suffix': ''},
    {'roleName': '材料调度', 'suffix': ''},
    {'roleName': '机车生产调度', 'suffix': ''},
  ];

  String get _code => widget.row['code']?.toString() ?? '';

  String get _trainNum => widget.row['trainNum']?.toString() ?? '';
  String get _ends => widget.row['ends']?.toString() ?? '';

  @override
  void initState() {
    super.initState();
    final initText = widget.row['maintenanceNotice']?.toString() ??
        widget.row['repairScheme']?.toString() ??
        '';
    _controller = TextEditingController(text: initText);
    _loadAuditRows();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadAuditRows() async {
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
      _auditRows.clear();
      for (final cfg in _defaultAuditConfigs) {
        final role = _matchRole(cfg['roleName']!, cfg['suffix']!);
        final fallbackName = cfg['suffix']!.isEmpty
            ? cfg['roleName']!
            : '${cfg['roleName']}（${cfg['suffix']}）';
        final row = <String, dynamic>{
          'roleId': role['roleId'] ?? '',
          'roleName': role['roleName'] ?? fallbackName,
          'peopleList': <Map<String, dynamic>>[],
          'peopleSelected': <Map<String, dynamic>>[],
        };
        _auditRows.add(row);
      }
      // 先查到角色，再按角色 id 并发查人，并默认带出该角色人员（与车间派工一致）
      await Future.wait(_auditRows
          .where((row) => (row['roleId'] ?? '').toString().isNotEmpty)
          .map(_loadPeopleIntoRow));
      _logger.i('[技术科方案][签收人] 默认岗位 ${_auditRows.length} 个: '
          '${_auditRows.map((e) => e['roleName']).toList()}');
      if (mounted) setState(() {});
    } catch (e, stackTrace) {
      _logger.e('技术科方案-签收角色加载失败: $e', e, stackTrace);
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

  /// 按基础岗位名 + 括号后缀匹配角色，如「车间主任」+「安指」→ 车间主任（安指）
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

  Future<List<Map<String, dynamic>>> _loadPeople(
      Map<String, dynamic> row) async {
    final roleId = int.tryParse(row['roleId']?.toString() ?? '');
    if (roleId == null || roleId <= 0) return [];
    try {
      final result =
          await ProductApi().getUserListByRoleIdList(<int>[roleId]);
      final list =
          result['$roleId'] ?? result[roleId] ?? [];
      final out = <Map<String, dynamic>>[];
      for (final e in list) {
        if (e is Map) {
          out.add({
            'userId': e['userId'] is num
                ? (e['userId'] as num).toInt()
                : int.tryParse(e['userId']?.toString() ?? '') ?? e['userId'],
            'nickName': e['nickName']?.toString() ?? '',
            'deptId': int.tryParse(e['deptId']?.toString() ?? ''),
          });
        }
      }
      return out;
    } catch (e, stackTrace) {
      _logger.e('技术科方案-签收人加载失败: $e', e, stackTrace);
      return [];
    }
  }

  /// 按角色 id 查人，并默认全选该角色人员（仿照车间派工签收人逻辑）
  Future<void> _loadPeopleIntoRow(Map<String, dynamic> row) async {
    final people = await _loadPeople(row);
    row['peopleList'] = people;
    row['peopleSelected'] = List<Map<String, dynamic>>.from(people);
    _logger.i('[技术科方案][签收人] ${row['roleName']} '
        'roleId=${row['roleId']} 查到人员 ${people.length} 人: '
        '${people.map((e) => e['nickName']).toList()}');
    if (mounted) setState(() {});
  }

  Future<void> _selectPeople(int index) async {
    final row = _auditRows[index];
    if ((row['roleId'] ?? '').toString().isEmpty) {
      showToast('该岗位未匹配到角色，请删除后重新添加');
      return;
    }
    var people = (row['peopleList'] as List).cast<Map<String, dynamic>>();
    if (people.isEmpty) {
      people = await _loadPeople(row);
      if (!mounted) return;
      setState(() => row['peopleList'] = people);
    }
    if (people.isEmpty) {
      showToast('该岗位暂无可选人员');
      return;
    }
    final selected = await _pickPeople(
      row['roleName']?.toString() ?? '选择签收人',
      people,
      (row['peopleSelected'] as List).cast<Map<String, dynamic>>(),
    );
    if (selected != null && mounted) {
      setState(() => row['peopleSelected'] = selected);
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
                          final key = '${p['userId']}';
                          return CheckboxListTile(
                            value: chosen.contains(key),
                            title: Text(p['nickName']?.toString() ?? ''),
                            onChanged: (v) {
                              setSheetState(() {
                                if (v == true) {
                                  chosen.add(key);
                                } else {
                                  chosen.remove(key);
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
                                final list = people
                                    .where((e) => chosen
                                        .contains('${e['userId']}'))
                                    .toList();
                                Navigator.pop(ctx, list);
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

  Future<void> _addAuditRow() async {
    final used = _auditRows.map((e) => '${e['roleId']}').toSet();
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
      'peopleList': <Map<String, dynamic>>[],
      'peopleSelected': <Map<String, dynamic>>[],
    };
    setState(() => _auditRows.add(row));
    // 新增岗位同样先取角色 id，再按角色 id 查人并默认带出
    await _loadPeopleIntoRow(row);
  }

  Widget _auditRow(int index) {
    final row = _auditRows[index];
    final selected =
        (row['peopleSelected'] as List).cast<Map<String, dynamic>>();
    final names = selected.map((e) => e['nickName']).join('、');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 108,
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
            onPressed: () => setState(() => _auditRows.removeAt(index)),
            icon: const Icon(Icons.remove_circle_outline,
                color: Colors.red, size: 20),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      showToast('请填写技术方案');
      return;
    }
    if (_auditRows.isEmpty) {
      showToast('签收人不能为空');
      return;
    }
    for (final row in _auditRows) {
      final selected = row['peopleSelected'] as List? ?? [];
      if (selected.isEmpty) {
        showToast('${row['roleName'] ?? '签收人'}不能为空');
        return;
      }
    }

    // 组装签收人通知（与车间派工保持一致）
    final shuntingNoticeList = <Map<String, dynamic>>[];
    final noticedUserIds = <String>{};
    for (final row in _auditRows) {
      final selected = (row['peopleSelected'] as List? ?? []);
      for (final p in selected) {
        if (p is! Map) continue;
        final uid = '${p['userId']}';
        if (!noticedUserIds.add(uid)) continue;
        shuntingNoticeList.add({
          'auditDeptId': p['deptId'],
          'auditUserId': p['userId'],
          'auditUserName': p['nickName'] ?? '',
          'shuntingCode': _code,
          'shuntingType': 20,
          'status': 0,
          'content': '$_trainNum$_ends技术科已填写技术方案，请安指派工',
        });
      }
    }

    setState(() => _submitting = true);
    SmartDialog.showLoading(msg: '保存中');
    try {
      final body = <String, dynamic>{
        'code': _code,
        'maintenanceNotice': text,
        'shuntingNoticeList': shuntingNoticeList,
      };
      _logger.i('[技术科方案][REQ] $body');
      final res = await ProductApi().updateUserId(body);
      _logger.i('[技术科方案][RESP] $res');
      SmartDialog.dismiss(status: SmartStatus.loading);
      if (!mounted) return;
      if (_isSuccess(res)) {
        showToast('技术方案保存成功');
        Navigator.pop(context);
        widget.onSaved();
      } else {
        showToast('保存失败: ${_resMsg(res)}');
      }
    } catch (e, stackTrace) {
      SmartDialog.dismiss(status: SmartStatus.loading);
      _logger.e('技术科方案保存失败: $e', e, stackTrace);
      showToast('保存失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  bool _isSuccess(dynamic res) {
    if (res is! Map) return true;
    final code = res['code']?.toString();
    return code == null ||
        code.isEmpty ||
        code.toLowerCase().startsWith('s_') ||
        code == '200';
  }

  String _resMsg(dynamic res) {
    if (res is Map) {
      final msg = res['message']?.toString();
      if (msg != null && msg.isNotEmpty) return msg;
      return res['code']?.toString() ?? '未知错误';
    }
    return '未知错误';
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: Container(
        constraints: const BoxConstraints(maxHeight: 560),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: const [
                Icon(Icons.edit_note, color: Color(0xFF1E40AF)),
                SizedBox(width: 6),
                Text(
                  '填写技术方案',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '责任车间由安指在下一步指定',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _controller,
                      maxLines: 8,
                      maxLength: 500,
                      decoration: const InputDecoration(
                        hintText: '请输入技术方案，不能为空',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '签收人',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    for (var i = 0; i < _auditRows.length; i++)
                      _auditRow(i),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _addAuditRow,
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('添加签收岗位'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _submitting
                        ? null
                        : () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _submitting ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1E40AF),
                      foregroundColor: Colors.white,
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('保存'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 安指派工（状态 20：待安指派工）
///
/// 安指在手持机指定责任车间、完成工序节点和排程节点，
/// 保存后记录进入 40 待车间派工。
class Jt28AnzhiDialog extends StatefulWidget {
  final Map<String, dynamic> row;
  final VoidCallback onSaved;

  const Jt28AnzhiDialog({
    Key? key,
    required this.row,
    required this.onSaved,
  }) : super(key: key);

  @override
  State<Jt28AnzhiDialog> createState() => _Jt28AnzhiDialogState();
}

class _Jt28AnzhiDialogState extends State<Jt28AnzhiDialog> {
  final _logger = AppLogger.logger;

  List<Map<String, dynamic>> _workshopList = [];
  List<Map<String, dynamic>> _mainNodeList = [];
  List<Map<String, dynamic>> _scheduleNodeList = [];

  Map<String, dynamic>? _selectedDept;
  Map<String, dynamic>? _selectedMainNode;
  Map<String, dynamic>? _selectedScheduleNode;

  bool _loading = true;
  bool _submitting = false;

  /// 签收人（生产副主任、车间调度随责任车间变化，可增减）
  List<Map<String, dynamic>> _signers = [];

  String get _code => widget.row['code']?.toString() ?? '';
  String get _trainNum => widget.row['trainNum']?.toString() ?? '';
  String get _ends => widget.row['ends']?.toString() ?? '';
  int? get _deptId =>
      int.tryParse('${_selectedDept?['deptId'] ?? ''}');
  String get _procCode =>
      (widget.row['repairProcCode'] ?? widget.row['procCode'] ?? '').toString();

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await Future.wait([_loadWorkshops(), _loadMainNodes()]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadWorkshops() async {
    try {
      final res = await ProductApi().getDeptTreeByParentIdList(
        queryParametrs: {'parentIdList': 101},
      );
      final list = <Map<String, dynamic>>[];
      if (res is List && res.isNotEmpty) {
        final children = res[0]['children'];
        if (children is List) {
          for (final e in children) {
            if (e is Map) list.add(Map<String, dynamic>.from(e));
          }
        }
      }
      _workshopList = list;
      _logger.i('[安指派工] 责任车间 ${list.length} 个: '
          '${list.map((e) => e['deptName']).toList()}');
    } catch (e, stackTrace) {
      _logger.e('安指派工-责任车间加载失败: $e', e, stackTrace);
    }
  }

  Future<void> _loadMainNodes() async {
    try {
      final query = <String, dynamic>{'pageNum': 0, 'pageSize': 0};
      if (_procCode.isNotEmpty) query['repairProcCode'] = _procCode;
      final r = await ProductApi().getRepairMainNodeAll(queryParametrs: query);
      var rows = r.toMapList();
      if (_procCode.isNotEmpty) {
        rows = rows.where((e) {
          final v = (e['repairProcCode'] ?? '').toString().trim();
          return v.isEmpty || v == _procCode;
        }).toList();
      }
      _mainNodeList = rows
          .map((e) => {
                'code': (e['code'] ?? e['nodeCode'] ?? '').toString(),
                'name': (e['name'] ?? e['nodeName'] ?? '').toString(),
              })
          .where((e) => (e['name'] ?? '').toString().isNotEmpty)
          .toList();
      _logger.i('[安指派工] 完成工序节点 ${_mainNodeList.length} 个');
    } catch (e, stackTrace) {
      _logger.e('安指派工-工序节点加载失败: $e', e, stackTrace);
    }
  }

  Future<void> _loadScheduleNodes(String mainNodeCode) async {
    try {
      final query = <String, dynamic>{'pageNum': 0, 'pageSize': 0};
      if (_procCode.isNotEmpty) {
        query['procCode'] = _procCode;
        query['repairProcCode'] = _procCode;
      }
      if (mainNodeCode.isNotEmpty) {
        query['repairMainNodeCode'] = mainNodeCode;
      }
      final list = await ProductApi()
          .getTemplateNodeByProcCodeAndMainNodeCode(queryParametrs: query);
      String pick(Map<String, dynamic> e, List<String> keys) {
        for (final k in keys) {
          final v = e[k]?.toString().trim() ?? '';
          if (v.isNotEmpty) return v;
        }
        return '';
      }

      _scheduleNodeList = list
          .map((e) => {
                // 排程节点统一取 nodeCode，提交时放在 scheduleNodeCode 字段
                'code': pick(e, ['nodeCode', 'scheduleNodeCode', 'code', 'id']),
                'name': pick(
                    e, ['scheduleNodeName', 'name', 'displayText', 'nodeName']),
              })
          .where((e) => (e['name'] ?? '').toString().isNotEmpty)
          .toList();
      _logger.i('[安指派工] 排程节点 ${_scheduleNodeList.length} 个');
    } catch (e, stackTrace) {
      _logger.e('安指派工-排程节点加载失败: $e', e, stackTrace);
    }
  }

  Future<Map<String, dynamic>?> _pickFromList({
    required String title,
    required List<Map<String, dynamic>> items,
    required String labelKey,
  }) {
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.6,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: items.isEmpty
                      ? const Center(child: Text('暂无可选数据'))
                      : ListView.separated(
                          itemCount: items.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final item = items[i];
                            return ListTile(
                              title: Text(
                                item[labelKey]?.toString() ?? '',
                                style: const TextStyle(fontSize: 14),
                              ),
                              onTap: () => Navigator.pop(ctx, item),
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
  }

  Future<void> _submit() async {
    if (_selectedDept == null) {
      showToast('请选择责任车间');
      return;
    }
    if (_selectedMainNode == null) {
      showToast('请选择完成工序节点');
      return;
    }
    if (_selectedScheduleNode == null) {
      showToast('请选择排程节点');
      return;
    }
    if (_signers.isEmpty) {
      showToast('签收人不能为空');
      return;
    }
    setState(() => _submitting = true);
    SmartDialog.showLoading(msg: '保存中');
    try {
      _logger.i('[安指派工][节点] 完成工序节点='
          '${_selectedMainNode!['code']}/${_selectedMainNode!['name']} '
          '排程节点(nodeCode)='
          '${_selectedScheduleNode!['code']}/${_selectedScheduleNode!['name']} '
          '责任车间=$_deptId');
      final body = <String, dynamic>{
        'code': _code,
        'deptId': _selectedDept!['deptId'],
        'deptName': _selectedDept!['deptName'],
        'mainProcessPoint': _selectedMainNode!['code'],
        'processMainNode': _selectedMainNode!['name'],
        'scheduleNodeCode': _selectedScheduleNode!['code'],
        'scheduleNodeName': _selectedScheduleNode!['name'],
        'shuntingNoticeList': _signers
            .map((p) => {
                  'auditDeptId': p['auditDeptId'] ?? _deptId,
                  'auditUserId': p['auditUserId'],
                  'auditUserName': p['auditUserName'] ?? '',
                  'shuntingCode': _code,
                  'shuntingType': 20,
                  'status': 0,
                  'content': '$_trainNum$_ends安指派工完成，请车间派工',
                })
            .toList(),
      };
      _logger.i('[安指派工][REQ] $body');
      final res = await ProductApi().updateUserId(body);
      _logger.i('[安指派工][RESP] $res');
      SmartDialog.dismiss(status: SmartStatus.loading);
      if (!mounted) return;
      if (_isSuccess(res)) {
        showToast('安指派工成功');
        Navigator.pop(context);
        widget.onSaved();
      } else {
        showToast('保存失败: ${_resMsg(res)}');
      }
    } catch (e, stackTrace) {
      SmartDialog.dismiss(status: SmartStatus.loading);
      _logger.e('安指派工保存失败: $e', e, stackTrace);
      showToast('保存失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  bool _isSuccess(dynamic res) {
    if (res is! Map) return true;
    final code = res['code']?.toString();
    return code == null ||
        code.isEmpty ||
        code.toLowerCase().startsWith('s_') ||
        code == '200';
  }

  String _resMsg(dynamic res) {
    if (res is Map) {
      final msg = res['message']?.toString();
      if (msg != null && msg.isNotEmpty) return msg;
      return res['code']?.toString() ?? '未知错误';
    }
    return '未知错误';
  }

  Widget _field(String label, String value, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 100,
              child: Text(label, style: const TextStyle(fontSize: 14)),
            ),
            Expanded(
              child: Text(
                value.isEmpty ? '请选择' : value,
                style: TextStyle(
                  fontSize: 14,
                  color: value.isEmpty ? Colors.grey.shade500 : Colors.black87,
                ),
              ),
            ),
            const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: Container(
        constraints: const BoxConstraints(maxHeight: 620),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: _loading
            ? const SizedBox(
                height: 160,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: const [
                      Icon(Icons.account_tree, color: Color(0xFF1E40AF)),
                      SizedBox(width: 6),
                      Text(
                        '安指派工',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '指定责任车间和完成节点后，记录进入待车间派工',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                  const Divider(height: 20),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          _field(
                            '责任车间',
                            _selectedDept?['deptName']?.toString() ?? '',
                            () async {
                              final v = await _pickFromList(
                                title: '选择责任车间',
                                items: _workshopList,
                                labelKey: 'deptName',
                              );
                              if (v != null && mounted) {
                                setState(() => _selectedDept = v);
                              }
                            },
                          ),
                          _field(
                            '完成工序节点',
                            _selectedMainNode?['name']?.toString() ?? '',
                            () async {
                              final v = await _pickFromList(
                                title: '选择完成工序节点',
                                items: _mainNodeList,
                                labelKey: 'name',
                              );
                              if (v != null && mounted) {
                                setState(() {
                                  _selectedMainNode = v;
                                  _selectedScheduleNode = null;
                                  _scheduleNodeList = [];
                                });
                                await _loadScheduleNodes(
                                    v['code']?.toString() ?? '');
                                if (mounted) setState(() {});
                              }
                            },
                          ),
                          _field(
                            '排程节点',
                            _selectedScheduleNode?['name']?.toString() ?? '',
                            () async {
                              if (_selectedMainNode == null) {
                                showToast('请先选择完成工序节点');
                                return;
                              }
                              if (_scheduleNodeList.isEmpty) {
                                await _loadScheduleNodes(
                                    _selectedMainNode?['code']?.toString() ??
                                        '');
                                if (!mounted) return;
                                setState(() {});
                              }
                              final v = await _pickFromList(
                                title: '选择排程节点',
                                items: _scheduleNodeList,
                                labelKey: 'name',
                              );
                              if (v != null && mounted) {
                                setState(() => _selectedScheduleNode = v);
                              }
                            },
                          ),
                          const SizedBox(height: 8),
                          const Divider(height: 1),
                          const SizedBox(height: 8),
                          // 签收人：生产副主任、车间调度，随责任车间变化，可增减
                          Jt28SignerSection(
                            defaultRoles: const [
                              {'roleName': '生产副主任', 'suffix': ''},
                              {'roleName': '车间调度', 'suffix': ''},
                            ],
                            deptId: _deptId,
                            logTag: '安指派工',
                            onChanged: (list) => _signers = list,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _submitting
                              ? null
                              : () => Navigator.pop(context),
                          child: const Text('取消'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: _submitting ? null : _submit,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF1E40AF),
                            foregroundColor: Colors.white,
                          ),
                          child: _submitting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('保存'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

/// 自检自修：派互检 / 专检
///
/// 自检自修跳过车间派工，施修人本人在这里指定互检人、专检人。
class Jt28InspectionAssignDialog extends StatefulWidget {
  final Map<String, dynamic> row;
  final VoidCallback onSaved;

  const Jt28InspectionAssignDialog({
    Key? key,
    required this.row,
    required this.onSaved,
  }) : super(key: key);

  @override
  State<Jt28InspectionAssignDialog> createState() =>
      _Jt28InspectionAssignDialogState();
}

class _Jt28InspectionAssignDialogState
    extends State<Jt28InspectionAssignDialog> {
  final _logger = AppLogger.logger;

  final List<Map<String, dynamic>> _mutualCandidates = [];
  final List<Map<String, dynamic>> _specialCandidates = [];
  Map<String, dynamic>? _mutualPerson;
  Map<String, dynamic>? _specialPerson;

  /// 签收人（工长/副工长按班组，车间主任/生产副主任按责任车间）
  List<Map<String, dynamic>> _signers = [];

  bool _loading = true;
  bool _submitting = false;

  String get _code => widget.row['code']?.toString() ?? '';
  String get _riskLevel => widget.row['riskLevel']?.toString() ?? '';
  String get _trainNum => widget.row['trainNum']?.toString() ?? '';
  String get _ends => widget.row['ends']?.toString() ?? '';
  int? get _deptId => int.tryParse('${widget.row['deptId'] ?? ''}');
  int? get _teamId => int.tryParse('${widget.row['team'] ?? ''}');

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _mutualPerson = _readPerson(
      widget.row['mutualInspectionPersonnel'],
      widget.row['mutualName']?.toString() ?? '',
    );
    _specialPerson = _readPerson(
      widget.row['specialInspectionPersonnel'],
      widget.row['specialName']?.toString() ?? '',
    );
    if (_deptId != null && _riskLevel.isNotEmpty) {
      await Future.wait([
        _fetch(isSpecialCheck: false, target: _mutualCandidates),
        _fetch(isSpecialCheck: true, target: _specialCandidates),
      ]);
    }
    if (mounted) setState(() => _loading = false);
  }

  Map<String, dynamic>? _readPerson(dynamic id, String name) {
    if (id == null || name.isEmpty) return null;
    final uid = id is num ? id.toInt() : int.tryParse('$id');
    if (uid == null) return null;
    return {'userId': uid, 'nickName': name};
  }

  Future<void> _fetch({
    required bool isSpecialCheck,
    required List<Map<String, dynamic>> target,
  }) async {
    try {
      final res = await ProductApi().getUserListByPostAndDeptId(
        queryParametrs: {
          'riskLevel': _riskLevel,
          'deptId': _deptId,
          'isSpecialCheck': isSpecialCheck,
        },
      );
      final list =
          res is List ? res : (res is Map && res['rows'] is List ? res['rows'] : []);
      target.clear();
      for (final e in list) {
        if (e is Map) {
          target.add({
            'userId': e['userId'] is num
                ? (e['userId'] as num).toInt()
                : int.tryParse('${e['userId'] ?? ''}') ?? e['userId'],
            'nickName': e['nickName']?.toString() ?? '',
          });
        }
      }
    } catch (e, stackTrace) {
      _logger.e('自检自修-互检专检人员加载失败: $e', e, stackTrace);
    }
  }

  Future<void> _pickPerson({
    required String title,
    required List<Map<String, dynamic>> people,
    required void Function(Map<String, dynamic>?) onPicked,
  }) async {
    if (people.isEmpty) {
      showToast('暂无可选人员');
      return;
    }
    final v = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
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
                  child: ListView.separated(
                    itemCount: people.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final p = people[i];
                      return ListTile(
                        title: Text(p['nickName']?.toString() ?? ''),
                        onTap: () => Navigator.pop(ctx, p),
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
    if (v != null && mounted) {
      setState(() => onPicked(v));
    }
  }

  Future<void> _submit() async {
    if (_mutualPerson == null) {
      showToast('请选择互检人');
      return;
    }
    if (_specialPerson == null) {
      showToast('请选择专检人');
      return;
    }
    if (_signers.isEmpty) {
      showToast('签收人不能为空');
      return;
    }
    setState(() => _submitting = true);
    SmartDialog.showLoading(msg: '保存中');
    try {
      final body = <String, dynamic>{
        'code': _code,
        'mutualInspectionPersonnel': _mutualPerson!['userId'],
        'mutualName': _mutualPerson!['nickName'],
        'specialInspectionPersonnel': _specialPerson!['userId'],
        'specialName': _specialPerson!['nickName'],
        'shuntingNoticeList': _signers
            .map((p) => {
                  'auditDeptId': p['auditDeptId'] ?? _deptId,
                  'auditUserId': p['auditUserId'],
                  'auditUserName': p['auditUserName'] ?? '',
                  'shuntingCode': _code,
                  'shuntingType': 20,
                  'status': 0,
                  'content': '$_trainNum$_ends自检自修已派互检专检，请签收',
                })
            .toList(),
      };
      _logger.i('[自检自修][派互检专检][REQ] $body');
      final res = await ProductApi().updateUserId(body);
      _logger.i('[自检自修][派互检专检][RESP] $res');
      SmartDialog.dismiss(status: SmartStatus.loading);
      if (!mounted) return;
      final ok = res is! Map ||
          (res['code']?.toString().toLowerCase().startsWith('s_') ?? false) ||
          res['code']?.toString() == '200' ||
          (res['code']?.toString().isEmpty ?? true);
      if (ok) {
        showToast('互检/专检人员已保存');
        Navigator.pop(context);
        widget.onSaved();
      } else {
        showToast('保存失败: ${res['message'] ?? res['code'] ?? '未知错误'}');
      }
    } catch (e, stackTrace) {
      SmartDialog.dismiss(status: SmartStatus.loading);
      _logger.e('自检自修-派互检专检失败: $e', e, stackTrace);
      showToast('保存失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _personField({
    required String label,
    required Map<String, dynamic>? person,
    required List<Map<String, dynamic>> people,
    required void Function(Map<String, dynamic>?) onPicked,
  }) {
    final name = person?['nickName']?.toString() ?? '';
    return InkWell(
      onTap: () => _pickPerson(
        title: '选择$label',
        people: people,
        onPicked: onPicked,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 80,
              child: Text(label, style: const TextStyle(fontSize: 14)),
            ),
            Expanded(
              child: Text(
                name.isEmpty ? '请选择' : name,
                style: TextStyle(
                  fontSize: 14,
                  color: name.isEmpty ? Colors.grey.shade500 : Colors.black87,
                ),
              ),
            ),
            const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: Container(
        constraints: const BoxConstraints(maxHeight: 620),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: _loading
            ? const SizedBox(
                height: 160,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: const [
                      Icon(Icons.fact_check, color: Color(0xFF0F766E)),
                      SizedBox(width: 6),
                      Text(
                        '派互检 / 专检',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '自检自修由施修人本人指定互检人和专检人',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                  const Divider(height: 20),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _personField(
                            label: '互检人',
                            person: _mutualPerson,
                            people: _mutualCandidates,
                            onPicked: (p) => _mutualPerson = p,
                          ),
                          _personField(
                            label: '专检人',
                            person: _specialPerson,
                            people: _specialCandidates,
                            onPicked: (p) => _specialPerson = p,
                          ),
                          const Divider(height: 1),
                          const SizedBox(height: 10),
                          // 签收人：工长/副工长按班组，车间主任/生产副主任按责任车间
                          Jt28SignerSection(
                            defaultRoles: const [
                              {'roleName': '工长', 'suffix': '', 'scope': 'team'},
                              {'roleName': '副工长', 'suffix': '', 'scope': 'team'},
                              {'roleName': '车间主任', 'suffix': '', 'scope': 'dept'},
                              {'roleName': '生产副主任', 'suffix': '', 'scope': 'dept'},
                            ],
                            deptId: _deptId,
                            teamDeptId: _teamId,
                            logTag: '自检自修',
                            onChanged: (list) => _signers = list,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _submitting
                              ? null
                              : () => Navigator.pop(context),
                          child: const Text('取消'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: _submitting ? null : _submit,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F766E),
                            foregroundColor: Colors.white,
                          ),
                          child: _submitting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('保存'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
