import 'dart:async';

import '../../index.dart';

class GetWorkPackage extends StatefulWidget {
  const GetWorkPackage({super.key});

  @override
  State<GetWorkPackage> createState() => _DataDisplayPageState();
}

class _DataDisplayPageState extends State<GetWorkPackage> {
  var logger = AppLogger.logger;
  // 动态类型列表
  late List<Map<String, dynamic>> dynamicTypeList = [];
  // 筛选的动态类型信息
  late Map<dynamic, dynamic> dynamciTypeSelected = {};
  //机型列表
  late List<Map<String, dynamic>> jcTypeList = [];
  // 筛选的机型列表
  late Map<String, dynamic> jcTypeListSelected = {};
  // 车号列表
  late List<Map<String, dynamic>> trainNumCodeList = [];
  // 筛选的车号信息
  late Map<dynamic, dynamic> trainNumSelected = {};
  // 作业包列表
  late WorkPackageList workPackageList = WorkPackageList(
    data: [],
  );
  // 获取用户信息
  late Permissions permissions;

  // 用于标记主修相关按钮是否正在处理操作（防止连点）
  bool _isButtonProcessing = false;

  bool mainRepairStatus = false;
  bool cancelMainRepairStatus = false;
  bool beAssistant = false;
  bool cancelAssistant = false;

  // 工序节点分组相关
  final Map<String, String> _nodeNameMap = {};    // code → name
  final Map<String, int> _nodeSortMap = {};      // code → sort 序号

  @override
  void initState() {
    super.initState();
    //初始化动力类型
    // getDynamicType();
    initData();
  }

  bool _isMe(dynamic id) =>
      id != null && id.toString() == permissions.user.userId.toString();

  /// 作业包是否已进入作业流程：此时不允许取消领活。
  /// 开工时间、状态、已做过的项数/进度，以及本次会话点过开工或进过分包页，
  /// 任一成立即视为不可取消。
  bool _isStarted(WorkPackage package) {
    final startTime = (package.startTime ?? '').toString().trim();
    final hasStart = startTime.isNotEmpty && startTime != 'null';
    final hasWorkRecord =
        (package.completeCount ?? 0) > 0 || (package.progress ?? 0) > 0;
    final code = (package.code ?? '').toString();
    final locked = code.isNotEmpty &&
        Global.packageClaimLockedCodes.contains(code);
    return hasStart ||
        hasWorkRecord ||
        locked ||
        (package.complete ?? '').toString() == '5';
  }

  /// 逗号/全角逗号/顿号/空格分隔的候选人串是否包含当前人
  bool _containsUser(dynamic raw) {
    final text = (raw ?? '').toString();
    if (text.trim().isEmpty) return false;
    final uid = permissions.user.userId.toString();
    return text
        .split(RegExp(r'[,，、;；\s]+'))
        .where((e) => e.trim().isNotEmpty)
        .any((e) => e.trim() == uid);
  }

  /// 是否为主修候选人
  bool _isMainCandidate(WorkPackage package) =>
      _containsUser(package.repairPersonnel);

  /// 是否为辅修候选人
  bool _isAssistantCandidate(WorkPackage package) =>
      _containsUser(package.assistant);

  /// 主修不可领的原因，null 表示可领
  String? _mainClaimBlockedReason(WorkPackage package) {
    if (_isStarted(package)) return '已开工或已进入作业，不能再领活';
    if (package.executorId != null) {
      return '主修已被${package.executorName ?? '他人'}领取';
    }
    if (package.assistantId == permissions.user.userId) {
      return '你已领取辅修，不能再领主修';
    }
    if (!_isMainCandidate(package)) return '你不是主修候选人';
    return null;
  }

  /// 辅修不可领的原因，null 表示可领
  String? _assistantClaimBlockedReason(WorkPackage package) {
    if (_isStarted(package)) return '已开工或已进入作业，不能再领活';
    if (package.assistantId != null) {
      return '辅修已被${package.assistantName ?? '他人'}领取';
    }
    if (package.executorId == permissions.user.userId) {
      return '你已领取主修，不能再领辅修';
    }
    if (!_isAssistantCandidate(package)) return '你不是辅修候选人';
    return null;
  }

Future<void> initData() async {
  try {
    // 动力类型与用户权限互不依赖：并行请求，少一个串行往返
    final initResults = await Future.wait<dynamic>([
      ProductApi().getDynamicType(),
      LoginApi().getpermissions(),
    ]);
    final r = initResults[0];
    final permissionResponse = initResults[1] as Permissions;

    if (r.toMapList().isEmpty) {
      logger.e('动力类型列表为空');
      return;
    }

    // 初始化动力类型选择项
    Map<String, dynamic> initDynamicTypeSelected = r.toMapList()[0];
    Map<String, dynamic> queryParameters = {
      'dynamicCode': initDynamicTypeSelected['code'],
      'pageNum': 0,
      'pageSize': 0
    };

    // 获取机型列表
    var r1 = await ProductApi().getJcType(queryParametrs: queryParameters);
    Map<String, dynamic> initJcTypeSelected = r1.toMapList()[0];
    Map<String, dynamic> queryParameters1 = {
      'typeName': initJcTypeSelected['name'],
      'pageNum': 0,
      'pageSize': 0
    };

    // 获取车号列表
    var r2 = await ProductApi().getRepairPlanList(queryParametrs: queryParameters1);
    trainNumCodeList = r2.toMapList();
    trainNumSelected = trainNumCodeList[0];

    // 获取作业包（与其他入口共用 15 秒列表缓存）
    workPackageList = await _fetchPackageList(
        (trainNumSelected['code'] ?? '').toString());

    // 更新状态
    setState(() {
      dynamicTypeList = r.toMapList();
      dynamciTypeSelected = dynamicTypeList[0];
      jcTypeList = r1.toMapList();
      jcTypeListSelected = jcTypeList[0];
      permissions = permissionResponse;
    });

    // 加载工序节点用于分组展示（车号已选中，包含 repairProcCode）；
    // 节点只影响分组标题，放到后台加载，列表先展示
    unawaited(_loadMainNodes());
  } catch (e, stackTrace) {
    logger.e('initData 方法中发生异常: $e\n堆栈信息: $stackTrace');
  }
}


  void getDynamicType() async {
    try {
      //获取动力类型
      var r = await ProductApi().getDynamicType();
      //获取用户信息
      var permissionResponse = await LoginApi().getpermissions();
      setState(() {
        dynamicTypeList = r.toMapList();
        permissions = permissionResponse;
        logger.i(permissions.toJson());
      });
    } catch (e, stackTrace) {
      logger.e('getDynamicType 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  void getJcType() async {
    try {
      Map<String, dynamic> queryParameters = {
        'dynamicCode': dynamciTypeSelected['code'],
        'pageNum': 0,
        'pageSize': 0
      };
      var r = await ProductApi().getJcType(queryParametrs: queryParameters);
      logger.i(r.toJson());
      setState(() {
        jcTypeList = r.toMapList();
      });
    } catch (e, stackTrace) {
      logger.e('getJcType 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  void getTrainNumCodeList() async {
    try {
      //构建查询车号参数
      Map<String, dynamic> queryParameters = {
        'typeName': jcTypeListSelected['name'],
        'pageNum': 0,
        'pageSize': 0
      };
      //获取车号
      var r =
          await ProductApi().getRepairPlanList(queryParametrs: queryParameters);
      setState(() {
        trainNumCodeList = r.toMapList();
      });
    } catch (e, stackTrace) {
      logger.e('getTrainNumCodeList 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  /// 加载工序节点列表（按修程 repairProcCode 过滤），构建分组映射
  Future<void> _loadMainNodes() async {
    final procCode = (trainNumSelected['repairProcCode'] ??
            trainNumSelected['repair_procode'] ??
            trainNumSelected['procCode'])
        ?.toString() ??
        '';
    logger.i('[领取作业包] _loadMainNodes repairProcCode=$procCode');
    if (!mounted) return;
    try {
      final query = <String, dynamic>{'pageNum': 0, 'pageSize': 0};
      if (procCode.isNotEmpty) query['repairProcCode'] = procCode;
      final r = await ProductApi().getRepairMainNodeAll(queryParametrs: query);
      final rows = r.rows ?? const [];
      _nodeNameMap.clear();
      _nodeSortMap.clear();
      for (int i = 0; i < rows.length; i++) {
        final code = rows[i].code?.toString() ?? '';
        if (code.isEmpty) continue;
        _nodeNameMap[code] = rows[i].name?.toString() ?? '';
        _nodeSortMap[code] = rows[i].sort ?? i;
      }
      logger.i('[领取作业包] 工序节点=${_nodeNameMap.length} 个: $_nodeNameMap');
      if (mounted) setState(() {});
    } catch (e) {
      logger.e('[领取作业包] _loadMainNodes 异常: $e');
    }
  }

  /// 按工序节点对作业包分组，并按节点 sort 顺序排列
  List<MapEntry<String, List<WorkPackage>>> _groupPackagesByMainNode(
      List<WorkPackage> packages) {
    // 1) 先分组
    final Map<String, List<WorkPackage>> grouped = {};
    for (final pkg in packages) {
      final key = pkg.repairMainNodeCode ?? '';
      grouped.putIfAbsent(key, () => []);
      grouped[key]!.add(pkg);
    }

    // 2) 按 sort 顺序排序 key
    final sortedKeys = grouped.keys.toList()
      ..sort((a, b) {
        final sa = _nodeSortMap[a] ?? 9999;
        final sb = _nodeSortMap[b] ?? 9999;
        if (sa != sb) return sa.compareTo(sb);
        // 同 sort 时按节点名排
        final na = _nodeNameMap[a] ?? '';
        final nb = _nodeNameMap[b] ?? '';
        return na.compareTo(nb);
      });

    return sortedKeys.map((k) => MapEntry(k, grouped[k]!)).toList();
  }

  /// 取分组标题：优先从映射取 name，没有就用 code，再没有用"未分组"
  String _groupTitle(String code, int count) {
    if (code.isEmpty) return '未分组作业包';
    final name = _nodeNameMap[code];
    if (name != null && name.isNotEmpty) return '$name  ($count)';
    return '工序节点：$code  ($count)';
  }

  /// 渲染分组标题（工序节点名称 + 数量徽标）
  Widget _buildGroupHeader(String title) {
    return Container(
      margin: const EdgeInsets.only(top: 16, bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFDBEAFE),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF3B82F6).withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.account_tree_rounded, size: 18, color: Color(0xFF1E40AF)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E40AF),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 按工序节点分组后，渲染「分组标题 + 组内作业包卡片」的扁平列表
  List<Widget> _buildGroupedPackageList(List<WorkPackage> packages) {
    final groups = _groupPackagesByMainNode(packages);
    final list = <Widget>[];
    for (final entry in groups) {
      list.add(_buildGroupHeader(_groupTitle(entry.key, entry.value.length)));
      for (final pkg in entry.value) {
        list.add(_buildPackageCard(pkg));
      }
    }
    return list;
  }

  /// 渲染单个作业包卡片
  Widget _buildPackageCard(WorkPackage package) {
    // 判断主修状态（用于UI配色）
    bool isExecutor = package.executorId == permissions.user.userId;
    bool hasExecutor = package.executorId != null;
    // 判断辅修状态（用于UI配色）
    bool isAssistant = package.assistantId == permissions.user.userId;
    bool hasAssistant = package.assistantId != null;

    // 领活入口：null 表示不展示（非候选人且非本人已领取）
    final Widget? claimAction = _buildClaimAction(package);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ---------- 顶部渐变条 + 标题 + 状态徽标 ----------
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
              gradient: LinearGradient(
                colors: [Color(0xFF1E40AF), Color(0xFF3B82F6)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.folder_special_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    package.name ?? '',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // 状态徽标
                if (isExecutor || isAssistant)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isExecutor) ...[
                          const Icon(Icons.star, color: Color(0xFFF59E0B), size: 14),
                          const SizedBox(width: 2),
                          const Text('主修', style: TextStyle(color: Color(0xFFB45309), fontSize: 11, fontWeight: FontWeight.w700)),
                        ],
                        if (isAssistant) ...[
                          if (isExecutor) const SizedBox(width: 4),
                          const Icon(Icons.shield, color: Color(0xFF22C55E), size: 14),
                          const SizedBox(width: 2),
                          const Text('辅修', style: TextStyle(color: Color(0xFF15803D), fontSize: 11, fontWeight: FontWeight.w700)),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
          // ---------- 主修/辅修 信息行（色块标签） ----------
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: isExecutor
                          ? const Color(0xFFFEF3C7)
                          : hasExecutor
                              ? const Color(0xFFF3F4F6)
                              : const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isExecutor
                            ? const Color(0xFFF59E0B)
                            : hasExecutor
                                ? const Color(0xFFD1D5DB)
                                : const Color(0xFF86EFAC),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.person_rounded,
                          color: isExecutor
                              ? const Color(0xFFB45309)
                              : hasExecutor
                                  ? const Color(0xFF6B7280)
                                  : const Color(0xFF16A34A),
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '主修：${package.executorName ?? (hasExecutor ? '' : '待领取')}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: isExecutor
                                  ? const Color(0xFF92400E)
                                  : hasExecutor
                                      ? const Color(0xFF374151)
                                      : const Color(0xFF166534),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: isAssistant
                          ? const Color(0xFFDBEAFE)
                          : hasAssistant
                              ? const Color(0xFFF3F4F6)
                              : const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isAssistant
                            ? const Color(0xFF3B82F6)
                            : hasAssistant
                                ? const Color(0xFFD1D5DB)
                                : const Color(0xFF86EFAC),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.support_agent_rounded,
                          color: isAssistant
                              ? const Color(0xFF1D4ED8)
                              : hasAssistant
                                  ? const Color(0xFF6B7280)
                                  : const Color(0xFF16A34A),
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '辅修：${package.assistantName ?? (hasAssistant ? '' : '待领取')}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: isAssistant
                                  ? const Color(0xFF1E40AF)
                                  : hasAssistant
                                      ? const Color(0xFF374151)
                                      : const Color(0xFF166534),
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
          // ---------- 领活入口（仅候选人/本人已领取时出现） ----------
          if (claimAction != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: SizedBox(
                height: 38,
                width: double.infinity,
                child: claimAction,
              ),
            ),
        ],
      ),
    );
  }

  /// 领活入口：已进入作业流程则完全隐藏；已领取显示取消；候选人显示统一「领活」按钮
  Widget? _buildClaimAction(WorkPackage package) {
    final me = permissions.user.userId;
    final started = _isStarted(package);
    final meMain = package.executorId == me;
    final meAssist = package.assistantId == me;

    // 已开工/已做过项点/进过分包页：取消入口直接隐藏（不是置灰）
    if (started) return null;

    // 本人已领取：只保留一个取消入口
    if (meMain || meAssist) {
      final isMain = meMain;
      return _claimActionButton(
        label: isMain ? '取消主修' : '取消辅修',
        backgroundColor:
            isMain ? const Color(0xFFEF4444) : const Color(0xFF6B7280),
        onPressed: () async {
          if (_isButtonProcessing) return;
          _isButtonProcessing = true;
          try {
            await (isMain
                ? cancelMainRepair(package.code ?? '')
                : cancelAssistantRepair(package.code ?? ''));
          } finally {
            _isButtonProcessing = false;
          }
        },
      );
    }

    // 非候选人不出现领活入口
    if (!_isMainCandidate(package) && !_isAssistantCandidate(package)) {
      return null;
    }

    // 候选人：按钮始终可点，两个角色都不可领时也能点开弹层查看原因
    return _claimActionButton(
      label: '领活',
      backgroundColor: const Color(0xFF2563EB),
      onPressed: () {
        _showClaimPicker(package);
      },
    );
  }

  Widget _claimActionButton({
    required String label,
    required Color backgroundColor,
    required VoidCallback? onPressed,
  }) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: backgroundColor,
        disabledBackgroundColor: const Color(0xFFCBD5E1),
        foregroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: onPressed,
      child: Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );
  }

  /// 弹出主修/辅修选择；不可领取的角色置灰并展示原因。
  /// 两个角色都不可领时也允许打开，便于用户看到具体原因。
  Future<void> _showClaimPicker(WorkPackage package) async {
    final mainReason = _mainClaimBlockedReason(package);
    final assistReason = _assistantClaimBlockedReason(package);

    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 14, 20, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '选择领活方式',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                ),
              ),
              _claimOptionTile(
                title: '领取主修',
                subtitle: mainReason,
                icon: Icons.person_rounded,
                color: const Color(0xFFF59E0B),
                onTap: () => Navigator.pop(ctx, 'main'),
              ),
              _claimOptionTile(
                title: '领取辅修',
                subtitle: assistReason,
                icon: Icons.support_agent_rounded,
                color: const Color(0xFF2563EB),
                onTap: () => Navigator.pop(ctx, 'assist'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  '取消',
                  style: TextStyle(color: Color(0xFF64748B)),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );

    if (!mounted || choice == null) return;
    if (choice == 'main') {
      await beMainRepair(package.code ?? '');
    } else if (choice == 'assist') {
      await beAssistantRepair(package.code ?? '');
    }
  }

  Widget _claimOptionTile({
    required String title,
    required String? subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    final enabled = subtitle == null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Material(
        color: enabled ? const Color(0xFFF8FAFC) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 22,
                  color: enabled ? color : const Color(0xFF94A3B8),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: enabled
                              ? const Color(0xFF1E293B)
                              : const Color(0xFF94A3B8),
                        ),
                      ),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            subtitle,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (enabled)
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF94A3B8),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  WorkPackage? _findPackage(String code) {
    for (final p in workPackageList.data ?? const <WorkPackage>[]) {
      if (p.code == code) return p;
    }
    return null;
  }

  /// 领活/取消成功后立即刷新按钮与人员信息，不再等待整包接口回读
  void _applyClaimLocally(WorkPackage? pkg,
      {required bool main, required bool claimed}) {
    if (pkg == null) return;
    final user = permissions.user;
    final name = (user.nickName ?? user.userName ?? '').toString();
    if (main) {
      pkg.executorId = claimed ? user.userId : null;
      pkg.executorName = claimed ? name : null;
    } else {
      pkg.assistantId = claimed ? user.userId : null;
      pkg.assistantName = claimed ? name : null;
    }
    if (mounted) setState(() {});
  }

  /// 先乐观更新，接口失败再回滚；成功后后台静默刷新，不阻塞按钮反馈
  Future<void> _doClaim(String code,
      {required bool main, required bool claim}) async {
    final pkg = _findPackage(code);
    // 已开工/已有作业记录禁止取消领活（防止过期 UI 或并发下的误操作）
    if (!claim && pkg != null && _isStarted(pkg)) {
      SmartDialog.showToast('已开工，不能取消领活');
      return;
    }
    final prevId = main ? pkg?.executorId : pkg?.assistantId;
    final prevName = main ? pkg?.executorName : pkg?.assistantName;

    _applyClaimLocally(pkg, main: main, claimed: claim);

    final result = claim
        ? (main
            ? await ProductApi().beMainRepair([code])
            : await ProductApi().beAssistantRepair([code]))
        : (main
            ? await ProductApi().cancelMainRepair([code])
            : await ProductApi().cancelAssistantRepair([code]));
    if (!mounted) return;
    final text = result.toastText;
    final success = result.ok && text.contains('成功');
    SmartDialog.showToast(text);
    if (!success) {
      // 后端拒绝（如已被他人选择）时回滚乐观状态
      if (pkg != null) {
        if (main) {
          pkg.executorId = prevId;
          pkg.executorName = prevName;
        } else {
          pkg.assistantId = prevId;
          pkg.assistantName = prevName;
        }
        setState(() {});
      }
    }
    // 后台回读真实状态；领活不涉及车号变化，无需重复加载工序节点。
    // force=true 确保复用旧在途请求时不会把乐观状态覆盖回去
    unawaited(getWorkPackage(reloadNodes: false, force: true));
  }

  // 成为主修
  Future<void> beMainRepair(String code) =>
      _doClaim(code, main: true, claim: true);

  // 取消主修
  Future<void> cancelMainRepair(String code) =>
      _doClaim(code, main: true, claim: false);

  //成为辅修
  Future<void> beAssistantRepair(String code) =>
      _doClaim(code, main: false, claim: true);

  //取消辅修
  Future<void> cancelAssistantRepair(String code) =>
      _doClaim(code, main: false, claim: false);

  // 同一车号的列表请求复用；车号切换时不能复用旧车号的在途请求
  Future<void>? _packageInflight;
  String? _packageInflightTrainCode;

  // 列表按车号+用户缓存：与检修作业页一致的 15 秒 TTL，避免返回列表/切页重复拉整包
  static final Map<String, WorkPackageList> _packageListCache = {};
  static final Map<String, int> _packageListCacheAt = {};
  static const Duration _packageListCacheTtl = Duration(seconds: 15);

  String _packageCacheKey(String trainCode) =>
      '${trainCode}_${Global.profile.permissions?.user.userId ?? ''}';

  Future<void> getWorkPackage(
      {bool reloadNodes = true, bool force = false}) async {
    final trainCode = (trainNumSelected['code'] ?? '').toString();
    final inflight = _packageInflight;
    if (inflight != null && _packageInflightTrainCode == trainCode) {
      if (!force) return inflight;
      // 领活后的回读必须等旧请求结束再发新请求，否则旧响应会把乐观状态覆盖回去
      await inflight;
    }
    final future = _loadPackages(
      trainEntryCode: trainCode,
      reloadNodes: reloadNodes,
      force: force,
    );
    _packageInflight = future;
    _packageInflightTrainCode = trainCode;
    try {
      await future;
    } finally {
      if (identical(_packageInflight, future)) {
        _packageInflight = null;
        _packageInflightTrainCode = null;
      }
    }
  }

  /// 获取列表（命中 15 秒 TTL 缓存则直接返回），成功后写入缓存。
  /// 领活/开工后的回读传 force=true，忽略缓存拿后端真实状态。
  Future<WorkPackageList> _fetchPackageList(String trainCode,
      {bool force = false}) async {
    final cacheKey = _packageCacheKey(trainCode);
    if (!force) {
      final cached = _packageListCache[cacheKey];
      final at = _packageListCacheAt[cacheKey];
      final fresh = cached != null &&
          at != null &&
          DateTime.now().millisecondsSinceEpoch - at <
              _packageListCacheTtl.inMilliseconds;
      if (fresh) {
        logger.i('[领取作业包] 命中列表缓存，跳过重复请求 车号=$trainCode');
        return cached;
      }
    }
    final r = await ProductApi()
        .getWorkPackage(queryParametrs: {'trainEntryCode': trainCode});
    final list = r.data;
    if (list != null && list.isNotEmpty) {
      _packageListCache[cacheKey] = r;
      _packageListCacheAt[cacheKey] = DateTime.now().millisecondsSinceEpoch;
    }
    return r;
  }

  Future<void> _loadPackages(
      {required String trainEntryCode,
      required bool reloadNodes,
      bool force = false}) async {
    try {
      final r =
          await _fetchPackageList(trainEntryCode, force: force);
      if (!mounted) return;
      // 车号已切换：旧车号的慢响应不能再覆盖当前列表
      if ((trainNumSelected['code'] ?? '').toString() != trainEntryCode) return;
      setState(() {
        workPackageList = r;
      });
      // 不要在这里 toJson()：整包可能内嵌上百项点，序列化会拖慢列表刷新
      logger.i('领取作业包列表条数=${workPackageList.data?.length ?? 0}');

      // 车号变更时，重新加载工序节点（分组依赖 repairProcCode）
      if (reloadNodes) unawaited(_loadMainNodes());
    } catch (e, stackTrace) {
      logger.e('getWorkPackage 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: const Text('领取作业包'),
        backgroundColor: const Color(0xFF1E40AF),
        elevation: 0,
        centerTitle: true,
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    return Container(
      width: MediaQuery.of(context).size.width,
      decoration: const BoxDecoration(color: Color(0xFFF1F5F9)),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: <Widget>[
          // ========== 顶部渐变标题卡 ==========
          Container(
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(
                colors: [Color(0xFF1E40AF), Color(0xFF3B82F6)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.blue.withOpacity(0.25),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.workspace_premium_rounded,
                    color: Colors.white,
                    size: 32,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '领取作业包',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '共 ${workPackageList.data?.length ?? 0} 个作业包待领取',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // ========== 筛选条件区（白色圆角卡片） ==========
          Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              children: [
                ZjcFormSelectCell(
                  title: '动力类型',
                  text: dynamciTypeSelected['name'],
                  hintText: '请选择',
                  showRedStar: true,
                  clickCallBack: () {
                    if (dynamicTypeList.isEmpty) {
                      showToast('无动力类型选择');
                    } else {
                      ZjcCascadeTreePicker.show(
                        context,
                        data: dynamicTypeList,
                        labelKey: 'name',
                        valueKey: 'code',
                        childrenKey: 'children',
                        title: '选择动力类型',
                        clickCallBack: (selectItem, selectArr) {
                          logger.i(selectArr);
                          setState(() {
                            dynamciTypeSelected['code'] = selectItem['code'];
                            dynamciTypeSelected['name'] = selectItem['name'];
                            getJcType();
                          });
                        },
                      );
                    }
                  },
                ),
                ZjcFormSelectCell(
                  title: '机型',
                  text: jcTypeListSelected['name'],
                  hintText: '请选择',
                  showRedStar: true,
                  clickCallBack: () {
                    if (jcTypeList.isEmpty) {
                      showToast('无机型可以选择');
                    } else {
                      ZjcCascadeTreePicker.show(
                        context,
                        data: jcTypeList,
                        labelKey: 'name',
                        valueKey: 'code',
                        childrenKey: 'children',
                        title: '选择机型',
                        clickCallBack: (selectItem, selectArr) {
                          setState(() {
                            logger.i(selectArr);
                            jcTypeListSelected['name'] = selectItem['name'];
                            getTrainNumCodeList();
                          });
                        },
                      );
                    }
                  },
                ),
                ZjcFormSelectCell(
                  title: '车号',
                  text: trainNumSelected['trainNum'],
                  hintText: '请选择',
                  showRedStar: true,
                  clickCallBack: () {
                    if (trainNumCodeList.isEmpty) {
                      showToast('无车号可以选择');
                    } else {
                      ZjcCascadeTreePicker.show(
                        context,
                        data: trainNumCodeList,
                        labelKey: 'trainNum',
                        valueKey: 'code',
                        childrenKey: 'children',
                        title: '选择车号',
                        clickCallBack: (selectItem, selectArr) {
                          setState(() {
                            logger.i(selectArr);
                            trainNumSelected['trainNum'] = selectItem['trainNum'];
                            trainNumSelected['code'] = selectItem['code'];
                            getWorkPackage();
                          });
                        },
                      );
                    }
                  },
                ),
              ],
            ),
          ),
          // ========== 作业包列表（按工序节点分组） ==========
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: (workPackageList.data != null &&
                      workPackageList.data!.isNotEmpty)
                  ? _buildGroupedPackageList(workPackageList.data!)
                  : [
                      Container(
                        margin: const EdgeInsets.fromLTRB(12, 24, 12, 0),
                        padding: const EdgeInsets.all(32),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.05),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: const Column(
                          children: [
                            Icon(Icons.inbox_rounded, size: 56, color: Color(0xFF94A3B8)),
                            SizedBox(height: 12),
                            Text('暂无作业包信息', style: TextStyle(fontSize: 15, color: Color(0xFF64748B))),
                            SizedBox(height: 4),
                            Text('请选择动力类型、机型和车号后查看', style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
                          ],
                        ),
                      ),
                    ],
            ),
          ),
        ],
      ),
    );
  }
}
