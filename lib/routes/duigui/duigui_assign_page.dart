import '../../index.dart';
import '../../models/duigui/dg_models.dart';
import 'widgets/duigui_widgets.dart';

/// 手持端派工（P2）
///
/// 工艺写实按 craftGroupId 派工（assign/craftSave），普通对规按 planItemIds 派工（assign/save）。
/// 后端为“整批重设”：提交的条目会替换该计划全部派工，未提交的目录/项点变为未派工。
class DuiguiAssignPage extends StatefulWidget {
  const DuiguiAssignPage({
    super.key,
    required this.planId,
    this.planName = '',
    this.planItems = const [],
    this.deadline = '',
  });

  final String planId;
  final String planName;
  final List<Map<String, dynamic>> planItems;
  final String deadline;

  @override
  State<DuiguiAssignPage> createState() => _DuiguiAssignPageState();
}

class _DuiguiAssignPageState extends State<DuiguiAssignPage> {
  final _logger = AppLogger.logger;

  bool _loading = true;
  bool _submitting = false;
  String? _error;

  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _crafts = [];
  List<Map<String, dynamic>> _progress = [];
  bool _isCraft = false;

  final Set<String> _selectedIds = <String>{};

  /// 待提交的派工行：{userId,userName,deptId,deptName,ids:[...]}
  final List<Map<String, dynamic>> _pending = [];

  Set<String> get _pendingIds {
    final set = <String>{};
    for (final p in _pending) {
      set.addAll((p['ids'] as List).cast<String>());
    }
    return set;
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
      final progress = await DuiguiApi().assignProgress(widget.planId);
      var items = widget.planItems;
      if (items.isEmpty) {
        items = await DuiguiApi().taskItems(planId: widget.planId);
      }
      final isCraft = items.any((e) => dgText(e, ['sourceType']) == 'CRAFT');
      List<Map<String, dynamic>> crafts = [];
      if (isCraft) {
        crafts = await DuiguiApi().assignCraftList(widget.planId);
      }
      if (!mounted) return;
      setState(() {
        _progress = progress;
        _items = items;
        _isCraft = isCraft;
        _crafts = crafts;
        _loading = false;
      });
    } on DgBizException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      _logger.e('[对规派工] 加载失败 $e');
      if (!mounted) return;
      setState(() {
        _error = '加载失败，请检查网络后重试';
        _loading = false;
      });
    }
  }

  void _toggle(String id) {
    if (_pendingIds.contains(id)) return;
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _toggleGroup(List<String> ids, bool select) {
    final pendingIds = _pendingIds;
    setState(() {
      for (final id in ids) {
        if (pendingIds.contains(id)) continue;
        if (select) {
          _selectedIds.add(id);
        } else {
          _selectedIds.remove(id);
        }
      }
    });
  }

  Future<void> _pickUserForSelection() async {
    if (_selectedIds.isEmpty) {
      showToast('请先勾选要派工的${_isCraft ? '工艺目录' : '项点'}');
      return;
    }
    final user = await _showUserPicker();
    if (user == null) return;
    setState(() {
      _pending.add({
        'userId': user['userId'],
        'userName': user['userName'],
        'deptId': user['deptId'],
        'deptName': user['deptName'],
        'ids': _selectedIds.toList(),
      });
      _selectedIds.clear();
    });
  }

  Future<Map<String, dynamic>?> _showUserPicker() async {
    List<Map<String, dynamic>> level = [];
    final List<Map<String, dynamic>> pathStack = [];
    List<Map<String, dynamic>> users = [];
    bool loading = true;
    bool loadingUsers = false;
    bool rootRequested = false;
    String currentName = '';
    String currentDeptId = '';

    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> loadRoot() async {
              setSheetState(() => loading = true);
              try {
                final raw = await JtApi().getUserDeptree();
                level = _extractDeptTree(raw);
              } catch (e) {
                _logger.e('[对规派工] 部门树加载失败 $e');
                level = [];
              }
              if (ctx.mounted) setSheetState(() => loading = false);
            }

            Future<void> openDept(Map<String, dynamic> dept) async {
              final name = dgText(dept, ['name', 'deptName'], fallback: '未命名');
              final deptId = dept['id'] ?? dept['deptId'] ?? '';
              final children = dgMapList(dept['children']);
              if (children.isNotEmpty) {
                pathStack.add({
                  'level': level,
                  'name': currentName,
                  'deptId': currentDeptId,
                });
                setSheetState(() {
                  level = children;
                  currentName = name;
                  currentDeptId = '$deptId';
                  users = [];
                });
                return;
              }
              setSheetState(() {
                currentName = name;
                currentDeptId = '$deptId';
                loadingUsers = true;
                users = [];
              });
              try {
                final res = await JtApi().getUserList(
                  queryParametrs: {
                    'pageNum': 0,
                    'pageSize': 0,
                    'deptId': deptId,
                  },
                );
                final list = res is Map
                    ? dgMapList(res['rows'] ?? res['data'])
                    : dgMapList(res);
                if (ctx.mounted) setSheetState(() => users = list);
              } catch (e) {
                _logger.e('[对规派工] 人员加载失败 $e');
              } finally {
                if (ctx.mounted) setSheetState(() => loadingUsers = false);
              }
            }

            if (!rootRequested) {
              rootRequested = true;
              WidgetsBinding.instance.addPostFrameCallback((_) => loadRoot());
            }

            Widget content;
            if (loading) {
              content = const Center(child: CircularProgressIndicator());
            } else if (loadingUsers) {
              content = const Center(child: CircularProgressIndicator());
            } else if (users.isNotEmpty) {
              content = ListView(
                children: users.map((u) {
                  final name = dgText(
                    u,
                    ['nickName', 'userName', 'name'],
                    fallback: '未命名',
                  );
                  final userId = u['userId'] ?? u['id'] ?? '';
                  return ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: kDgPrimary.withOpacity(0.12),
                      child: Text(
                        name.isEmpty ? '?' : name.substring(name.length - 1),
                        style: const TextStyle(
                          fontSize: 12,
                          color: kDgPrimary,
                        ),
                      ),
                    ),
                    title: Text(
                      name,
                      style: const TextStyle(fontSize: 14),
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop({
                        'userId': userId,
                        'userName': name,
                        'deptId': currentDeptId,
                        'deptName': currentName,
                      });
                    },
                  );
                }).toList(),
              );
            } else if (level.isNotEmpty) {
              content = ListView(
                children: level.map((dept) {
                  final name = dgText(
                    dept,
                    ['name', 'deptName'],
                    fallback: '未命名',
                  );
                  final hasChildren = dgMapList(dept['children']).isNotEmpty;
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      hasChildren
                          ? Icons.apartment_outlined
                          : Icons.groups_outlined,
                      size: 20,
                      color: kDgPrimary,
                    ),
                    title: Text(
                      name,
                      style: const TextStyle(fontSize: 14),
                    ),
                    trailing: const Icon(Icons.chevron_right, size: 18),
                    onTap: () => openDept(dept),
                  );
                }).toList(),
              );
            } else {
              content = const DgEmptyState(
                text: '暂无可选部门/人员',
                icon: Icons.people_outline,
              );
            }

            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.72,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 6, 6),
                    child: Row(
                      children: [
                        if (pathStack.isNotEmpty)
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            onPressed: () {
                              setSheetState(() {
                                final prev = pathStack.removeLast();
                                level =
                                    (prev['level'] as List).cast<Map<String, dynamic>>();
                                currentName = prev['name']?.toString() ?? '';
                                currentDeptId = prev['deptId']?.toString() ?? '';
                                users = [];
                              });
                            },
                            icon: const Icon(Icons.arrow_back_ios_new, size: 16),
                          ),
                        Expanded(
                          child: Text(
                            currentName.isEmpty
                                ? '选择检查人'
                                : '选择检查人 · $currentName',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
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
                  ),
                  const Divider(height: 1),
                  Expanded(child: content),
                ],
              ),
            );
          },
        );
      },
    );
  }

  List<Map<String, dynamic>> _extractDeptTree(dynamic raw) {
    List tree = [];
    if (raw is List && raw.isNotEmpty) {
      final first = raw[0];
      if (first is Map && first['children'] is List) {
        final level1 = first['children'] as List;
        if (level1.isNotEmpty &&
            level1.first is Map &&
            level1.first['children'] is List) {
          tree = level1.first['children'] as List;
        } else {
          tree = level1;
        }
      } else {
        tree = raw;
      }
    } else if (raw is Map) {
      tree = (raw['children'] ?? raw['data'] ?? []) as List;
    }
    return dgMapList(tree);
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_pending.isEmpty) {
      showToast('请先勾选${_isCraft ? '工艺目录' : '项点'}并选择检查人');
      return;
    }
    final totalCount = _isCraft ? _crafts.length : _items.length;
    final assignedCount = _pendingIds.length;
    final rest = totalCount - assignedCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认派工'),
        content: Text(
          '后端派工为整批重设：本次提交后，'
          '${rest > 0 ? '未包含的 $rest 个${_isCraft ? '目录' : '项点'}将变为未派工' : '该计划派工将以此为准'}。\n'
          '是否继续？',
          style: const TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认提交'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _submitting = true);
    SmartDialog.showLoading(msg: '正在提交派工...');
    try {
      Map<String, dynamic> result;
      if (_isCraft) {
        final assigns = <Map<String, dynamic>>[];
        for (final p in _pending) {
          for (final id in (p['ids'] as List).cast<String>()) {
            assigns.add({
              'craftGroupId': id,
              'userId': p['userId'],
              'userName': p['userName'],
              'deptId': p['deptId'],
              'deptName': p['deptName'],
              'role': 'MAIN',
              if (widget.deadline.isNotEmpty) 'deadline': widget.deadline,
            });
          }
        }
        result = await DuiguiApi().assignCraftSave(
          planId: widget.planId,
          assigns: assigns,
        );
      } else {
        final assigns = _pending.map((p) {
          return <String, dynamic>{
            'userId': p['userId'],
            'userName': p['userName'],
            'deptId': p['deptId'],
            'deptName': p['deptName'],
            'role': 'MAIN',
            'planItemIds': (p['ids'] as List).cast<String>(),
            if (widget.deadline.isNotEmpty) 'deadline': widget.deadline,
          };
        }).toList();
        result = await DuiguiApi().assignSave(
          planId: widget.planId,
          assigns: assigns,
        );
      }
      _logger.i('[对规派工] 提交成功 $result');
      SmartDialog.dismiss();
      if (!mounted) return;
      showToast('派工已更新，检查人需重新接收');
      Navigator.pop(context, true);
    } on DgBizException catch (e) {
      SmartDialog.dismiss();
      if (mounted) showToast(e.message);
    } catch (e) {
      SmartDialog.dismiss();
      _logger.e('[对规派工] 提交失败 $e');
      if (mounted) showToast('派工提交失败，请检查网络');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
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
          '对规派工',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      body: _buildBody(),
      bottomNavigationBar: _loading || _error != null ? null : _buildBottomBar(),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return DgErrorState(message: _error!, onRetry: _load);
    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 20),
      children: [
        _buildWarningCard(),
        _buildProgressCard(),
        if (_pending.isNotEmpty) _buildPendingCard(),
        _buildSelectionCard(),
      ],
    );
  }

  Widget _buildWarningCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 16, color: Color(0xFFB45309)),
          SizedBox(width: 6),
          Expanded(
            child: Text(
              '派工为整批重设：本次提交会覆盖该计划全部派工，未包含的目录/项点将变为未派工。',
              style: TextStyle(fontSize: 12, height: 1.5, color: Color(0xFF92400E)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressCard() {
    if (_progress.isEmpty) {
      return const DgSectionCard(
        title: '当前派工进度',
        icon: Icons.groups_2_outlined,
        child: Text(
          '暂无派工记录',
          style: TextStyle(fontSize: 12.5, color: kDgSub),
        ),
      );
    }
    return DgSectionCard(
      title: '当前派工进度',
      icon: Icons.groups_2_outlined,
      child: Column(
        children: _progress.map((p) {
          final name = dgText(p, ['userName'], fallback: '未知人员');
          final dept = dgText(p, ['deptName']);
          final push = dgText(p, ['pushStatus']);
          final assigned = dgInt(p, ['assigned']) ?? 0;
          final finished = dgInt(p, ['finished']) ?? 0;
          final received = push == DgPushStatus.received;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: kDgTitle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          DgStatusBadge(
                            text: received ? '已接收' : '待接收',
                            color: received
                                ? const Color(0xFF16A34A)
                                : const Color(0xFFD97706),
                          ),
                        ],
                      ),
                      if (dept.isNotEmpty)
                        Text(
                          dept,
                          style: const TextStyle(fontSize: 11, color: kDgSub),
                        ),
                    ],
                  ),
                ),
                Text(
                  '$finished / $assigned',
                  style: const TextStyle(fontSize: 12, color: kDgSub),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildPendingCard() {
    return DgSectionCard(
      title: '本次派工（${_pending.length} 人）',
      icon: Icons.playlist_add_check_outlined,
      accent: const Color(0xFF16A34A),
      child: Column(
        children: _pending.asMap().entries.map((entry) {
          final index = entry.key;
          final p = entry.value;
          final ids = (p['ids'] as List).cast<String>();
          return Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${p['userName']}${dgText(p, ['deptName']).isEmpty ? '' : ' · ${p['deptName']}'}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: kDgTitle,
                        ),
                      ),
                      Text(
                        '${ids.length} 个${_isCraft ? '工艺目录' : '项点'}',
                        style: const TextStyle(fontSize: 11, color: kDgSub),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  onPressed: () => setState(() => _pending.removeAt(index)),
                  icon: const Icon(Icons.delete_outline,
                      size: 18, color: Color(0xFFDC2626)),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSelectionCard() {
    if (_isCraft) return _buildCraftSelection();
    return _buildItemSelection();
  }

  Widget _buildCraftSelection() {
    if (_crafts.isEmpty) {
      return const DgSectionCard(
        title: '选择工艺目录',
        icon: Icons.folder_open_outlined,
        child: Text(
          '暂无可派工的工艺目录',
          style: TextStyle(fontSize: 12.5, color: kDgSub),
        ),
      );
    }
    return DgSectionCard(
      title: '选择工艺目录',
      icon: Icons.folder_open_outlined,
      child: Column(
        children: _crafts.map((craft) {
          final id = dgText(craft, ['craftGroupId']);
          final name = dgText(craft, ['craftName'], fallback: '未命名工艺');
          final meta = [
            dgText(craft, ['modelName'], fallback: dgText(craft, ['typeName'])),
            dgText(craft, ['craftTypeName']),
            dgText(craft, ['repairProcName']),
          ].where((e) => e.isNotEmpty).join(' · ');
          final count = dgInt(craft, ['contentCount']) ?? 0;
          final assignedUsers = dgText(craft, ['assignedUsers']);
          final added = _pendingIds.contains(id);
          return CheckboxListTile(
            value: added || _selectedIds.contains(id),
            onChanged: added || id.isEmpty ? null : (_) => _toggle(id),
            dense: true,
            contentPadding: EdgeInsets.zero,
            activeColor: kDgPrimary,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              name,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: kDgTitle,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                [
                  if (meta.isNotEmpty) meta,
                  '$count 条内容',
                  if (assignedUsers.isNotEmpty) '已派：$assignedUsers',
                  if (added) '本次已加入',
                ].join(' · '),
                style: const TextStyle(fontSize: 11, color: kDgSub),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildItemSelection() {
    if (_items.isEmpty) {
      return const DgSectionCard(
        title: '选择项点',
        icon: Icons.checklist_outlined,
        child: Text(
          '暂无可派工的项点',
          style: TextStyle(fontSize: 12.5, color: kDgSub),
        ),
      );
    }
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final item in _items) {
      final key = dgText(item, ['nodePath'], fallback: '未分组');
      grouped.putIfAbsent(key, () => []).add(item);
    }
    return DgSectionCard(
      title: '选择项点',
      icon: Icons.checklist_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: grouped.entries.map((entry) {
          final ids = entry.value
              .map((e) => dgText(e, ['planItemId']))
              .where((e) => e.isNotEmpty)
              .toList();
          final selectable = ids.where((e) => !_pendingIds.contains(e)).toList();
          final allSelected = selectable.isNotEmpty &&
              selectable.every((e) => _selectedIds.contains(e));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: selectable.isEmpty
                    ? null
                    : () => _toggleGroup(selectable, !allSelected),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        allSelected
                            ? Icons.check_box
                            : Icons.check_box_outline_blank,
                        size: 18,
                        color: selectable.isEmpty
                            ? const Color(0xFFCBD5E1)
                            : kDgPrimary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          entry.key,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: kDgTitle,
                          ),
                        ),
                      ),
                      Text(
                        '${entry.value.length} 项',
                        style: const TextStyle(fontSize: 11, color: kDgSub),
                      ),
                    ],
                  ),
                ),
              ),
              ...entry.value.map((item) {
                final id = dgText(item, ['planItemId']);
                final added = _pendingIds.contains(id);
                final name = dgText(item, ['content'], fallback: '未命名项点');
                final no = dgText(item, ['itemNo']);
                return CheckboxListTile(
                  value: added || _selectedIds.contains(id),
                  onChanged: added || id.isEmpty ? null : (_) => _toggle(id),
                  dense: true,
                  contentPadding: const EdgeInsets.only(left: 22),
                  activeColor: kDgPrimary,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    '$no  $name'.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, color: kDgTitle),
                  ),
                  subtitle: added
                      ? const Text(
                          '本次已加入',
                          style: TextStyle(fontSize: 10.5, color: kDgSub),
                        )
                      : null,
                );
              }),
            ],
          );
        }).toList(),
      ),
    );
  }

  Widget _buildBottomBar() {
    return DgBottomBar(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '已勾选 ${_selectedIds.length} 项',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: kDgTitle,
                  ),
                ),
                if (_pending.isNotEmpty)
                  Text(
                    '待提交 ${_pending.length} 人',
                    style: const TextStyle(fontSize: 11, color: kDgSub),
                  ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: _selectedIds.isEmpty ? null : _pickUserForSelection,
            style: OutlinedButton.styleFrom(
              foregroundColor: kDgPrimary,
              side: const BorderSide(color: kDgPrimary),
              visualDensity: VisualDensity.compact,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: const Text('选择检查人', style: TextStyle(fontSize: 12.5)),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 110,
            child: DgPrimaryButton(
              text: '提交派工',
              loading: _submitting,
              onPressed: _pending.isEmpty ? null : _submit,
            ),
          ),
        ],
      ),
    );
  }
}
