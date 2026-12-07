import 'package:intl/intl.dart';
import 'package:jcjx_phone/routes/production/jt28_search.dart';
import 'package:jcjx_phone/routes/production/jt_assign.dart';
import 'package:jcjx_phone/routes/production/jt_assign_team.dart';
import 'package:jcjx_phone/routes/production/mutual_assign.dart';
import 'package:jcjx_phone/routes/production/special_assign.dart';
import '../../../index.dart';

class TrainRepairPageManage extends StatefulWidget {
  const TrainRepairPageManage({super.key});

  @override
  State<TrainRepairPageManage> createState() => _TrainRepairPageManageState();
}

class _TrainRepairPageManageState extends State<TrainRepairPageManage> {
  int _currentTab = 0; // 0: 在整机车，1: 已整机车

  // 创建 Logger 实例
  var logger = AppLogger.logger;

  int num = 0;

  int count1 = 0;

  int count2 = 0;

  int count3 = 0;

  String _currentProcTag = '';

  List<Map<String, dynamic>> repairTrainInfo = [];

  bool _isLoading = true; // 添加加载状态标识
  bool _loadError = false; // 加载失败且无任何缓存时为 true
  static const double _tabSwitchVelocityThreshold = 250.0;
  final Map<int, bool> _tabLoading = {0: false, 1: false, 2: false};

  void _logTagged(String tag, String message) {
    logger.i('$tag $message');
  }

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  // 初始化数据加载
  Future<void> _loadInitialData() async {
    // 1. 登录预加载正在进行 → 复用同一个 Future
    final inFlight = Global.awaitRepairTrainPreload();
    if (inFlight != null) {
      await inFlight;
    } else if (Global.isRepairTrainDataLoaded) {
      // 2. 已有成功缓存 → 立即展示，后台静默刷新，退出重进不转圈
      _adoptGlobalCache();
      Global.startRepairTrainPreload();
      return;
    } else {
      // 3. 无缓存无在途请求 → 主动加载（一次拉全部三个修程）
      await Global.startRepairTrainPreload();
    }

    if (!mounted) return;
    if (Global.isRepairTrainDataLoaded) {
      _adoptGlobalCache();
    } else if (_globalCacheHasAnyData()) {
      _adoptGlobalCache();
      showToast('数据刷新失败，当前为上次缓存数据');
    } else {
      setState(() {
        _isLoading = false;
        _loadError = true;
      });
    }
  }

  bool _globalCacheHasAnyData() =>
      Global.cachedRepairMainNodeInfoC4.isNotEmpty ||
      Global.cachedRepairMainNodeInfoC5.isNotEmpty ||
      Global.cachedRepairMainNodeInfoLinXiu.isNotEmpty;

  // 采用 Global 缓存并刷新本页状态
  void _adoptGlobalCache() {
    setState(() {
      repairMainNodeInfo = Global.cachedRepairMainNodeInfoC4;
      repairMainNodeInfo1 = Global.cachedRepairMainNodeInfoC5;
      repairMainNodeInfo2 = Global.cachedRepairMainNodeInfoLinXiu;
      count1 = count2 = count3 = 0;
      for (final e in repairMainNodeInfo) {
        count1 += (e['count'] as int? ?? 0);
      }
      for (final e in repairMainNodeInfo1) {
        count2 += (e['count'] as int? ?? 0);
      }
      for (final e in repairMainNodeInfo2) {
        count3 += (e['count'] as int? ?? 0);
      }
      _isLoading = false;
      _loadError = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadFirstProcessNode(_currentTab);
    });
  }

  // 点击错误态“重新加载”
  Future<void> _retryLoad() async {
    setState(() {
      _isLoading = true;
      _loadError = false;
    });
    await Global.startRepairTrainPreload();
    if (!mounted) return;
    if (Global.isRepairTrainDataLoaded || _globalCacheHasAnyData()) {
      _adoptGlobalCache();
    } else {
      setState(() {
        _isLoading = false;
        _loadError = true;
      });
    }
  }

  // 下拉强制刷新
  Future<void> _onPullRefresh() async {
    await Global.startRepairTrainPreload();
    if (!mounted) return;
    if (Global.isRepairTrainDataLoaded) {
      _adoptGlobalCache();
    } else {
      showToast('刷新失败，请稍后重试');
    }
  }

  //C4
  List<Map<String, dynamic>> repairMainNodeInfo = [];

  //C5
  List<Map<String, dynamic>> repairMainNodeInfo1 = [];

  //临修
  List<Map<String, dynamic>> repairMainNodeInfo2 = [];

  List<Map<String, dynamic>> _safeTrainEntryList(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value
        .map((e) =>
            e is Map<String, dynamic> ? e : Map<String, dynamic>.from(e as Map))
        .toList();
  }

  String _procScheduleKey(String procCode, String scheduleName) =>
      '${procCode}_$scheduleName';

  String? _currentScheduleTag;

  List<Map<String, dynamic>> _extractScheduleNodesFromProc(
      Map<String, dynamic> proc) {
    final trains = _safeTrainEntryList(proc['trainEntryList']);
    if (trains.isEmpty) return [];
    final Map<String, Map<String, dynamic>> scheduleMap = {};
    for (final t in trains) {
      final sName =
          (t['scheduleNodeName'] ?? t['currentScheduleNodeName'] ?? '未排程')
              .toString()
              .trim();
      final key = sName.isEmpty ? '未排程' : sName;
      if (!scheduleMap.containsKey(key)) {
        final sCode = (t['scheduleNodeCode'] ?? '').toString();
        final sSort = t['scheduleNodeSort'] is int
            ? t['scheduleNodeSort'] as int
            : (t['scheduleSort'] is int ? t['scheduleSort'] as int : 9999);
        scheduleMap[key] = {
          'scheduleNodeName': key,
          'scheduleNodeCode': sCode,
          'sort': sSort,
          'count': 0,
          'trainEntryList': <Map<String, dynamic>>[],
        };
      }
      scheduleMap[key]!['count'] =
          (scheduleMap[key]!['count'] as int) + 1;
      (scheduleMap[key]!['trainEntryList'] as List<Map<String, dynamic>>)
          .add(t);
    }
    final list = scheduleMap.values.toList();
    list.sort((a, b) {
      final sa = a['sort'] is int ? a['sort'] as int : 9999;
      final sb = b['sort'] is int ? b['sort'] as int : 9999;
      if (sa != sb) return sa.compareTo(sb);
      return (a['scheduleNodeName'] as String)
          .compareTo(b['scheduleNodeName'] as String);
    });
    return list;
  }

  Future<void> _ensureTabData(int tabIndex) async {
    if (_tabLoading[tabIndex] == true) return;
    if (tabIndex == 0 && repairMainNodeInfo.isNotEmpty) return;
    if (tabIndex == 1 && repairMainNodeInfo1.isNotEmpty) return;
    if (tabIndex == 2 && repairMainNodeInfo2.isNotEmpty) return;

    _logTagged('[机车派工][ENSURE_TAB]', 'tabIndex=$tabIndex');
    setState(() {
      _tabLoading[tabIndex] = true;
    });
    try {
      // 统一走 Global 预加载（在途则复用），完成后只同步本 tab
      await Global.startRepairTrainPreload();
      if (!mounted) return;
      _adoptGlobalCache();
    } finally {
      if (mounted) {
        setState(() {
          _tabLoading[tabIndex] = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _buildAppBar(),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _loadError
              ? _buildErrorView()
              : RefreshIndicator(
                  onRefresh: _onPullRefresh,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragEnd: (details) {
                      final velocity = details.primaryVelocity ?? 0;
                      if (velocity.abs() < _tabSwitchVelocityThreshold) return;
                      if (velocity < 0 && _currentTab < 2) {
                        _setTab(_currentTab + 1);
                      } else if (velocity > 0 && _currentTab > 0) {
                        _setTab(_currentTab - 1);
                      }
                    },
                    child: _buildLocomotiveList(_currentTab == 0
                        ? repairMainNodeInfo
                        : _currentTab == 1
                            ? repairMainNodeInfo1
                            : repairMainNodeInfo2),
                  ),
                ),
    );
  }

  // 加载失败视图：给出重试入口，不再让用户对着空页面
  Widget _buildErrorView() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off, size: 64, color: Colors.grey[400]),
          const SizedBox(height: 12),
          const Text('数据加载失败，请检查网络后重试',
              style: TextStyle(color: Colors.grey)),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _isLoading ? null : _retryLoad,
            icon: const Icon(Icons.refresh),
            label: const Text('重新加载'),
          ),
        ],
      ),
    );
  }

  /// 构建顶部导航栏（含标签切换+红点提示）

  AppBar _buildAppBar() {
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.chevron_left, color: Colors.black),
        onPressed: () => Navigator.pop(context),
      ),
      title: const Text(
        '机车派工',
        style: TextStyle(color: Colors.black),
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
      ),
      backgroundColor: Colors.white,
      elevation: 1,
      actions: [
        TextButton.icon(
          onPressed: _showTrainSearchDialog,
          icon: const Icon(Icons.search, color: Colors.black),
          label: const Text(
            '车号搜索',
            style: TextStyle(color: Colors.black),
          ),
        ),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(48),
        child: Container(
          color: Colors.white,
          child: Row(
            children: [
              // 标签：C4（带红点）
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    _setTab(0);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: _currentTab == 0
                              ? Colors.blue
                              : Colors.transparent,
                          width: 3.0,
                        ),
                      ),
                    ),
                    child: Stack(
                      alignment: Alignment.topRight,
                      children: [
                        Center(
                          child: Text(
                            'C4',
                            style: TextStyle(
                              fontSize: 18,
                              color:
                                  _currentTab == 0 ? Colors.blue : Colors.grey,
                              fontWeight: _currentTab == 0
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        // 红点提示（动态显示）
                        if (count1 > 0)
                          Container(
                            width: 22,
                            height: 22,
                            margin: const EdgeInsets.only(right: 12, top: 2),
                            decoration: const BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '$count1',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              // 标签：C5
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    _setTab(1);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: _currentTab == 1
                              ? Colors.green
                              : Colors.transparent,
                          width: 3.0,
                        ),
                      ),
                    ),
                    child: Stack(
                      alignment: Alignment.topRight,
                      children: [
                        Center(
                          child: Text(
                            'C5',
                            style: TextStyle(
                              fontSize: 18,
                              color:
                                  _currentTab == 1 ? Colors.green : Colors.grey,
                              fontWeight: _currentTab == 1
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        // 红点提示（动态显示）
                        if (count2 > 0)
                          Container(
                            width: 22,
                            height: 22,
                            margin: const EdgeInsets.only(right: 12, top: 2),
                            decoration: const BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '$count2',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    _setTab(2);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: _currentTab == 2
                              ? Colors.orange
                              : Colors.transparent,
                          width: 3.0,
                        ),
                      ),
                    ),
                    child: Stack(
                      alignment: Alignment.topRight,
                      children: [
                        Center(
                          child: Text(
                            '临修',
                            style: TextStyle(
                              fontSize: 18,
                              color: _currentTab == 2
                                  ? Colors.orange
                                  : Colors.grey,
                              fontWeight: _currentTab == 2
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        // 红点提示（动态显示）
                        if (count3 > 0)
                          Container(
                            width: 22,
                            height: 22,
                            margin: const EdgeInsets.only(right: 12, top: 2),
                            decoration: const BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '$count3',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _setTab(int tabIndex) {
    if (_currentTab == tabIndex) return;
    setState(() {
      _currentTab = tabIndex;
    });
    Future.microtask(() => _loadFirstProcessNode(tabIndex));
    Future.microtask(() => _ensureTabData(tabIndex));
  }

  /// 加载指定标签的第一个工序节点内容
  void _loadFirstProcessNode(int tabIndex) {
    // 根据标签索引选择对应的工序节点数据
    List<Map<String, dynamic>> procList = [];
    if (tabIndex == 0) {
      procList = repairMainNodeInfo;
    } else if (tabIndex == 1) {
      procList = repairMainNodeInfo1;
    } else if (tabIndex == 2) {
      procList = repairMainNodeInfo2;
    }

    // 更新工序节点页面数据
    repairMainNodePage = procList;

    // 如果工序节点列表不为空，自动选择第一个
    if (procList.isNotEmpty) {
      final firstProc = procList[0];
      _currentProcTag = firstProc['repairMainNodeCode'];
      final scheduleNodes = _extractScheduleNodesFromProc(firstProc);
      if (scheduleNodes.isNotEmpty) {
        final firstSchedule = scheduleNodes[0];
        _currentScheduleTag =
            _procScheduleKey(_currentProcTag, firstSchedule['scheduleNodeName']);
        repairTrainInfo = _safeTrainEntryList(firstSchedule['trainEntryList']);
        _logTagged(
          '[机车派工][FIRST_PROC]',
          'tabIndex=$tabIndex procCode=${(_currentProcTag).toString()} '
              'procName=${(firstProc['repairMainNodeName'] ?? '').toString()} '
              'scheduleName=${(firstSchedule['scheduleNodeName'] ?? '').toString()} '
              'trainCount=${repairTrainInfo.length}',
        );
      } else {
        _currentScheduleTag = null;
        repairTrainInfo = [];
        _logTagged(
          '[机车派工][FIRST_PROC]',
          'tabIndex=$tabIndex procCode=${(_currentProcTag).toString()} '
              'procName=${(firstProc['repairMainNodeName'] ?? '').toString()} '
              'scheduleNodesEmpty=true',
        );
      }
    } else {
      // 如果没有工序节点，清空相关数据
      _currentProcTag = '';
      _currentScheduleTag = null;
      repairTrainInfo = [];
      _logTagged(
          '[机车派工][FIRST_PROC_EMPTY]', 'tabIndex=$tabIndex procListEmpty=true');
    }
  }

  Widget _buildLocomotiveList(List<Map<String, dynamic>> repairTrain) {
    //纵向修改信息
    return Row(
      children: [
        Container(
          width: 100,
          decoration: const BoxDecoration(
            border: Border(
              right: BorderSide(color: Colors.grey, width: 0.5),
            ),
          ),
          child: _buildProcTagList(),
        ),
        // 右侧机车详细信息
        Expanded(
          child: _buildLocomotiveDetailList(),
        ),
      ],
    );
  }

  /// 构建工序节点标签列表
  List<Map<String, dynamic>> repairMainNodePage = [];
  Widget _buildProcTagList() {
    if (_currentTab == 0) {
      repairMainNodePage = repairMainNodeInfo;
    } else if (_currentTab == 1) {
      repairMainNodePage = repairMainNodeInfo1;
    } else if (_currentTab == 2) {
      repairMainNodePage = repairMainNodeInfo2;
    }
    return ListView.builder(
      // 内容不满一屏也可滚动，配合外层下拉刷新
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: repairMainNodePage.length,
      itemBuilder: (context, index) {
        final proc = repairMainNodePage[index];
        final count = proc['count'] is int ? proc['count'] as int : 0;
        final isProcSelected = _currentProcTag == proc['repairMainNodeCode'];
        final scheduleNodes = isProcSelected
            ? _extractScheduleNodesFromProc(proc)
            : <Map<String, dynamic>>[];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: () {
                // 处理标签点击事件
                _onProcTagTap(proc);
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: scheduleNodes.isEmpty
                        ? BorderSide(color: Colors.grey.shade300, width: 0.5)
                        : BorderSide.none,
                  ),
                  color: isProcSelected
                      ? Colors.blue.withOpacity(0.08)
                      : Colors.white,
                ),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        proc['repairMainNodeName'] ?? '',
                        style: TextStyle(
                          fontSize: 14,
                          color: isProcSelected
                              ? Colors.blue
                              : Colors.black,
                          fontWeight: isProcSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                        textAlign: TextAlign.left,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 2,
                      ),
                    ),
                    if (count != 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        constraints:
                            const BoxConstraints(minWidth: 20, minHeight: 20),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.red,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$count',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            // 工序节点下的排程节点子层级
            if (isProcSelected && scheduleNodes.isNotEmpty)
              ...scheduleNodes.map((sched) {
                final sName = (sched['scheduleNodeName'] ?? '').toString();
                final sCount = sched['count'] is int ? sched['count'] as int : 0;
                final sKey = _procScheduleKey(
                    proc['repairMainNodeCode'].toString(), sName);
                final isSchedSelected = _currentScheduleTag == sKey;
                return GestureDetector(
                  onTap: () {
                    _onScheduleTagTap(proc, sched);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 12, horizontal: 8),
                    margin: const EdgeInsets.only(left: 12),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                            color: Colors.grey.shade300, width: 0.5),
                        left: BorderSide(
                          color: isSchedSelected
                              ? Colors.amber
                              : Colors.grey.shade300,
                          width: 2,
                        ),
                      ),
                      color: isSchedSelected
                          ? Colors.amber.withOpacity(0.1)
                          : Colors.grey.shade50,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.schedule,
                          size: 14,
                          color: isSchedSelected
                              ? Colors.amber[800]
                              : Colors.grey,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            sName,
                            style: TextStyle(
                              fontSize: 13,
                              color: isSchedSelected
                                  ? Colors.amber[900]
                                  : Colors.black87,
                              fontWeight: isSchedSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                            textAlign: TextAlign.left,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 2,
                          ),
                        ),
                        if (sCount != 0) ...[
                          const SizedBox(width: 6),
                          Container(
                            constraints: const BoxConstraints(
                                minWidth: 18, minHeight: 18),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: isSchedSelected
                                  ? Colors.amber[800]
                                  : Colors.orange,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text(
                              '$sCount',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }).toList(),
          ],
        );
      },
    );
  }

  /// 工序标签点击事件
  void _onProcTagTap(Map<String, dynamic> proc) {
    final scheduleNodes = _extractScheduleNodesFromProc(proc);
    setState(() {
      _currentProcTag = proc['repairMainNodeCode'];
      if (scheduleNodes.isNotEmpty) {
        final firstSchedule = scheduleNodes[0];
        _currentScheduleTag = _procScheduleKey(
            _currentProcTag, firstSchedule['scheduleNodeName']);
        repairTrainInfo = _safeTrainEntryList(firstSchedule['trainEntryList']);
      } else {
        _currentScheduleTag = null;
        repairTrainInfo = [];
      }
    });
    showToast('切换到工序: ${proc['repairMainNodeName']}');
  }

  /// 排程节点标签点击事件
  void _onScheduleTagTap(Map<String, dynamic> proc, Map<String, dynamic> sched) {
    setState(() {
      _currentProcTag = proc['repairMainNodeCode'];
      _currentScheduleTag = _procScheduleKey(
          _currentProcTag, sched['scheduleNodeName']);
      repairTrainInfo = _safeTrainEntryList(sched['trainEntryList']);
    });
    showToast('排程节点: ${sched['scheduleNodeName']}');
  }

  void _showTrainSearchDialog() {
    TextEditingController controller = TextEditingController();
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('车号查询'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(
              hintText: '请输入车号',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () {
                String trainNum = controller.text.trim();
                if (trainNum.isNotEmpty) {
                  _searchTrainByNum(trainNum);
                  Navigator.of(context).pop();
                } else {
                  showToast('请输入车号');
                }
              },
              child: const Text('查询'),
            ),
          ],
        );
      },
    );
  }

  /// 根据车号搜索机车
  void _searchTrainByNum(String trainNum) {
    // 查找包含该车号的机车信息
    List<Map<String, dynamic>> foundTrains = [];

    // 遍历所有工序下的机车数据
    void searchInNodeList(List<Map<String, dynamic>> nodeList) {
      for (var node in nodeList) {
        if (node['trainEntryList'] is List) {
          for (var train in node['trainEntryList']) {
            if (train is Map<String, dynamic> &&
                (train['trainNum']?.toString().contains(trainNum) ?? false)) {
              foundTrains.add(train);
            }
          }
        }
      }
    }

    // 在所有三个标签页中搜索
    searchInNodeList(repairMainNodeInfo);
    searchInNodeList(repairMainNodeInfo1);
    searchInNodeList(repairMainNodeInfo2);

    if (foundTrains.isNotEmpty) {
      setState(() {
        repairTrainInfo = foundTrains;
      });
      showToast('找到 ${foundTrains.length} 条记录');
    } else {
      showToast('未找到相关车号');
    }
  }

  /// 构建机车详细信息列表
  Widget _buildLocomotiveDetailList() {
    final isTabLoading = _tabLoading[_currentTab] == true;
    if (isTabLoading && repairTrainInfo.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (repairTrainInfo.isEmpty) {
      return const Center(
        child: Text('暂无机车数据', style: TextStyle(color: Colors.grey)),
      );
    }
    return ListView.builder(
      // 内容不满一屏也可滚动，配合外层下拉刷新
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: repairTrainInfo.length,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemBuilder: (context, index) {
        final loco = repairTrainInfo[index];
        final timeFormat = DateFormat('yyyy-MM-dd HH:mm:ss');
        return GestureDetector(
          onTap: () {
            if (repairTrainInfo.isNotEmpty && index < repairTrainInfo.length) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) =>
                      PreparationDetailPage(locoInfo: repairTrainInfo[index]),
                ),
              );
            }
          },
          child: Card(
            margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. 机车编号 + 入段时间
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${loco['typeName'] ?? ''}-${formatTrainNumWithEnds(loco['trainNum'], loco['ends'])}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                      const SizedBox(height: 8),
                      if (loco['arrivePlatformTime'] != null)
                        Text(
                          "入段时间: ${timeFormat.format(DateTime.parse(loco['arrivePlatformTime']))}",
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      const SizedBox(height: 8),
                      Text(
                        "停留机车地点：${loco['stopPlace'] != "null-null" ? loco['stopPlace'] : ''}",
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 2,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "工序节点：${loco['repairMainNodeName'] != '' ? loco['repairMainNodeName'] : ''}",
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 2,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "排程节点：${(loco['scheduleNodeName'] ?? loco['currentScheduleNodeName'] ?? '') != '' ? (loco['scheduleNodeName'] ?? loco['currentScheduleNodeName'] ?? '') : ''}",
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 2,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "工序转入时间：${loco['mainNodeChangeTime'] != null ? timeFormat.format(DateTime.parse(loco['mainNodeChangeTime'])) : ''}",
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "计划转出时间：${loco['theoreticEndTime'] != null ? timeFormat.format(DateTime.parse(loco['theoreticEndTime'])) : ''}",
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ],
                  ),

                  const SizedBox(height: 8),

                  // 自检、互检、专检信息展示
                  Row(
                    children: [
                      Expanded(
                        child: _buildInspectionItem('自检',
                            loco['taskCertainPackageCount']?.toString() ?? '0'),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _buildInspectionItem('互检',
                            loco['mutualInspectionCount']?.toString() ?? '0'),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _buildInspectionItem('专检',
                            loco['specialInspectionCount']?.toString() ?? '0'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// 辅助方法：构建待办任务项（标签+数值）
  Widget _buildTodoItem(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(right: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              color: Colors.grey,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  /// 辅助方法：构建检查项（标签+数值）
  Widget _buildInspectionItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            color: Colors.grey,
          ),
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
      ],
    );
  }
}

/// 辅助方法：构建信息项（标签+值）
Widget _buildInfoItem(String label, String value) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          fontSize: 14,
          color: Colors.grey,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        value,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
      ),
    ],
  );
}

/// 辅助方法：构建待办任务项（标签+数值）
Widget _buildTodoItem(String label, String value) {
  return Padding(
    padding: const EdgeInsets.only(right: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            color: Colors.grey,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    ),
  );
}

//机车派工详情
class PreparationDetailPage extends StatefulWidget {
  //主流程节点主键
  final String? repairMainCode;
  //机车信息
  final Map<String, dynamic>? locoInfo;

  const PreparationDetailPage({Key? key, this.locoInfo, this.repairMainCode})
      : super(key: key);

  @override
  _PreparationDetailPageState createState() => _PreparationDetailPageState();
}

class _PreparationDetailPageState extends State<PreparationDetailPage> {
  Map<String, dynamic> numberInfo = {};

  // 批量派工用的 dept/team 缓存
  final List<Map<String, dynamic>> _deptList = [];
  final Map<int, List<Map<String, dynamic>>> _teamsByDeptId = {};
  bool _loadingDept = false;

  //获取待作业数量
  void getNumber() async {
    Map<String, dynamic> params = {
      'trainEntryCode': widget.locoInfo?['code'],
      'userId': Global.profile.permissions?.user.userId
    };
    try {
      var r =
          await ProductApi().getTaskDistributionStatus(queryParametrs: params);
      if (mounted) {
        setState(() {
          if (r is Map) {
            numberInfo = Map<String, dynamic>.from(r);
          } else if (r is Map<String, dynamic>) {
            numberInfo = r;
          }
        });
      }
    } catch (e) {
      // 处理错误情况
      print('Error fetching package and inspection statistics: $e');
    }
  }

  // ===== 批量派工相关 =====

  Future<void> _loadDepts() async {
    if (_loadingDept || _deptList.isNotEmpty) return;
    _loadingDept = true;
    try {
      final res = await ProductApi().getDeptTreeByParentIdList(
        queryParametrs: {'parentIdList': 101},
      );
      if (res is List && res.isNotEmpty) {
        final children = res.first['children'];
        if (children is List) {
          for (final e in children) {
            if (e is Map) _deptList.add(Map<String, dynamic>.from(e));
          }
        }
      }
    } catch (e) {
      debugPrint('加载车间失败: $e');
    } finally {
      _loadingDept = false;
    }
  }

  Future<void> _loadTeamsForDept(int deptId) async {
    if (_teamsByDeptId.containsKey(deptId)) return;
    try {
      final res = await ProductApi().getDeptTreeByParentIdList(
        queryParametrs: {'parentIdList': deptId},
      );
      final teams = <Map<String, dynamic>>[];
      if (res is List && res.isNotEmpty) {
        final children = res.first['children'];
        if (children is List) {
          for (final e in children) {
            if (e is Map) teams.add(Map<String, dynamic>.from(e));
          }
        }
      }
      _teamsByDeptId[deptId] = teams;
    } catch (e) {
      _teamsByDeptId[deptId] = [];
      debugPrint('加载班组失败: $e');
    }
  }

  /// 简化版搜索选择弹窗
  Future<Map<String, dynamic>?> _pickFromList({
    required String title,
    required List<Map<String, dynamic>> items,
    required String labelKey,
  }) async {
    if (items.isEmpty) {
      SmartDialog.showToast('无可选项');
      return null;
    }
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) {
        String keyword = '';
        List<Map<String, dynamic>> filtered = List.from(items);
        return StatefulBuilder(
          builder: (ctx2, setDialog) {
            return AlertDialog(
              title: Text(title),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        hintText: '搜索',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (v) {
                        setDialog(() {
                          keyword = v.trim();
                          filtered = keyword.isEmpty
                              ? List.from(items)
                              : items.where((e) {
                                  final n = e[labelKey]?.toString() ?? '';
                                  return n.contains(keyword);
                                }).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final item = filtered[i];
                          return ListTile(
                            title: Text(item[labelKey]?.toString() ?? ''),
                            onTap: () => Navigator.pop(ctx, item),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('取消'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// 批量派工：选车间→班组，把当前机车所有待派工的机统28派给该班组
  Future<void> _batchDispatchJt28() async {
    // 1. 拉车间列表
    if (_deptList.isEmpty) {
      SmartDialog.showLoading(msg: '加载车间');
      await _loadDepts();
      SmartDialog.dismiss(status: SmartStatus.loading);
      if (!mounted) return;
      if (_deptList.isEmpty) {
        SmartDialog.showToast('暂无车间数据');
        return;
      }
    }

    // 2. 选车间
    final dept = await _pickFromList(
      title: '选择车间',
      items: _deptList,
      labelKey: 'deptName',
    );
    if (dept == null || !mounted) return;
    final deptId = int.tryParse(dept['deptId']?.toString() ?? '');
    if (deptId == null) {
      SmartDialog.showToast('车间数据异常');
      return;
    }

    // 3. 拉班组
    SmartDialog.showLoading(msg: '加载班组');
    await _loadTeamsForDept(deptId);
    SmartDialog.dismiss(status: SmartStatus.loading);
    if (!mounted) return;
    final teams = _teamsByDeptId[deptId] ?? const <Map<String, dynamic>>[];
    if (teams.isEmpty) {
      SmartDialog.showToast('${dept['deptName']} 下暂无班组');
      return;
    }

    // 4. 选班组
    final team = await _pickFromList(
      title: '班组选择',
      items: teams,
      labelKey: 'deptName',
    );
    if (team == null || !mounted) return;

    // 5. 查当前机车所有待派工的机统28（status=1 待派工）
    SmartDialog.showLoading(msg: '查询待派工机统28');
    List codes = [];
    try {
      final r = await ProductApi().selectRepairSys28(queryParametrs: {
        'pageNum': 0,
        'pageSize': 500,
        'status': 1,
        'trainEntryCode': widget.locoInfo?['code'] ?? '',
        'trainType': widget.locoInfo?['typeName'] ?? '',
      });
      SmartDialog.dismiss(status: SmartStatus.loading);
      if (r is Map) {
        final rows = r['rows'] ?? r['data'] ?? [];
        if (rows is List) codes = rows;
      }
    } catch (e) {
      SmartDialog.dismiss(status: SmartStatus.loading);
      SmartDialog.showToast('查询机统28失败');
      return;
    }
    if (!mounted) return;
    if (codes.isEmpty) {
      SmartDialog.showToast('当前机车暂无待派工的机统28');
      return;
    }

    // 6. 构造批量派工参数
    final teamId = team['deptId']?.toString() ?? '';
    final teamName = team['deptName']?.toString() ?? '';
    final queryParameters = <Map<String, dynamic>>[];
    for (final row in codes) {
      if (row is! Map) continue;
      final code = row['code']?.toString() ?? '';
      if (code.isEmpty) continue;
      queryParameters.add({
        'code': code,
        'completeStatus': 0,
        'repairPersonnel': {
          'deptId': teamId,
          'deptName': teamName,
        },
      });
    }
    if (queryParameters.isEmpty) {
      SmartDialog.showToast('无有效派工数据');
      return;
    }

    // 7. 提交派工
    SmartDialog.showLoading(msg: '派工中');
    try {
      final submit = await JtApi().dispatchJt28(
        queryParametrs: queryParameters,
      );
      SmartDialog.dismiss(status: SmartStatus.loading);
      if (!mounted) return;
      bool success = false;
      if (submit is Map) {
        final c = submit['code']?.toString() ?? '';
        success = c.isEmpty || c == 'S_T_S003';
      } else {
        success = true;
      }
      if (success) {
        SmartDialog.showToast('已派工 ${queryParameters.length} 条给 $teamName');
        getNumber(); // 刷新计数
      } else {
        SmartDialog.showToast('派工失败');
      }
    } catch (e) {
      SmartDialog.dismiss(status: SmartStatus.loading);
      SmartDialog.showToast('派工失败：$e');
    }
  }

  @override
  void initState() {
    super.initState();
    getNumber();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('检修作业-明细（派工）'),
        backgroundColor: Colors.white,
        elevation: 1,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 机车基本信息区
            _buildTrainInfo(),
            const SizedBox(height: 16),

            // 操作按钮区
            _buildActionButtons(),
            const SizedBox(height: 24),
            // 展示点击跳转到检修调令界面
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  // 跳转到检修调令界面
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => TrainRepairProgressPage(
                        // 带端位的完整车号，进度页只定位到对应的那一台
                        initialSearchText: formatTrainNumWithEnds(
                          widget.locoInfo?['trainNum'],
                          widget.locoInfo?['ends'],
                        ),
                      ),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: const Text('检修调令'),
              ),
            ),
            // 任务统计区
            const Text(
              '作业清单',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Column(
              children: [
                TaskCard(
                  title: '范围作业派工',
                  subtitle: '工序节点范围作业包清单',
                  count:
                      '${numberInfo['hasDispatchedPackageCount'] ?? 0}/${numberInfo['totalPackageCount'] ?? 0}',
                  locoInfo: widget.locoInfo,
                  // 将locoInfo传递给TaskCard
                  onTap: () async {
                    final result = await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) =>
                              PackageArrangeInfo(locoInfo: widget.locoInfo)),
                    );
                    if (result == true) {
                      getNumber();
                    }
                  },
                ),
                TaskCard(
                  title: '机统28作业派工',
                  subtitle: '机车机统28作业清单',
                  count:
                      '${numberInfo['hasDispatchedJt28Count'] ?? 0}/${numberInfo['totalJt28Count'] ?? 0}',
                  locoInfo: widget.locoInfo, // 将locoInfo传递给TaskCard
                  onTap: () {
                    List<String>? roles = Global.profile.permissions?.roles;
                    if (roles != null && roles.contains('chejianzhuren')) {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (context) => JtWorkAssignTeam(
                                  trainNum: widget.locoInfo?['trainNum'] ?? '',
                                  trainNumCode:
                                      widget.locoInfo?['trainNumCode'] ?? '',
                                  typeName: widget.locoInfo?['typeName'] ?? '',
                                  typeCode: widget.locoInfo?['typeCode'] ?? '',
                                  trainEntryCode:
                                      widget.locoInfo?['code'] ?? '',
                                )),
                      );
                    } else {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (context) => JtWorkAssign(
                                  trainNum: widget.locoInfo?['trainNum'] ?? '',
                                  trainNumCode:
                                      widget.locoInfo?['trainNumCode'] ?? '',
                                  typeName: widget.locoInfo?['typeName'] ?? '',
                                  typeCode: widget.locoInfo?['typeCode'] ?? '',
                                  trainEntryCode:
                                      widget.locoInfo?['code'] ?? '',
                                )),
                      );
                    }
                  },
                ),
                TaskCard(
                  title: '机统28班组派工',
                  subtitle: '机车机统28作业清单',
                  count:
                      '${numberInfo['hasDispatchedTeamJt28Count'] ?? 0}/${numberInfo['totalTeamJt28Count'] ?? 0}',
                  locoInfo: widget.locoInfo,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => JtSearch(
                                trainNum: widget.locoInfo?['trainNum'] ?? '',
                                trainNumCode:
                                    widget.locoInfo?['trainNumCode'] ?? '',
                                typeName: widget.locoInfo?['typeName'] ?? '',
                                typeCode: widget.locoInfo?['typeCode'] ?? '',
                                trainEntryCode: widget.locoInfo?['code'] ?? '',
                              )),
                    );
                  },
                ),
                TaskCard(
                  title: '互检作业派工',
                  subtitle: '工序互检作业清单',
                  count:
                      '${numberInfo['hasDispatchedMutualInspectionCount'] ?? 0}/${numberInfo['totalMutualInspectionCount'] ?? 0}',
                  locoInfo: widget.locoInfo, // 将locoInfo传递给TaskCard
                  onTap: () {
                    // 在这里处理待作业的点击事件
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => MutualAssign(
                                trainNum: widget.locoInfo?['trainNum'] ?? '',
                                trainNumCode:
                                    widget.locoInfo?['trainNumCode'] ?? '',
                                typeName: widget.locoInfo?['typeName'] ?? '',
                                typeCode: widget.locoInfo?['typeCode'] ?? '',
                                trainEntryCode: widget.locoInfo?['code'] ?? '',
                              )),
                    );
                  },
                ),
                TaskCard(
                  title: '专检作业派工',
                  subtitle: '工序专检作业清单',
                  count:
                      '${numberInfo['hasDispatchedSpecialInspectionCount'] ?? 0}/${numberInfo['totalMutualInspectionCount'] ?? 0}',
                  locoInfo: widget.locoInfo, // 将locoInfo传递给TaskCard
                  onTap: () {
                    // 在这里处理待作业的点击事件
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => SpecialAssign(
                                trainNum: widget.locoInfo?['trainNum'] ?? '',
                                trainNumCode:
                                    widget.locoInfo?['trainNumCode'] ?? '',
                                typeName: widget.locoInfo?['typeName'] ?? '',
                                typeCode: widget.locoInfo?['typeCode'] ?? '',
                                trainEntryCode: widget.locoInfo?['code'] ?? '',
                              )),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrainInfo() {
    final timeFormat = DateFormat('yyyy-MM-dd HH:mm:ss');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '${widget.locoInfo?['typeName'] ?? ''} ${formatTrainNumWithEnds(widget.locoInfo?['trainNum'], widget.locoInfo?['ends'])}',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              widget.locoInfo != null &&
                      widget.locoInfo!['arrivePlatformTime'] != null &&
                      widget.locoInfo!['arrivePlatformTime'].toString().trim().isNotEmpty
                  ? '入段:${timeFormat.format(DateTime.parse(widget.locoInfo!['arrivePlatformTime']))}'
                  : '入段:',
              style: const TextStyle(
                fontSize: 14,
                color: Colors.grey,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // 每一项单独一行显示
        _InfoItem(
            label: '停留地点',
            value: widget.locoInfo?['stopPlace'] != 'null-null'
                ? (widget.locoInfo?['stopPlace'] ?? '无')
                : '无'),
        const SizedBox(height: 8),
        // 每一项单独一行显示
        _InfoItem(
            label: '工序节点',
            value: widget.locoInfo?['repairMainNodeName'] != ''
                ? (widget.locoInfo?['repairMainNodeName'] ?? '无')
                : '无'),
        const SizedBox(height: 8),
        _InfoItem(
            label: '排程节点',
            value: ((widget.locoInfo?['scheduleNodeName']?.toString().trim() ?? '') != '' ||
                    (widget.locoInfo?['currentScheduleNodeName']?.toString().trim() ?? '') != '')
                ? (widget.locoInfo?['scheduleNodeName']?.toString().trim() ??
                    widget.locoInfo?['currentScheduleNodeName']?.toString().trim() ??
                    '无')
                : '无'),
        const SizedBox(height: 8),
        _InfoItem(
            label: '工序转入时间',
            value: widget.locoInfo != null &&
                    widget.locoInfo!['mainNodeChangeTime'] != null &&
                    widget.locoInfo!['mainNodeChangeTime'].toString().trim().isNotEmpty
                ? timeFormat.format(
                    DateTime.parse(widget.locoInfo!['mainNodeChangeTime']))
                : '无'),
        const SizedBox(height: 8),
        _InfoItem(
            label: '工序转出时间',
            value: widget.locoInfo != null &&
                    widget.locoInfo!['theoreticEndTime'] != null &&
                    widget.locoInfo!['theoreticEndTime'].toString().trim().isNotEmpty
                ? timeFormat.format(
                    DateTime.parse(widget.locoInfo!['theoreticEndTime']))
                : '无'),
      ],
    );
  }

// ... existing code ...
  Widget _buildActionButtons() {
    return const Row(
      children: [
        // Expanded(
        //   child: ElevatedButton(
        //     onPressed: () {},
        //     style: ElevatedButton.styleFrom(
        //       backgroundColor: Colors.tealAccent.shade700,
        //       foregroundColor: Colors.white,
        //     ),
        //     child: const Text('机车详情查询'),
        //   ),
        // ),
        // const SizedBox(width: 8),
        // Expanded(
        //   child: ElevatedButton(
        //     onPressed: () {},
        //     style: ElevatedButton.styleFrom(
        //       backgroundColor: Colors.blue,
        //       foregroundColor: Colors.white,
        //     ),
        //     child: const Text('检修调度命令'),
        //   ),
        // ),
        // const SizedBox(width: 8),
        // Expanded(
        //   child: ElevatedButton(
        //     onPressed: () {
        //       Navigator.push(
        //         context,
        //         MaterialPageRoute(
        //           builder: (context) => const Vehicle28Form(),
        //         ),
        //       );
        //     },
        //     style: ElevatedButton.styleFrom(
        //       backgroundColor: Colors.redAccent,
        //       foregroundColor: Colors.white,
        //     ),
        //     child: const Text('机统28提报'),
        //   ),
        // ),
      ],
    );
  }
}

class _InfoItem extends StatelessWidget {
  final String label;
  final String value;

  const _InfoItem({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 16.0),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: '$label ',
              style: const TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.bold,
              ),
            ),
            TextSpan(
              text: value,
              style: const TextStyle(color: Colors.black),
            ),
          ],
        ),
      ),
    );
  }
}

// ... existing code ...
class TaskCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String count;
  final Map<String, dynamic>? locoInfo;
  final VoidCallback? onTap;

  const TaskCard({
    Key? key,
    required this.title,
    required this.subtitle,
    required this.count,
    this.locoInfo,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4.0),
        padding: const EdgeInsets.all(16.0),
        decoration: BoxDecoration(
          color: Colors.blue.shade400,
          borderRadius: BorderRadius.circular(8.0),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Text(
                  count,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: onTap,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4.0),
                    ),
                  ),
                  child: const Text('派工'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class PackageArrangeInfo extends StatefulWidget {
  //机车信息
  final Map<String, dynamic>? locoInfo;

  const PackageArrangeInfo({
    Key? key,
    this.locoInfo,
  }) : super(key: key);
  @override
  State<PackageArrangeInfo> createState() => _PackageArrangeInfoState();
}

class _PackageArrangeInfoState extends State<PackageArrangeInfo> {
  var logger = AppLogger.logger;

  List<Map<String, dynamic>> packageList = [];

  @override
  void initState() {
    super.initState();
    getPackageManage();
    logger.i(widget.locoInfo);
  }

  void getPackageManage() async {
    Map<String, dynamic> params = {'trainEntryCode': widget.locoInfo?['code']};
    logger.i(params);
    var r = await ProductApi().getAssignPackage(params);
    if (mounted) {
      setState(() {
        packageList = (r as List<dynamic>)
            .map((item) => item is Map<String, dynamic>
                ? item
                : Map<String, dynamic>.from(item as Map))
            .toList();
        logger.i(packageList);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return InspectionPackagePage(
      locoInfo: widget.locoInfo,
      packageList: packageList,
    );
  }
}

/// 机车信息模型
class Locomotive {
  final String id; // 机车编号（如 HXD3C 0016）
  final DateTime inTime; // 入段时间
  final String track; // 股道
  final String planTrain; // 计划车次
  final String planOut; // 计划出库
  final String status; // 整备状态（如“整备中”）

  Locomotive({
    required this.id,
    required this.inTime,
    required this.track,
    required this.planTrain,
    required this.planOut,
    required this.status,
  });
}

/// 作业项模型（如车内2、车底等）
class TaskItem {
  final String name; // 作业名称（如“车内2”）
  final int completed; // 已完成数量（如 0）
  final int total; // 总数量（如 16）
  final String userStatus; // 领用人状态（如“未申领”）

  TaskItem({
    required this.name,
    required this.completed,
    required this.total,
    required this.userStatus,
  });
}

class InspectionPackagePage extends StatefulWidget {
  final List<Map<String, dynamic>> packageList;
  final Map<String, dynamic>? locoInfo;

  const InspectionPackagePage(
      {super.key, this.locoInfo, required this.packageList});

  @override
  State<InspectionPackagePage> createState() => _InspectionPackagePageState();
}

class _InspectionPackagePageState extends State<InspectionPackagePage> {
  List<Map<String, dynamic>> packageList = [];
  var logger = AppLogger.logger;
  // 模拟机车数据
  // final Locomotive _locomotive = Locomotive(
  //   id: 'HXD3C 0016',
  //   inTime: DateTime(2023, 2, 24, 14, 58, 15),
  //   track: 'J2道机',
  //   planTrain: '无',
  //   planOut: '无',
  //   status: '整备中',
  // );

  // 模拟作业项数据
  // final List<TaskItem> _tasks = [
  //   TaskItem(name: '车内2', completed: 0, total: 16, userStatus: '未申领'),
  //   TaskItem(name: '车底', completed: 0, total: 8, userStatus: '未申领'),
  //   TaskItem(name: '车外', completed: 0, total: 15, userStatus: '未申领'),
  //   TaskItem(name: '车顶', completed: 0, total: 12, userStatus: '未申领'),
  // ];

  @override
  void initState() {
    super.initState();
    getPackageManage();
  }

  void getPackageManage() async {
    Map<String, dynamic> params = {'trainEntryCode': widget.locoInfo?['code']};
    logger.i(params);
    var r = await ProductApi().getAssignPackage(params);
    if (mounted) {
      setState(() {
        packageList = (r as List<dynamic>)
            .map((item) => item is Map<String, dynamic>
                ? item
                : Map<String, dynamic>.from(item as Map))
            .toList();
        logger.i(packageList);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // final timeFormat = DateFormat('yyyy-MM-dd HH:mm:ss'); // 时间格式化
    // ... existing code ...
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () async {
            if (Navigator.canPop(context)) {
              // 返回前刷新界面
              Navigator.pop(context, true); // 传递true表示需要刷新
            } else {
              // 如果无法pop，尝试使用maybePop或者给出提示
              Navigator.maybePop(context);
            }
          },
        ),
        title: const Text('检修作业-作业包(派工)'),
        backgroundColor: Colors.white,
        elevation: 1,
      ),
      body: SingleChildScrollView(
        // 支持滚动（防止内容溢出）
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. 机车基本信息
            _buildTrainInfo(),
            const SizedBox(height: 16),

            // 2. 作业项列表
            ...packageList.map((task) => _buildTaskItem(task)).toList(),
          ],
        ),
      ),
    );
  }

  /// 构建机车基本信息区域
  Widget _buildTrainInfo() {
    final timeFormat = DateFormat('yyyy-MM-dd HH:mm:ss');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '${widget.locoInfo?['typeName'] ?? ''} ${formatTrainNumWithEnds(widget.locoInfo?['trainNum'], widget.locoInfo?['ends'])}',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              widget.locoInfo != null &&
                      widget.locoInfo!['arrivePlatformTime'] != null &&
                      widget.locoInfo!['arrivePlatformTime'].toString().trim().isNotEmpty
                  ? '入段:${timeFormat.format(DateTime.parse(widget.locoInfo!['arrivePlatformTime']))}'
                  : '入段:',
              style: const TextStyle(
                fontSize: 14,
                color: Colors.grey,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // 每一项单独一行显示
        _InfoItem(
            label: '停留地点',
            value: widget.locoInfo?['stopPlace'] != 'null-null'
                ? (widget.locoInfo?['stopPlace'] ?? '无')
                : '无'),
        const SizedBox(height: 8),
        _InfoItem(
            label: '工序节点',
            value: widget.locoInfo?['repairMainNodeName'] != ''
                ? (widget.locoInfo?['repairMainNodeName'] ?? '无')
                : '无'),
        const SizedBox(height: 8),
        _InfoItem(
            label: '排程节点',
            value: ((widget.locoInfo?['scheduleNodeName']?.toString().trim() ?? '') != '' ||
                    (widget.locoInfo?['currentScheduleNodeName']?.toString().trim() ?? '') != '')
                ? (widget.locoInfo?['scheduleNodeName']?.toString().trim() ??
                    widget.locoInfo?['currentScheduleNodeName']?.toString().trim() ??
                    '无')
                : '无'),
        const SizedBox(height: 8),
        _InfoItem(
            label: '工序转入时间',
            value: widget.locoInfo != null &&
                    widget.locoInfo!['mainNodeChangeTime'] != null &&
                    widget.locoInfo!['mainNodeChangeTime'].toString().trim().isNotEmpty
                ? timeFormat.format(
                    DateTime.parse(widget.locoInfo!['mainNodeChangeTime']))
                : '无'),
        const SizedBox(height: 8),
        _InfoItem(
            label: '工序转出时间',
            value: widget.locoInfo != null &&
                    widget.locoInfo!['theoreticEndTime'] != null &&
                    widget.locoInfo!['theoreticEndTime'].toString().trim().isNotEmpty
                ? timeFormat.format(
                    DateTime.parse(widget.locoInfo!['theoreticEndTime']))
                : '无'),
      ],
    );
  }

  /// 辅助方法：信息项（标签+值）
  Widget _buildInfoItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            color: Colors.grey,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  /// 构建单个作业项（如车内2、车底）
  Widget _buildTaskItem(Map<String, dynamic> task) {
    // final progress =
    //     task['total'] == 0 ? 0.0 : task['completeCount'] / task['total'];

    return GestureDetector(
      onTap: () {
        // Navigator.push(
        //   context,
        //   MaterialPageRoute(
        //     builder: (context) => InspectionVertexPage(
        //       locoInfo: widget.locoInfo,
        //       packageInfo: task,
        //     ),
        //   ),
        // );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey[300]!),
        ),
        // ... existing code ...
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 文件夹图标
              Icon(
                Icons.folder,
                color: Colors.yellow.shade700,
                size: 32,
              ),
              const SizedBox(width: 12),

              // 作业名称 + 进度文本 + 进度条
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 名称 + 进度（如"车内2 0/16"）
                    Text(
                      "${task['name']} ",
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
              const SizedBox(width: 12),

              // 主修人和辅修人信息
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "主修人：${task['executorName'] ?? '未指定'}",
                      style: const TextStyle(fontSize: 14),
                      softWrap: true,
                    ),
                    _PersonnelListLine(
                      label: "主修人列表",
                      names: task['repairPersonnelNameList'],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "辅修人：${task['assistantName'] ?? '未指定'}",
                      style: const TextStyle(fontSize: 14),
                      softWrap: true,
                    ),
                    _PersonnelListLine(
                      label: "辅修人列表",
                      names: task['assistantNameList'],
                    ),
                  ],
                ),
              ),
// ... existing code ...
              const SizedBox(width: 12),

              // 派工按钮
              ElevatedButton(
                onPressed: () async {
                  final result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => RollCallPage(
                        packageCode: task['code'],
                        task: task,
                      ),
                    ),
                  );
                  if (result == true) {
                    getPackageManage(); // 重新获取数据
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(64, 36),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                child: const Text('派工'),
              ),

              const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );
  }
}

/// 人员列表行：默认一行省略，点击展开/收起完整列表
class _PersonnelListLine extends StatefulWidget {
  final String label;
  final String? names;
  const _PersonnelListLine({required this.label, this.names});

  @override
  State<_PersonnelListLine> createState() => _PersonnelListLineState();
}

class _PersonnelListLineState extends State<_PersonnelListLine> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final raw = (widget.names ?? '').trim();
    final isEmpty = raw.isEmpty || raw == '未指定';

    if (isEmpty) {
      return Text('${widget.label}：未指定',
          style: const TextStyle(fontSize: 14));
    }

    final parts = raw
        .split(RegExp(r'[,，、\s]+'))
        .where((s) => s.isNotEmpty)
        .toList();
    final count = parts.length;
    final collapsedText = count > 0
        ? '${widget.label}：${parts.first} 等 $count 人'
        : '${widget.label}：$raw';

    return InkWell(
      onTap: () => setState(() => _expanded = !_expanded),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: AnimatedCrossFade(
              firstChild: Text(
                collapsedText,
                style: const TextStyle(fontSize: 14, color: Colors.black87),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              secondChild: Text(
                '${widget.label}：$raw',
                style: const TextStyle(fontSize: 14, color: Colors.black87),
              ),
              crossFadeState: _expanded
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              duration: const Duration(milliseconds: 200),
            ),
          ),
          Icon(
            _expanded
                ? Icons.keyboard_arrow_up
                : Icons.keyboard_arrow_down,
            size: 18,
            color: Colors.blueGrey,
          ),
        ],
      ),
    );
  }
}

/// 班组模型
class Team {
  String name; // 班组名（如“北折一组”）
  late List<Member> members; // 成员列表
  Team(this.name, this.members);
}

/// 成员模型
class Member {
  final String name; // 姓名（如“曹阳”）
  final int id; // 工号（如“3368”）
  Member(this.name, this.id);
}

/// 检修项模型
class InspectionItem {
  final String name; // 项名称（如“车底”）
  bool isChecked; // 是否勾选
  InspectionItem(this.name, this.isChecked);
}

class RollCallPage extends StatefulWidget {
  final String packageCode;
  final Map<String, dynamic>? task; // 作业包完整信息，用于回显已派主修/辅修
  final Function()? onRefresh;
  const RollCallPage({super.key, required this.packageCode, this.task, this.onRefresh});

  @override
  State<RollCallPage> createState() => _RollCallPageState();
}

// ... existing code ...
class _RollCallPageState extends State<RollCallPage> {
  String? deptName = Global.profile.permissions?.user.dept?.deptName;

  // 班组数据（模拟）
  late Team _team;

  // 当前选中的成员（默认选第一个）
  late Member _selectedMember;

  // 检修项列表（模拟状态）
  final List<InspectionItem> _inspectionItems = [
    InspectionItem('主修', false),
    InspectionItem('辅修', false),
  ];

  // 当前已派主修/辅修（用于顶部回显）
  String? _currentExecutorName;
  String? _currentAssistantName;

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
        // 将List<dynamic>转换为List<Map<String, dynamic>>
        List<Map<String, dynamic>> userList = response
            .map((item) => item is Map<String, dynamic>
                ? item
                : Map<String, dynamic>.from(item as Map))
            .toList();
        print(userList);
        // 根据获取的用户列表更新_team.members
        if (userList.isNotEmpty) {
          List<Member> members = userList.map((user) {
            return Member(
              user['nickName'] ?? '未知用户',
              user['userId'] ?? '未知ID',
            );
          }).toList();

          setState(() {
            _team.members = members;
            _filteredMembers = members; // 同时更新过滤列表
            if (members.isNotEmpty) {
              _selectedMember = members[0]; // 更新选中的成员为第一个
            }
          });
        }
      }
    } catch (e) {
      // 错误处理
      print('获取用户列表失败: $e');
    }
  }

  // 添加过滤成员的方法
  void _filterMembers(String query) {
    setState(() {
      if (query.isEmpty) {
        _filteredMembers = _team.members;
      } else {
        _filteredMembers = _team.members
            .where((member) =>
                member.name.toLowerCase().contains(query.toLowerCase()))
            .toList();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    // 初始化团队数据
    _team = Team(deptName ?? '默认班组', []);
    // 从父页面传入的 task 回显当前已派主修/辅修
    final t = widget.task;
    _currentExecutorName = t?['executorName']?.toString();
    _currentAssistantName = t?['assistantName']?.toString();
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
    Map<String, dynamic> params = {
      'code': widget.packageCode,
    };
    if (!_inspectionItems[0].isChecked && !_inspectionItems[1].isChecked) {
      SmartDialog.showToast('请选择主修或辅修');
      return;
    }
    if (_inspectionItems[0].isChecked) {
      params['executorId'] = _selectedMember.id;
      params['executorName'] = _selectedMember.name;
    }
    if (_inspectionItems[1].isChecked) {
      params['assistantId'] = _selectedMember.id;
      params['assistantName'] = _selectedMember.name;
    }
    try {
      logger.i(params);
      SmartDialog.showLoading();
      var response = await ProductApi()
          .updateTaskInstructPackageRepairInfo(queryParametrs: params);

      SmartDialog.dismiss();
      if (response is Map &&
          (response['code'] == 200 ||
              response['data'] is Map &&
                  ((response['data'] as Map)['code'] ?? '')
                      .toString()
                      .startsWith('S_'))) {
        // 保存成功 → 更新本地回显
        setState(() {
          if (_inspectionItems[0].isChecked) {
            _currentExecutorName = _selectedMember.name;
          }
          if (_inspectionItems[1].isChecked) {
            _currentAssistantName = _selectedMember.name;
          }
        });
        SmartDialog.showToast('人员确定成功');
        if (mounted) {
          Navigator.pop(context, true);
        }
        return;
      }
      SmartDialog.showToast(
          '人员确定失败：${response is Map ? response['message'] ?? '未知' : '未知'}');
    } catch (e) {
      SmartDialog.dismiss();
      logger.e('派工失败: $e');
      SmartDialog.showToast('人员确定失败');
    }
  }

  int _selectedInspectionIndex = -1;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () {
            if (Navigator.canPop(context)) {
              // 返回前刷新界面
              Navigator.pop(context, true); // 传递true表示需要刷新
            } else {
              // 如果无法pop，尝试使用maybePop或者给出提示
              Navigator.maybePop(context);
            }
          },
        ),
        title: const Text('开工点名(检修)'),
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
                    _team.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                // 添加搜索框（固定在顶部）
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
                    children: [
                      // 成员列表
                      ..._filteredMembers.map((member) {
                        final isSelected = member == _selectedMember;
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
                            color: isSelected ? Colors.green : Colors.white,
                            child: Text(
                              member.name,
                              style: TextStyle(
                                color: isSelected ? Colors.white : Colors.black,
                                fontSize: 16, // 增大字体
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal, // 选中时加粗
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // 右侧：详情区域
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(16),
              color: Colors.grey[200],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 当前已派信息（回显）
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.blue.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '当前已派',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.blueGrey,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '主修：${_currentExecutorName?.isNotEmpty == true ? _currentExecutorName : '未指定'}',
                          style: const TextStyle(fontSize: 15),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '辅修：${_currentAssistantName?.isNotEmpty == true ? _currentAssistantName : '未指定'}',
                          style: const TextStyle(fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  // 检修项列表
                  Column(
                    children: _inspectionItems.asMap().entries.map((entry) {
                      int idx = entry.key;
                      InspectionItem item = entry.value;
                      return RadioListTile<int>(
                        title: Text(item.name),
                        value: idx,
                        groupValue: _selectedInspectionIndex,
                        onChanged: (value) {
                          setState(() {
                            _selectedInspectionIndex = value ?? -1;
                            // 重置所有项的选中状态
                            for (int i = 0; i < _inspectionItems.length; i++) {
                              _inspectionItems[i].isChecked =
                                  (i == _selectedInspectionIndex);
                            }
                          });
                        },
                        activeColor: Colors.green,
                      );
                    }).toList(),
                  ),
                  const Spacer(),
                  // 底部按钮：固定检修项
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        // 可扩展：提交检修项逻辑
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
