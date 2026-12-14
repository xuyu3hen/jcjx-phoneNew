import '../../index.dart';

/// 成员模型
class Member {
  final String name; // 姓名（如“曹阳”）
  final int id; // 工号（如“3368”）
  Member(this.name, this.id);
}

class JtAssignPeople extends StatefulWidget {
  final String jtCode;
  /// 施修人参考（来自机统28的 candidateUserIdList / candidateUserNameList）
  final List<Map<String, dynamic>> candidates;
  /// 之前已派工保存的施修人（重新点名时默认带出）
  final String repairPersonnel;
  final String repairName;
  /// 之前已派工保存的协助人（逗号拼接的 userId / 姓名）
  final String assistant;
  final String assistantName;
  /// 派工方式：1 安指派工、3 车间派工；仅安指派工在指派到个人后转 60 待开工
  final int? dispatchMode;
  const JtAssignPeople({
    super.key,
    required this.jtCode,
    this.candidates = const [],
    this.repairPersonnel = '',
    this.repairName = '',
    this.assistant = '',
    this.assistantName = '',
    this.dispatchMode,
  });

  @override
  State<JtAssignPeople> createState() => _JtAssignPeopleState();
}

class _JtAssignPeopleState extends State<JtAssignPeople> {
  String? deptName = Global.profile.permissions?.user.dept?.deptName;

  // 班组人员
  List<Member> _members = [];

  // 当前高亮的成员
  Member? _selectedMember;

  // 施修人（单选）与协助人（多选）
  Member? _repairMember;
  final Set<Member> _assistants = {};

  // 添加搜索控制器和过滤后的成员列表
  final TextEditingController _searchController = TextEditingController();
  List<Member> _filteredMembers = [];

  var logger = AppLogger.logger;

  void getUserList() async {
    Map<String, dynamic> params = {
      'deptId': Global.profile.permissions?.user.dept?.deptId,
      'pageNum': 0,
      'pageSize': 0,
    };
    try {
      var response = await ProductApi().getTeamUser(queryParametrs: params);

      if (response is List) {
        List<Map<String, dynamic>> userList = response
            .map((item) => item is Map<String, dynamic>
                ? item
                : Map<String, dynamic>.from(item as Map))
            .toList();
        if (userList.isNotEmpty) {
          List<Member> members = userList.map((user) {
            return Member(
              user['nickName'] ?? '未知用户',
              user['userId'] ?? 0,
            );
          }).toList();

          setState(() {
            _members = members;
            _filteredMembers = members;
            _applyDefaults();
          });
        }
      }
    } catch (e) {
      print('获取用户列表失败: $e');
    }
  }

  /// 在班组人员中按 userId / 姓名匹配成员
  Member? _findMember({String id = '', String name = ''}) {
    final idStr = id.trim();
    final nameStr = name.trim();
    if (idStr.isEmpty && nameStr.isEmpty) return null;
    for (final m in _members) {
      if (idStr.isNotEmpty && m.id.toString() == idStr) return m;
    }
    for (final m in _members) {
      if (nameStr.isNotEmpty && m.name == nameStr) return m;
    }
    return null;
  }

  List<String> _splitValues(String raw) => raw
      .split(RegExp(r'[,，、]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  /// 默认选中：优先带出之前已保存的施修人 / 协助人，
  /// 没有历史选择时再带出施修人参考
  void _applyDefaults() {
    if (_repairMember != null || _members.isEmpty) return;

    // 1) 之前已选择的施修人（兼容逗号拼接的情况，取第一个）
    final repairIds = _splitValues(widget.repairPersonnel);
    final repairNames = _splitValues(widget.repairName);
    final repair = _findMember(
      id: repairIds.isNotEmpty ? repairIds.first : '',
      name: repairNames.isNotEmpty ? repairNames.first : '',
    );
    if (repair != null) {
      _repairMember = repair;
      _selectedMember = repair;
      // 兼容旧数据：repairName / repairPersonnel 可能是逗号拼接的全部人员
      final assistantIds = [
        ...repairIds.skip(1),
        ..._splitValues(widget.assistant),
      ];
      final assistantNames = [
        ...repairNames.skip(1),
        ..._splitValues(widget.assistantName),
      ];
      if (assistantNames.isNotEmpty) {
        for (final name in assistantNames) {
          final m = _findMember(name: name);
          if (m != null && m.id != repair.id) _assistants.add(m);
        }
      } else {
        for (final id in assistantIds) {
          final m = _findMember(id: id);
          if (m != null && m.id != repair.id) _assistants.add(m);
        }
      }
      return;
    }

    // 2) 没有历史选择：带出施修人参考，第一个为施修人，其余为协助人
    if (widget.candidates.isEmpty) return;
    final matched = <Member>[];
    for (final c in widget.candidates) {
      final cid = c['userId']?.toString() ?? '';
      final cname = (c['nickName'] ?? c['name'] ?? '').toString();
      final hit = _findMember(id: cid, name: cname);
      if (hit != null && !matched.any((e) => e.id == hit.id)) {
        matched.add(hit);
      }
    }
    if (matched.isNotEmpty) {
      _repairMember = matched.first;
      _assistants
        ..clear()
        ..addAll(matched.skip(1));
      _selectedMember = matched.first;
    }
  }

  // 添加过滤成员的方法
  void _filterMembers(String query) {
    setState(() {
      if (query.isEmpty) {
        _filteredMembers = _members;
      } else {
        _filteredMembers = _members
            .where((member) =>
                member.name.toLowerCase().contains(query.toLowerCase()))
            .toList();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    // 监听搜索框输入
    _searchController.addListener(() {
      _filterMembers(_searchController.text);
    });
    getUserList();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void setRepairInfo() async {
    try {
      if (_repairMember == null) {
        showToast('请选择施修人');
        return;
      }

      final assistantIds = _assistants.map((e) => e.id).join(',');
      final assistantNames = _assistants.map((e) => e.name).join(',');

      Map<String, dynamic> params = {
        'code': widget.jtCode,
        // 安指派工：指派到个人后进入待开工（60）；
        // 车间派工：保持原逻辑，仍为待领活（50）
        'dispatchStatus': widget.dispatchMode == 1 ? 60 : 50,
        'repairPersonnel': _repairMember!.id,
        'repairName': _repairMember!.name,
      };
      // 协助人可以有多个，逗号拼接
      if (assistantIds.isNotEmpty) {
        params['assistant'] = assistantIds;
        params['assistantName'] = assistantNames;
      }

      logger.i(params);

      var response = await ProductApi().updateUserId(params);

      if (response['code'] == 'S_T_S003') {
        showToast('分配成功');
        if (mounted) Navigator.pop(context, true);
      } else {
        showToast(response['msg']?.toString() ?? '分配失败');
      }
    } catch (e) {
      print('分配人员失败: $e');
      showToast('分配失败，请重试');
    }
  }

  /// 设为施修人（单选，替换之前的选择）
  void _setRepair(Member member) {
    setState(() {
      if (_repairMember?.id == member.id) {
        _repairMember = null;
      } else {
        _repairMember = member;
        _assistants.removeWhere((e) => e.id == member.id);
      }
    });
  }

  /// 协助人（多选，可加可减）
  void _toggleAssistant(Member member) {
    setState(() {
      if (_assistants.any((e) => e.id == member.id)) {
        _assistants.removeWhere((e) => e.id == member.id);
      } else {
        if (_repairMember?.id == member.id) {
          showToast('该人员已是施修人，不能同时作为协助人');
          return;
        }
        _assistants.add(member);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context, true);
            } else {
              Navigator.maybePop(context);
            }
          },
        ),
        title: const Text('开工点名(机统28)'),
        backgroundColor: Colors.white,
        elevation: 1,
      ),
      body: Row(
        children: [
          // 左侧：人员列表
          Container(
            width: 160,
            color: Colors.white,
            child: Column(
              children: [
                // 班组名称
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Text(
                    deptName ?? '默认班组',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                // 搜索框（固定在顶部）
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: TextField(
                    controller: _searchController,
                    decoration: const InputDecoration(
                      hintText: '搜索用户...',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      isDense: true,
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    ),
                  ),
                ),
                // 成员列表（可滚动部分）
                Expanded(
                  child: ListView(
                    children: _filteredMembers.map((member) {
                      final isSelected = member.id == _selectedMember?.id;
                      final isRepair = member.id == _repairMember?.id;
                      final isAssistant =
                          _assistants.any((e) => e.id == member.id);

                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedMember = member;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          color: isSelected ? Colors.blue[100] : Colors.white,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                member.name,
                                style: TextStyle(
                                  color: isSelected ? Colors.blue : Colors.black,
                                  fontSize: 16,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  // 施修人按钮（单选）
                                  ElevatedButton(
                                    onPressed: () => _setRepair(member),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: isRepair
                                          ? Colors.green
                                          : Colors.grey[300],
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      minimumSize: const Size(0, 0),
                                    ),
                                    child: Text(
                                      '施修人',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isRepair
                                            ? Colors.white
                                            : Colors.black,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  // 协助人按钮（多选）
                                  ElevatedButton(
                                    onPressed: () => _toggleAssistant(member),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: isAssistant
                                          ? Colors.orange
                                          : Colors.grey[300],
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      minimumSize: const Size(0, 0),
                                    ),
                                    child: Text(
                                      '协助',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isAssistant
                                            ? Colors.white
                                            : Colors.black,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          // 右侧：已选区域
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(16),
              color: Colors.grey[200],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 24),
                  const Text(
                    '已选择人员：',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 施修人
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '施修人：',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _repairMember?.name ?? '未选择',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  // 协助人（多个）
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '协助人：',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _assistants.isEmpty
                                ? '未选择'
                                : _assistants.map((e) => e.name).join('、'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        setRepairInfo();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                      ),
                      child: const Text(
                        '确认',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
