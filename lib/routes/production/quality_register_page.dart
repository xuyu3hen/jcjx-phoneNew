import 'package:flutter/material.dart';
import 'package:jcjx_phone/index.dart';
import 'package:jcjx_phone/models/progress.dart';

/// 机车入段质量信息通知单页面（shuntingType=24, TechNotice）
///
/// 两种模式：
/// - 派发模式（检修调令进入）：展示 4 个区块 + 签收组/签收人 + 确认下发按钮
/// - 查看模式（消息中心进入，forceReadOnly=true）：只展示 5 个区块（含签收情况），无派发功能
/// 后端接口：GET /subparts/technicalNotice/selectAll?trainEntryCode=xxx
class QualityRegisterPage extends StatefulWidget {
  final RepairItem? item;
  final Map<String, dynamic>? shuntingItem;
  final String? shuntingCode;
  final String? trainEntryCode;
  /// 纯查看模式（消息中心进入），隐藏派发区和按钮
  final bool forceReadOnly;

  const QualityRegisterPage({
    super.key,
    this.item,
    this.shuntingItem,
    this.shuntingCode,
    this.trainEntryCode,
    this.forceReadOnly = false,
  });

  @override
  State<QualityRegisterPage> createState() => _QualityRegisterPageState();
}

class _QualityRegisterPageState extends State<QualityRegisterPage> {
  final _logger = AppLogger.logger;
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  Map<String, dynamic> _detail = {};

  // 四大区块列表
  List<Map<String, dynamic>> get _trainSettingList =>
      _toMapList(_detail['trainSettingHisList']);
  List<Map<String, dynamic>> get _kilometerList =>
      _toMapList(_detail['repairDrivingKilometersList']);
  List<Map<String, dynamic>> get _customerReqList =>
      _toMapList(_detail['customerReqReviewHisList']);
  List<Map<String, dynamic>> get _jt28List =>
      _toMapList(_detail['entryTechCheckList']);
  List<Map<String, dynamic>> get _shuntingNoticeList =>
      _toMapList(_detail['shuntingNoticeList']);

  List<Map<String, dynamic>> _toMapList(dynamic data) {
    if (data is List) {
      return data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return [];
  }

  // 基本信息从子列表推断（主对象只有 trainEntryCode）
  String get _typeName {
    if (_jt28List.isNotEmpty) return _jt28List.first['trainType']?.toString() ?? '';
    if (_kilometerList.isNotEmpty) return _kilometerList.first['typeName']?.toString() ?? '';
    return widget.item?.typeName ?? widget.shuntingItem?['typeName']?.toString() ?? '';
  }

  String get _trainNum {
    if (_jt28List.isNotEmpty) return _jt28List.first['trainNum']?.toString() ?? '';
    return widget.item?.trainNum ?? widget.shuntingItem?['trainNum']?.toString() ?? '';
  }

  String get _repairProcName {
    if (_kilometerList.isNotEmpty) return _kilometerList.first['repairProcName']?.toString() ?? '';
    return widget.item?.repairProcName ?? widget.shuntingItem?['repairProcName']?.toString() ?? '';
  }

  String get _trainEntryCode =>
      _detail['trainEntryCode']?.toString() ??
      widget.trainEntryCode ??
      widget.item?.code ??
      widget.shuntingItem?['trainEntryCode']?.toString() ??
      '';

  // ========= 签收组/签收人派发状态（和故障处置单一致） =========
  List<Map<String, dynamic>> _receiveGroupOptions = [];
  Map<String, dynamic>? _selectedReceiveGroup;
  bool _loadingReceiveGroup = false;
  bool _loadingSignees = false;
  // 签收人：每行 { signDept: Map, signTeam: Map, signUsers: List<Map> }
  final List<Map<String, dynamic>> _signeeList = [
    {
      'signDept': null,
      'signTeam': null,
      'signUsers': <Map<String, dynamic>>[],
    }
  ];

  // 部门/班组/签收人三级联动缓存
  List<Map<String, dynamic>> _deptList = [];
  bool _loadingDept = false;
  final Map<int, List<Map<String, dynamic>>> _teamsByDeptId = {};
  final Map<int, List<Map<String, dynamic>>> _usersByDeptId = {};

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  // ========= 主数据加载 =========
  Future<void> _loadData() async {
    try {
      setState(() {
        _loading = true;
        _error = null;
      });

      dynamic data;
      final trainEntryCode = _trainEntryCode;
      final code = widget.shuntingCode ?? widget.shuntingItem?['code']?.toString() ?? '';

      _logger.i('TechNotice load: trainEntryCode=$trainEntryCode, code=$code');

      if (trainEntryCode.isNotEmpty) {
        data = await ProductApi().getTechNoticeByTrainEntryCode(trainEntryCode: trainEntryCode);
      } else if (code.isNotEmpty) {
        data = await ProductApi().getTechNoticeByCode(code: code);
      } else {
        _logger.w('无 trainEntryCode/code');
      }

      if (data is Map) {
        setState(() {
          _detail = Map<String, dynamic>.from(data);
          _loading = false;
        });
        await _loadReceiveGroupOptions();
      } else {
        setState(() {
          _detail = {};
          _loading = false;
        });
      }
    } catch (e) {
      _logger.e('加载质量登记簿数据失败: $e');
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  // ========= 签收组加载 =========
  Future<void> _loadReceiveGroupOptions() async {
    if (_loadingReceiveGroup) return;
    setState(() => _loadingReceiveGroup = true);
    try {
      final raw = await ProductApi().getShuntingGroupForTechNotice();
      List rows = [];
      if (raw is List) {
        rows = raw;
      } else if (raw is Map) {
        rows = raw['rows'] is List ? raw['rows'] : (raw['data'] is List ? raw['data'] : []);
      }
      final List<Map<String, dynamic>> options = [];
      for (final r in rows) {
        if (r is! Map) continue;
        final row = Map<String, dynamic>.from(r);
        String name = '';
        for (final k in ['name', 'displayText', 'groupName', 'receiveGroupName', 'shuntingGroupName']) {
          final v = row[k];
          if (v != null && v.toString().trim().isNotEmpty) { name = v.toString().trim(); break; }
        }
        if (name.isEmpty) continue;
        row['displayText'] = name;
        options.add(row);
      }
      _logger.i('[TechNotice] 签收组 options=${options.length}');
      if (!mounted) return;
      setState(() {
        _receiveGroupOptions = options;
        _loadingReceiveGroup = false;
      });
      if (options.isNotEmpty && _selectedReceiveGroup == null) {
        setState(() => _selectedReceiveGroup = options.first);
        await _applyReceiveGroupToSignees(options.first);
      }
    } catch (e) {
      _logger.w('[TechNotice] 签收组加载失败: $e');
      if (!mounted) return;
      setState(() { _receiveGroupOptions = []; _loadingReceiveGroup = false; });
    }
  }

  // ========= 部门/班组/签收人三级联动加载 =========
  Future<void> _loadDepts() async {
    if (_loadingDept) return;
    setState(() => _loadingDept = true);
    try {
      final res = await ProductApi().getDeptTreeByParentIdList(queryParametrs: {'parentIdList': 101});
      final list = <Map<String, dynamic>>[];
      if (res is List && res.isNotEmpty) {
        final children = res.first['children'];
        if (children is List) {
          for (final e in children) {
            if (e is Map) list.add(Map<String, dynamic>.from(e));
          }
        }
      }
      if (!mounted) return;
      setState(() { _deptList = list; _loadingDept = false; });
    } catch (e) {
      _logger.e('[TechNotice] 部门加载失败: $e');
      if (!mounted) return;
      setState(() => _loadingDept = false);
    }
  }

  Future<void> _loadTeamsForDept(int deptId) async {
    if (_teamsByDeptId.containsKey(deptId)) return;
    try {
      final res = await ProductApi().getDeptTreeByParentIdList(queryParametrs: {'parentIdList': deptId});
      final teams = <Map<String, dynamic>>[];
      if (res is List && res.isNotEmpty) {
        final children = res.first['children'];
        if (children is List) {
          for (final e in children) {
            if (e is Map) teams.add(Map<String, dynamic>.from(e));
          }
        }
      }
      if (!mounted) return;
      setState(() { _teamsByDeptId[deptId] = teams; });
    } catch (e) {
      _logger.e('[TechNotice] 班组加载失败: $e');
    }
  }

  Future<void> _loadUsersForDept(int deptId) async {
    if (_usersByDeptId.containsKey(deptId)) return;
    try {
      final res = await ProductApi().getUserListByDeptId(queryParametrs: {'deptId': deptId});
      List<Map<String, dynamic>> userList = [];
      if (res is Map && res['rows'] is List) {
        for (var u in res['rows']) {
          if (u is Map) userList.add(Map<String, dynamic>.from(u));
        }
      } else if (res is List) {
        for (var u in res) {
          if (u is Map) userList.add(Map<String, dynamic>.from(u));
        }
      }
      if (!mounted) return;
      setState(() { _usersByDeptId[deptId] = userList; });
    } catch (e) {
      _logger.e('[TechNotice] 用户加载失败: $e');
    }
  }

  // ========= 签收组自动回写签收人 =========
  Future<void> _applyReceiveGroupToSignees(Map<String, dynamic> group) async {
    final items = group['shuntingReceiveGroupItemList'];
    if (items is! List || items.isEmpty) {
      setState(() {
        _signeeList
          ..clear()
          ..add({
            'signDept': null,
            'signTeam': null,
            'signUsers': <Map<String, dynamic>>[],
          });
      });
      return;
    }

    setState(() => _loadingSignees = true);
    try {
      if (_deptList.isEmpty) await _loadDepts();

      // roleId 去重：签收组配置里可能多个 item 指向同一个 roleId
      final roleIdSet = <int>{};
      for (final item in items) {
        if (item is! Map) continue;
        final rid = item['roleId'] ?? item['id'];
        if (rid != null) {
          final id = int.tryParse(rid.toString());
          if (id != null) roleIdSet.add(id);
        }
      }
      final roleIdList = roleIdSet.toList();
      _logger.i('[TechNotice] 签收组角色 roleIdList(已去重)=$roleIdList');

      if (roleIdList.isEmpty) {
        setState(() => _loadingSignees = false);
        return;
      }

      final res = await ProductApi().getVUserRolePostDetailListByRoleIdList(roleIdList);
      final roleUserMap = _normalizeRoleUserMap(res);

      // 按 userId 去重：同一人如果属于多个角色，只保留一条
      final nextSignees = <Map<String, dynamic>>[];
      final seenUserIds = <String>{};
      for (final item in items) {
        final roleId = int.tryParse((item['id'] ?? item['roleId']).toString());
        if (roleId == null) continue;
        final roleUsers = roleUserMap[roleId] ?? const <Map<String, dynamic>>[];
        for (final roleUser in roleUsers) {
          final user = Map<String, dynamic>.from(roleUser);
          final uid = _pickText(user, ['userId', 'id']);
          if (uid.isNotEmpty && seenUserIds.contains(uid)) continue;

          final relation = await _resolveSigneeDeptTeam(user);
          final signDept = relation['signDept'];
          final signTeam = relation['signTeam'];
          final targetDeptId = relation['targetDeptId'] as int?;
          if (targetDeptId == null) continue;

          await _loadUsersForDept(targetDeptId);
          final userOptions = _usersByDeptId[targetDeptId] ?? const <Map<String, dynamic>>[];
          final selectedUser = _findUserByIdOrName(
            userOptions,
            id: user['userId'],
            name: _pickText(user, ['nickName', 'userName', 'name']),
          ) ?? user;

          if (uid.isNotEmpty) seenUserIds.add(uid);
          nextSignees.add({
            'signDept': signDept is Map ? Map<String, dynamic>.from(signDept) : null,
            'signTeam': signTeam is Map ? Map<String, dynamic>.from(signTeam) : null,
            'signUsers': <Map<String, dynamic>>[Map<String, dynamic>.from(selectedUser)],
          });
        }
      }

      if (!mounted || nextSignees.isEmpty) {
        if (!mounted) return;
        setState(() {
          _signeeList
            ..clear()
            ..add({
              'signDept': null,
              'signTeam': null,
              'signUsers': <Map<String, dynamic>>[],
            });
          _loadingSignees = false;
        });
        return;
      }

      setState(() {
        _signeeList
          ..clear()
          ..addAll(nextSignees);
        _loadingSignees = false;
      });
      _logger.i('[TechNotice] 签收人 rows=${nextSignees.length}');
    } catch (e) {
      _logger.e('[TechNotice] 签收人生成失败: $e');
      if (!mounted) return;
      setState(() => _loadingSignees = false);
    }
  }

  /// 从接口返回里按 roleId 分组用户
  Map<int, List<Map<String, dynamic>>> _normalizeRoleUserMap(dynamic res) {
    final map = <int, List<Map<String, dynamic>>>{};
    if (res is Map) {
      for (final entry in res.entries) {
        final rid = int.tryParse(entry.key.toString());
        if (rid == null) continue;
        final val = entry.value;
        if (val is List) {
          map[rid] = val.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
      }
    }
    return map;
  }

  /// 根据角色用户的 deptId/deptFullName 匹配部门树，找到对应部门和班组
  Future<Map<String, dynamic>> _resolveSigneeDeptTeam(Map<String, dynamic> user) async {
    final deptId = user['deptId'];
    final deptFullName = user['deptFullName']?.toString() ?? user['deptName']?.toString() ?? '';
    if (deptId == null) {
      return {'signDept': null, 'signTeam': null, 'targetDeptId': null};
    }
    final did = int.tryParse(deptId.toString());
    if (did == null) {
      return {'signDept': null, 'signTeam': null, 'targetDeptId': null};
    }

    // 在部门树里找这个 deptId 对应的部门对象
    Map<String, dynamic>? foundDept;
    for (final d in _deptList) {
      if (int.tryParse(d['deptId']?.toString() ?? '') == did) {
        foundDept = d;
        break;
      }
      // 也可能是子部门
      final children = d['children'];
      if (children is List) {
        for (final c in children) {
          if (c is Map && int.tryParse(c['deptId']?.toString() ?? '') == did) {
            foundDept = Map<String, dynamic>.from(c);
            break;
          }
        }
      }
      if (foundDept != null) break;
    }

    // 如果 deptFullName 里有 "/"，第一段是段名（固定前缀），第二段是车间/部门
    // 直接用 deptId 作为目标部门即可
    Map<String, dynamic>? signTeam;
    if (foundDept != null) {
      await _loadTeamsForDept(did);
      final teams = _teamsByDeptId[did] ?? [];
      // 如果有子部门且 deptFullName 里带班组名，尝试匹配
      if (teams.isNotEmpty && deptFullName.contains('/')) {
        final parts = deptFullName.split('/');
        if (parts.length >= 2) {
          final teamName = parts.last;
          for (final t in teams) {
            if (t['deptName']?.toString() == teamName) {
              signTeam = Map<String, dynamic>.from(t);
              break;
            }
          }
        }
      }
    }

    return {
      'signDept': foundDept,
      'signTeam': signTeam,
      'targetDeptId': did,
    };
  }

  /// 在用户列表里按 id 或 name 找用户
  Map<String, dynamic>? _findUserByIdOrName(List<Map<String, dynamic>> users, {dynamic id, String name = ''}) {
    if (id != null) {
      for (final u in users) {
        if (u['userId']?.toString() == id.toString() || u['id']?.toString() == id.toString()) {
          return u;
        }
      }
    }
    if (name.isNotEmpty) {
      for (final u in users) {
        final n = u['nickName']?.toString() ?? u['userName']?.toString() ?? '';
        if (n == name) return u;
      }
    }
    return null;
  }

  // ========= 选择签收组 =========
  Future<void> _pickReceiveGroup() async {
    if (_loadingReceiveGroup) { showToast('签收组加载中，请稍后'); return; }
    if (_receiveGroupOptions.isEmpty) { showToast('暂无签收组可选'); return; }
    final selected = await _showSearchableListDialog(
      title: '选择签收组',
      items: _receiveGroupOptions,
      labelKey: 'displayText',
      valueKey: 'code',
      selectedValue: _selectedReceiveGroup?['code'],
    );
    if (selected == null || !mounted) return;
    setState(() => _selectedReceiveGroup = Map<String, dynamic>.from(selected));
    await _applyReceiveGroupToSignees(_selectedReceiveGroup!);
  }

  // ========= 签收人增删 =========
  void _addSigneeRow() {
    setState(() {
      _signeeList.add({
        'signDept': null,
        'signTeam': null,
        'signUsers': <Map<String, dynamic>>[],
      });
    });
  }

  void _removeSigneeRow(int idx) {
    setState(() => _signeeList.removeAt(idx));
  }

  // ========= 三级联动选择 =========
  Future<void> _pickDeptForRow(int rowIdx) async {
    if (_deptList.isEmpty) await _loadDepts();
    if (!mounted) return;
    final selected = await _showPicker(
      title: '选择部门',
      items: _deptList,
      labelKey: 'deptName',
      valueKey: 'deptId',
    );
    if (selected == null || !mounted) return;
    setState(() {
      _signeeList[rowIdx] = {
        ..._signeeList[rowIdx],
        'signDept': selected,
        'signTeam': null,
        'signUsers': <Map<String, dynamic>>[],
      };
    });
    final deptId = int.tryParse(selected['deptId']?.toString() ?? '');
    if (deptId != null) await _loadTeamsForDept(deptId);
  }

  Future<void> _pickTeamForRow(int rowIdx) async {
    final row = _signeeList[rowIdx];
    final dept = row['signDept'];
    if (dept == null) { showToast('请先选择部门'); return; }
    final deptId = int.tryParse(dept is Map ? dept['deptId']?.toString() ?? '' : '');
    if (deptId == null) { showToast('部门ID无效'); return; }
    await _loadTeamsForDept(deptId);
    if (!mounted) return;
    final teams = _teamsByDeptId[deptId] ?? [];
    if (teams.isEmpty) { showToast('该部门下暂无班组'); return; }
    final selected = await _showPicker(
      title: '选择班组',
      items: teams,
      labelKey: 'deptName',
      valueKey: 'deptId',
    );
    if (selected == null || !mounted) return;
    setState(() {
      _signeeList[rowIdx] = {
        ..._signeeList[rowIdx],
        'signTeam': selected,
        'signUsers': <Map<String, dynamic>>[],
      };
    });
  }

  Future<void> _pickUsersForRow(int rowIdx) async {
    final row = _signeeList[rowIdx];
    final dept = row['signDept'];
    if (dept == null) { showToast('请先选择部门'); return; }
    final deptId = int.tryParse(dept is Map ? dept['deptId']?.toString() ?? '' : '');
    if (deptId == null) return;
    await _loadUsersForDept(deptId);
    if (!mounted) return;
    final users = _usersByDeptId[deptId] ?? [];
    if (users.isEmpty) { showToast('该部门下暂无用户'); return; }

    // 多选
    final currentUsers = (row['signUsers'] as List<Map<String, dynamic>>?) ?? [];
    final currentIds = currentUsers.map((u) => u['userId']?.toString() ?? u['id']?.toString() ?? '').toSet();

    final result = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) {
        Set<String> tempSelected = Set<String>.from(currentIds);
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('选择签收人（可多选）'),
              content: SizedBox(
                width: double.maxFinite,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: users.length,
                  itemBuilder: (_, i) {
                    final u = users[i];
                    final uid = u['userId']?.toString() ?? u['id']?.toString() ?? '';
                    final name = u['nickName']?.toString() ?? u['userName']?.toString() ?? '';
                    final checked = tempSelected.contains(uid);
                    return CheckboxListTile(
                      value: checked,
                      title: Text(name),
                      onChanged: (v) {
                        setDialogState(() {
                          if (v == true) tempSelected.add(uid);
                          else tempSelected.remove(uid);
                        });
                      },
                    );
                  },
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, tempSelected),
                  child: const Text('确定'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result == null || !mounted) return;
    final picked = <Map<String, dynamic>>[];
    for (final u in users) {
      final uid = u['userId']?.toString() ?? u['id']?.toString() ?? '';
      if (result.contains(uid)) picked.add(u);
    }
    setState(() {
      _signeeList[rowIdx] = { ..._signeeList[rowIdx], 'signUsers': picked };
    });
  }

  // ========= 简单选择器 =========
  Future<Map<String, dynamic>?> _showPicker({
    required String title,
    required List<Map<String, dynamic>> items,
    required String labelKey,
    String valueKey = 'code',
    dynamic selectedValue,
  }) async {
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final item = items[i];
                    final isSelected = item[valueKey]?.toString() == selectedValue?.toString();
                    return ListTile(
                      title: Text(item[labelKey]?.toString() ?? ''),
                      trailing: isSelected ? const Icon(Icons.check, color: Colors.blue) : null,
                      onTap: () => Navigator.pop(ctx, item),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ========= 当前登录用户 =========
  String get _currentUserName {
    final user = Global.profile.permissions?.user;
    return (user?.nickName ?? user?.userName ?? '').toString().trim();
  }

  dynamic get _currentUserId {
    final user = Global.profile.permissions?.user;
    if (user == null) return null;
    return user.userId;
  }

  // ========= 确认弹窗（防误触） =========
  Future<void> _showConfirmDialog() async {
    if (_selectedReceiveGroup == null) { showToast('请先选择签收组'); return; }
    if (_signeeList.isEmpty) { showToast('签收人不能为空'); return; }
    for (int i = 0; i < _signeeList.length; i++) {
      final row = _signeeList[i];
      final users = row['signUsers'] as List? ?? [];
      if (users.isEmpty) { showToast('第${i + 1}行签收人未选择'); return; }
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认下发'),
        content: const Text('确认后将生成签收调令并下发，此操作不可撤销。是否继续？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.blue),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认下发'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await _submit();
  }

  // ========= 下发（检修进度页模式：只组 shuntingNoticeList，不写 JT28 分配） =========
  Future<void> _submit() async {
    if (_selectedReceiveGroup == null) { showToast('请先选择签收组'); return; }
    if (_signeeList.isEmpty) { showToast('签收人不能为空'); return; }
    for (int i = 0; i < _signeeList.length; i++) {
      final row = _signeeList[i];
      final users = row['signUsers'] as List? ?? [];
      if (users.isEmpty) { showToast('第${i + 1}行签收人未选择'); return; }
    }

    setState(() => _submitting = true);
    try {
      // 只构建本次新增的签收人调令（后端 saveShuntingNoticeList 是追加语义，
      // 不能把历史 oldList 也带上，否则每次下发都会重复累加）
      final newList = <Map<String, dynamic>>[];
      final seenKeys = <String>{}; // 防同一签收人在 _signeeList 中重复
      for (final row in _signeeList) {
        final dept = row['signDept'] as Map?;
        final team = row['signTeam'] as Map?;
        final users = (row['signUsers'] as List?)?.whereType<Map>().toList() ?? [];
        for (final user in users) {
          final uid = user['userId'] ?? user['id'];
          final uname = user['nickName'] ?? user['userName'] ?? user['name'] ?? '';
          final key = '${uid}_$uname';
          if (seenKeys.contains(key)) continue;
          seenKeys.add(key);
          newList.add({
            'applyUserId': _currentUserId,
            'applyUserName': _currentUserName,
            'auditDeptId': dept?['deptId'],
            'auditDeptName': dept?['deptName'],
            'auditTeamId': team?['deptId'],
            'auditTeamName': team?['deptName'],
            'auditUserId': uid,
            'auditUserName': uname,
            'shuntingType': 24,
            'status': 0,
            'trainEntryCode': _trainEntryCode,
          });
        }
      }

      _logger.i('[TechNotice] 下发 new=${newList.length}（仅新增，不带历史 oldList）');

      final result = await ProductApi().saveTechNoticeShuntingList(shuntingNoticeList: newList);

      bool success = false;
      String? msg;
      if (result is Map) {
        // 项目 API 统一两层嵌套：{code: 200, data: {code: "S_F_S000", data: true}}
        final inner = result['data'];
        if (inner is Map) {
          final c = inner['code']?.toString() ?? '';
          // 后端编码规则：S_ 前缀=成功，E_ 前缀=失败
          success = c.isEmpty || c == '200' || c.startsWith('S_');
          msg = inner['message']?.toString();
          // inner.data 也可能直接是 true
          if (!success && inner['data'] == true) success = true;
        } else {
          // 兼容直接返回 bool 或 code 的情况
          final c = result['code']?.toString() ?? '';
          success = c.isEmpty || c == '200' || c.startsWith('S_') || result['data'] == true;
          msg = result['message']?.toString();
        }
      }

      if (!mounted) return;
      if (success) {
        showToast('下发成功');
        Navigator.pop(context);
      } else {
        showToast('下发失败: ${msg ?? '未知错误'}');
      }
    } catch (e) {
      _logger.e('[TechNotice] 下发异常: $e');
      if (!mounted) return;
      showToast('下发异常: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  // ========= 工具方法 =========
  String _pick(dynamic v, [String fallback = '']) {
    if (v == null) return fallback;
    final s = v.toString().trim();
    return s.isEmpty ? fallback : s;
  }

  String _pickText(Map<String, dynamic>? map, List<String> keys) {
    final source = map ?? const <String, dynamic>{};
    for (final key in keys) {
      final v = source[key];
      if (v != null && v.toString().trim().isNotEmpty) return v.toString().trim();
    }
    return '';
  }

  String _completeStatusText(dynamic cs) {
    final map = {0: '待施修', 1: '待派工', 2: '待互检', 3: '待专检', 4: '已完成', 5: '已放行', 6: '已开工'};
    if (cs is int) return map[cs] ?? '未知';
    return map[int.tryParse(cs?.toString() ?? '')] ?? _pick(cs);
  }

  // ========= UI =========
  Widget _sectionHeader(String title, {int count = 0}) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Row(
        children: [
          Container(width: 4, height: 16, decoration: BoxDecoration(color: const Color(0xFF3B82F6), borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
          if (count > 0) ...[
            const SizedBox(width: 6),
            Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1), decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(10)),
              child: Text('$count', style: const TextStyle(fontSize: 11, color: Color(0xFF3B82F6)))),
          ],
        ],
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
    );
  }

  Widget _selectField({
    required String label,
    required String value,
    required Function() onTap,
    String hintText = '请选择',
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel(label),
        InkWell(
          onTap: () => onTap(),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade300),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              crossAxisAlignment: maxLines == 1 ? CrossAxisAlignment.center : CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    value.isEmpty ? hintText : value,
                    maxLines: maxLines,
                    overflow: maxLines == 1 ? TextOverflow.ellipsis : TextOverflow.visible,
                    softWrap: maxLines != 1,
                    style: TextStyle(color: value.isEmpty ? Colors.grey : Colors.black87),
                  ),
                ),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _emptyBlock() {
    return Container(width: double.infinity, padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE2E8F0)), borderRadius: BorderRadius.circular(6)),
      child: const Text('暂无数据', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 13)));
  }

  Widget _buildTopBar() {
    return Container(width: double.infinity, padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFBFDBFE))),
      child: Text('$_typeName-$_trainNum-$_repairProcName-机车入段质量信息通知单',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF1E40AF))));
  }

  // ========= 签收组（和故障处置单一致：_selectField） =========
  Widget _buildReceiveGroupPicker() {
    return _selectField(
      label: '签收组',
      value: _loadingReceiveGroup ? '' : (_selectedReceiveGroup?['displayText']?.toString() ?? ''),
      hintText: _loadingReceiveGroup ? '签收组加载中...' : '请选择签收组',
      onTap: _loadingReceiveGroup ? () {} : _pickReceiveGroup,
    );
  }

  // ========= 签收人多行（和故障处置单一致：紫色标题栏 + 三个 _selectField + 删除/+按钮） =========
  Widget _buildSigneeRows() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: const Color(0xFFFAF5FF), borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFFF5D0FE))),
          child: const Row(children: [
            Icon(Icons.person_pin_rounded, size: 16, color: Color(0xFFC026D3)),
            SizedBox(width: 6),
            Text('签收人', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFA21C7F))),
          ]),
        ),
        const SizedBox(height: 8),
        if (_loadingSignees)
          const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
        else ...[
          ..._signeeList.asMap().entries.map((entry) {
            final index = entry.key;
            final signee = entry.value;
            final dept = signee['signDept'];
            final team = signee['signTeam'];
            final deptId = dept is Map ? int.tryParse(dept['deptId']?.toString() ?? '') : null;
            final teamId = team is Map ? int.tryParse(team['deptId']?.toString() ?? '') : null;
            final users = (signee['signUsers'] as List?)?.whereType<Map>().toList() ?? <Map<String, dynamic>>[];
            final teamOptions = deptId != null ? (_teamsByDeptId[deptId] ?? []) : <Map<String, dynamic>>[];
            final userText = users.isEmpty ? '' : users.map((u) => u['nickName']?.toString() ?? u['userName']?.toString() ?? '').join('、');
            final isLast = index == _signeeList.length - 1;

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                Expanded(child: _selectField(
                  label: '部门',
                  value: dept is Map ? (dept['deptName']?.toString() ?? '') : '',
                  maxLines: 2,
                  onTap: () async {
                    if (_deptList.isEmpty) { await _loadDepts(); if (!mounted) return; }
                    final selected = await _showSearchableListDialog(title: '选择部门', items: _deptList, labelKey: 'deptName');
                    if (selected == null || !mounted) return;
                    setState(() { signee['signDept'] = selected; signee['signTeam'] = null; signee['signUsers'] = <Map<String, dynamic>>[]; });
                    final nextDeptId = int.tryParse(selected['deptId']?.toString() ?? '');
                    if (nextDeptId != null) await _loadTeamsForDept(nextDeptId);
                  },
                )),
                const SizedBox(width: 8),
                Expanded(child: _selectField(
                  label: '班组',
                  value: team is Map ? (team['deptName']?.toString() ?? '') : '',
                  maxLines: 2,
                  onTap: () async {
                    if (deptId == null) { showToast('请先选择部门'); return; }
                    if (teamOptions.isEmpty) { showToast('该部门下暂无班组'); return; }
                    final selected = await _showSearchableListDialog(title: '选择班组', items: teamOptions, labelKey: 'deptName');
                    if (selected == null || !mounted) return;
                    setState(() { signee['signTeam'] = selected; signee['signUsers'] = <Map<String, dynamic>>[]; });
                  },
                )),
                  ]),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(child: _selectField(
                      label: '签收人',
                  value: userText,
                  maxLines: 6,
                  onTap: () async {
                    final targetDeptId = teamId ?? deptId;
                    if (targetDeptId == null) { showToast('请先选择部门或班组'); return; }
                    await _loadUsersForDept(targetDeptId);
                    final userOptions = _usersByDeptId[targetDeptId] ?? <Map<String, dynamic>>[];
                    if (userOptions.isEmpty) { showToast('该部门下暂无用户'); return; }
                    final selected = await _showSearchableListDialog(title: '选择签收人', items: userOptions, labelKey: 'nickName', valueKey: 'userId');
                    if (selected == null || !mounted) return;
                    setState(() { signee['signUsers'] = [selected]; });
                  },
                )),
                const SizedBox(width: 4),
                // 删除按钮
                IconButton(
                  onPressed: () {
                    setState(() {
                      if (_signeeList.length > 1) {
                        _signeeList.removeAt(index);
                      } else {
                        signee['signDept'] = null; signee['signTeam'] = null; signee['signUsers'] = <Map<String, dynamic>>[];
                      }
                    });
                  },
                  icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                ),
                // 最后一行显示「+」新增按钮
                if (isLast)
                  IconButton(
                    onPressed: () {
                      setState(() {
                        _signeeList.add({'signDept': null, 'signTeam': null, 'signUsers': <Map<String, dynamic>>[]});
                      });
                    },
                    icon: const Icon(Icons.add_circle_outline, color: Colors.blue),
                  ),
                  ]),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }

  /// 签收人是否由签收组锁定（自动回写后不可手动修改）
  /// 现在允许手动增删，不再锁定
  bool get _signeeLockedByReceiveGroup => false;

  String _asText(dynamic v) => v?.toString() ?? '';

  /// 可搜索的选择弹窗（和故障处置单一致）
  Future<Map<String, dynamic>?> _showSearchableListDialog({
    required String title,
    required List<Map<String, dynamic>> items,
    required String labelKey,
    String valueKey = 'code',
    dynamic selectedValue,
  }) async {
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) {
        String query = '';
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final filtered = items.where((e) {
              final label = (e[labelKey] ?? '').toString();
              return label.toLowerCase().contains(query.toLowerCase());
            }).toList();
            return AlertDialog(
              title: Text(title),
              content: SizedBox(
                width: double.maxFinite,
                height: 360,
                child: Column(children: [
                  TextField(
                    decoration: const InputDecoration(
                      hintText: '搜索...', prefixIcon: Icon(Icons.search), border: OutlineInputBorder(), isDense: true,
                    ),
                    onChanged: (value) => setDialogState(() => query = value),
                  ),
                  const SizedBox(height: 10),
                  Expanded(child: ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final item = filtered[index];
                      final isSelected = selectedValue != null && _asText(item[valueKey]) == _asText(selectedValue);
                      return ListTile(
                        title: Text((item[labelKey] ?? '').toString()),
                        trailing: isSelected ? const Icon(Icons.check, color: Colors.blue) : null,
                        onTap: () => Navigator.pop(context, item),
                      );
                    },
                  )),
                ]),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
              ],
            );
          },
        );
      },
    );
  }

  // ========= 表格构建 =========
  Widget _buildTrainSettingTable() {
    if (_trainSettingList.isEmpty) return _emptyBlock();
    return _SimpleTable(
      headers: const ['序号', '单品多型号', '零部件名称', '一级零部件', '位别', '规格型号', '生产厂家', '物资编码'],
      columnWidths: const [40, 100, 100, 100, 50, 100, 100, 100],
      rows: _trainSettingList.asMap().entries.map((e) {
        final idx = e.key + 1, row = e.value;
        return ['$idx', _pick(row['originalNodeName']), _pick(row['configNodeName']), _pick(row['firstLevelConfigName']), _pick(row['carriage']), _pick(row['model']), _pick(row['manufacturer']), _pick(row['materialCode'])];
      }).toList(),
    );
  }

  Widget _buildKilometerTable() {
    if (_kilometerList.isEmpty) return _emptyBlock();
    return _SimpleTable(
      headers: const ['序号', '上次修程', '上次修次', '走行公里', '修理完成时间'],
      columnWidths: const [40, 80, 80, 100, 140],
      rows: _kilometerList.asMap().entries.map((e) {
        final idx = e.key + 1, row = e.value;
        return ['$idx', _pick(row['repairProcName']), _pick(row['repairTimes']), '${_pick(row['trainDrivingKilometer'])} km', _pick(row['repairEndTime'])];
      }).toList(),
    );
  }

  Widget _buildCustomerReqTable() {
    if (_customerReqList.isEmpty) return _emptyBlock();
    return _SimpleTable(
      headers: const ['序号', '用户需求', '零部件', '类型', '范围修程标准', '范围建议方案', '工艺建议方案', '责任车间', '评审结果', '纳入技措'],
      columnWidths: const [40, 140, 80, 70, 120, 120, 120, 100, 100, 70],
      rows: _customerReqList.asMap().entries.map((e) {
        final idx = e.key + 1, row = e.value;
        final type = row['reviewType'] == 0 ? '段改项目' : '用户需求';
        final result = row['result'] == true ? '纳入' : '不纳入';
        return ['$idx', _pick(row['customerRequirements']), _pick(row['techConfigName']), type, _pick(row['repairProcStandard']), _pick(row['suggestion']), _pick(row['suggestionCraft']), _pick(row['deptNameList']), _pick(row['reviewResult']), result];
      }).toList(),
    );
  }

  Widget _buildJt28Table() {
    if (_jt28List.isEmpty) return _emptyBlock();
    return _SimpleTable(
      headers: const ['序号', '故障现象', '故障零部件', '风险等级', '加工方法', '施修方案', '开始工序', '开始排程', '完成工序', '完成排程', '处置部门', '状态'],
      columnWidths: const [40, 120, 100, 60, 100, 120, 100, 100, 100, 100, 90, 60],
      rows: _jt28List.asMap().entries.map((e) {
        final idx = e.key + 1, row = e.value;
        return ['$idx', _pick(row['faultDescription']), _pick(row['jcNodeName']), _pick(row['riskLevel']), _pick(row['processMethodName']), _pick(row['maintenanceNotice']), _pick(row['originalRepairMainNodeName']), _pick(row['originalScheduleNodeName']), _pick(row['processMainNode']), _pick(row['scheduleNodeName']), _pick(row['deptName']), _completeStatusText(row['completeStatus'])];
      }).toList(),
    );
  }

  Widget _buildShuntingNoticeTable() {
    if (_shuntingNoticeList.isEmpty) return _emptyBlock();
    return _SimpleTable(
      headers: const ['序号', '发布人', '发布时间', '签收部门', '签收班组', '签收人', '签收时间', '状态'],
      columnWidths: const [40, 70, 120, 100, 80, 70, 120, 60],
      rows: _shuntingNoticeList.asMap().entries.map((e) {
        final idx = e.key + 1, row = e.value;
        return ['$idx', _pick(row['applyUserName']), _pick(row['applyTime']), _pick(row['auditDeptName']), _pick(row['auditTeamName']), _pick(row['auditUserName']), _pick(row['auditTime'] ?? row['signTime']), row['status'] == 1 ? '已签收' : '未签收'];
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('机车入段质量信息通知单'),
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.pop(context)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.error_outline, size: 48, color: Colors.red), const SizedBox(height: 12),
                  Text('加载失败: $_error', style: const TextStyle(color: Colors.grey)), const SizedBox(height: 12),
                  ElevatedButton(onPressed: _loadData, child: const Text('重新加载')),
                ]))
              : RefreshIndicator(
                  onRefresh: _loadData,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: widget.forceReadOnly ? [
                        // 查看模式（消息中心进入）：5 个区块，无派发功能
                        _buildTopBar(),
                        _sectionHeader('① 机车配置', count: _trainSettingList.length), _buildTrainSettingTable(),
                        _sectionHeader('② 走行公里', count: _kilometerList.length), _buildKilometerTable(),
                        _sectionHeader('③ 用户需求', count: _customerReqList.length), _buildCustomerReqTable(),
                        _sectionHeader('④ JT28列表', count: _jt28List.length), _buildJt28Table(),
                        _sectionHeader('⑤ 签收情况', count: _shuntingNoticeList.length), _buildShuntingNoticeTable(),
                      ] : [
                        // 派发模式（检修调令进入）：4 个区块 + 派发区
                        _buildTopBar(),
                        _sectionHeader('① 机车配置', count: _trainSettingList.length), _buildTrainSettingTable(),
                        _sectionHeader('② 走行公里', count: _kilometerList.length), _buildKilometerTable(),
                        _sectionHeader('③ 用户需求', count: _customerReqList.length), _buildCustomerReqTable(),
                        _sectionHeader('④ JT28列表', count: _jt28List.length), _buildJt28Table(),
                        _buildReceiveGroupPicker(),
                        const SizedBox(height: 8),
                        _buildSigneeRows(),
                        const SizedBox(height: 16),
                        Row(children: [
                          Expanded(child: OutlinedButton(
                            onPressed: _submitting ? null : () => Navigator.pop(context),
                            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14), side: const BorderSide(color: Color(0xFFCBD5E1)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                            child: const Text('取消', style: TextStyle(fontSize: 15, color: Color(0xFF475569))),
                          )),
                          const SizedBox(width: 12),
                          Expanded(child: ElevatedButton(
                            onPressed: _submitting ? null : _showConfirmDialog,
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF3B82F6), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                            child: _submitting
                                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                : const Text('确认', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                          )),
                        ]),
                      ],
                    ),
                  ),
                ),
    );
  }
}

/// 简单横滚表格
class _SimpleTable extends StatelessWidget {
  final List<String> headers;
  final List<int> columnWidths;
  final List<List<String>> rows;
  const _SimpleTable({required this.headers, required this.columnWidths, required this.rows});

  @override
  Widget build(BuildContext context) {
    final totalWidth = columnWidths.reduce((a, b) => a + b).toDouble();
    return Container(
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE2E8F0)), borderRadius: BorderRadius.circular(6)),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: totalWidth,
          child: Column(children: [
            Container(
              decoration: const BoxDecoration(color: Color(0xFFF1F5F9), borderRadius: BorderRadius.vertical(top: Radius.circular(5))),
              child: Row(children: List.generate(headers.length, (i) {
                return Container(width: columnWidths[i].toDouble(), padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4), alignment: Alignment.center,
                  child: Text(headers[i], style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569))));
              })),
            ),
            ...rows.asMap().entries.map((entry) {
              final idx = entry.key, row = entry.value, isLast = idx == rows.length - 1;
              return Container(
                decoration: BoxDecoration(border: Border(top: const BorderSide(color: Color(0xFFE2E8F0)), bottom: isLast ? const BorderSide(color: Color(0xFFE2E8F0)) : BorderSide.none)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: List.generate(row.length, (i) {
                  return Container(width: columnWidths[i].toDouble(), padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4), alignment: Alignment.center,
                    child: Text(row[i], style: const TextStyle(fontSize: 12, color: Color(0xFF0F172A))));
                })),
              );
            }),
          ]),
        ),
      ),
    );
  }
}
