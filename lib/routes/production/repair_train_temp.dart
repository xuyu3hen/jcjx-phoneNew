import 'package:intl/intl.dart';
import '../../../index.dart';
import 'jt28_search.dart';

class TrainRepairTempManage extends StatefulWidget {
  const TrainRepairTempManage({super.key});

  @override
  State<TrainRepairTempManage> createState() => _TrainRepairTempManageState();
}

class _TrainRepairTempManageState extends State<TrainRepairTempManage> {
  int _currentTab = 0; // 0: 在整机车，1: 已整机车

  // 创建 Logger 实例
  var logger = AppLogger.logger;

  int num = 0;

  int count1 = 0;

  int count2 = 0;

  int count3 = 0;

  int count4 = 0;

  String _currentProcTag = '';

  String _currentScheduleTag = '';

  List<Map<String, dynamic>> repairTrainInfo = [];

  bool _isLoading = true; // 添加加载状态标识
  bool _loadError = false; // 加载失败且无任何缓存时为 true

  String _procScheduleKey(String procCode, String schedName) =>
      '$procCode||$schedName';

  List<Map<String, dynamic>> _safeTrainEntryList(Map<String, dynamic> proc) {
    final list = proc['trainEntryList'];
    if (list is! List) return [];
    return list
        .map((e) => e is Map<String, dynamic>
            ? e
            : (e is Map ? Map<String, dynamic>.from(e) : null))
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  List<Map<String, dynamic>> _extractScheduleNodesFromProc(
      Map<String, dynamic> proc) {
    final trains = _safeTrainEntryList(proc);
    final Map<String, Map<String, dynamic>> schedMap = {};
    for (final t in trains) {
      final schedName = (t['scheduleNodeName']?.toString().trim() ??
              t['currentScheduleNodeName']?.toString().trim() ??
              '')
          .isEmpty
          ? '未排程'
          : (t['scheduleNodeName']?.toString().trim() ??
              t['currentScheduleNodeName']?.toString().trim() ??
              '未排程');
      final schedCode = (t['scheduleNodeCode'] ?? '').toString().trim();
      int schedSort = 9999;
      if (t['scheduleNodeSort'] is int) {
        schedSort = t['scheduleNodeSort'] as int;
      } else if (t['scheduleSort'] is int) {
        schedSort = t['scheduleSort'] as int;
      } else if ((t['scheduleNodeSort']?.toString() ?? '').isNotEmpty) {
        schedSort = int.tryParse(t['scheduleNodeSort'].toString()) ?? 9999;
      } else if ((t['scheduleSort']?.toString() ?? '').isNotEmpty) {
        schedSort = int.tryParse(t['scheduleSort'].toString()) ?? 9999;
      }
      final key = schedCode.isEmpty ? schedName : schedCode;
      if (!schedMap.containsKey(key)) {
        schedMap[key] = {
          'scheduleNodeName': schedName,
          'scheduleNodeCode': schedCode,
          'scheduleSort': schedSort,
          'count': 0,
          '_trains': <Map<String, dynamic>>[],
        };
      }
      schedMap[key]!['count'] = (schedMap[key]!['count'] as int) + 1;
      final curSort = schedMap[key]!['scheduleSort'] as int;
      if (schedSort < curSort) schedMap[key]!['scheduleSort'] = schedSort;
      (schedMap[key]!['_trains'] as List<Map<String, dynamic>>).add(t);
    }
    final schedList = schedMap.values.toList();
    schedList.sort((a, b) {
      final sa = a['scheduleSort'] as int;
      final sb = b['scheduleSort'] as int;
      if (sa != sb) return sa.compareTo(sb);
      return (a['scheduleNodeName'] as String)
          .compareTo(b['scheduleNodeName'] as String);
    });
    return schedList;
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
      // 3. 无缓存无在途请求 → 主动加载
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
      Global.cachedRepairMainNodeInfoLinXiu.isNotEmpty ||
      Global.cachedRepairMainNodeInfoD4.isNotEmpty;

  // 采用 Global 缓存并刷新本页状态
  void _adoptGlobalCache() {
    setState(() {
      repairMainNodeInfo = Global.cachedRepairMainNodeInfoC4;
      repairMainNodeInfo1 = Global.cachedRepairMainNodeInfoC5;
      repairMainNodeInfo2 = Global.cachedRepairMainNodeInfoLinXiu;
      repairMainNodeInfo3 = Global.cachedRepairMainNodeInfoD4;
      count1 = count2 = count3 = count4 = 0;
      for (final e in repairMainNodeInfo) {
        count1 += (e['count'] as int? ?? 0);
      }
      for (final e in repairMainNodeInfo1) {
        count2 += (e['count'] as int? ?? 0);
      }
      for (final e in repairMainNodeInfo2) {
        count3 += (e['count'] as int? ?? 0);
      }
      for (final e in repairMainNodeInfo3) {
        count4 += (e['count'] as int? ?? 0);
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

  //D4
  List<Map<String, dynamic>> repairMainNodeInfo3 = [];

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
                  child: _buildLocomotiveList(
                      repairMainNodeInfo), // 使用实际的机车数据而不是空数组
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
        '检修进度',
        style: TextStyle(color: Colors.black),
      ),
      backgroundColor: Colors.white,
      elevation: 1,
      actions: [
        TextButton.icon(
          onPressed: _showTrainSearchDialog,
          icon: const Icon(Icons.search, color: Colors.black),
          label: const Text('车号查询', style: TextStyle(color: Colors.black)),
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
                    if (_currentTab != 0) {
                      setState(() {
                        _currentTab = 0;
                      });
                      // 延迟加载第一个工序节点的内容，提高响应速度
                      Future.microtask(() => _loadFirstProcessNode(0));
                    }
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
                    if (_currentTab != 1) {
                      setState(() {
                        _currentTab = 1;
                      });
                      // 延迟加载第一个工序节点的内容，提高响应速度
                      Future.microtask(() => _loadFirstProcessNode(1));
                    }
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
                    if (_currentTab != 2) {
                      setState(() {
                        _currentTab = 2;
                      });
                      // 延迟加载第一个工序节点的内容，提高响应速度
                      Future.microtask(() => _loadFirstProcessNode(2));
                    }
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
              // 标签：D4（未配置工序节点时按修程平铺在修车辆）
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    if (_currentTab != 3) {
                      setState(() {
                        _currentTab = 3;
                      });
                      // 延迟加载第一个工序节点的内容，提高响应速度
                      Future.microtask(() => _loadFirstProcessNode(3));
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: _currentTab == 3
                              ? Colors.purple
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
                            'D4',
                            style: TextStyle(
                              fontSize: 18,
                              color: _currentTab == 3
                                  ? Colors.purple
                                  : Colors.grey,
                              fontWeight: _currentTab == 3
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        // 红点提示（动态显示）
                        if (count4 > 0)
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
                              '$count4',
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
    } else if (tabIndex == 3) {
      procList = repairMainNodeInfo3;
    }

    // 更新工序节点页面数据
    repairMainNodePage = procList;

    // 如果工序节点列表不为空，自动选择第一个
    if (procList.isNotEmpty) {
      final firstProc = procList[0];
      _currentProcTag = firstProc['repairMainNodeCode']?.toString() ?? '';
      final schedNodes = _extractScheduleNodesFromProc(firstProc);
      if (schedNodes.isNotEmpty) {
        final firstSched = schedNodes[0];
        final schedName = firstSched['scheduleNodeName'] as String;
        _currentScheduleTag =
            _procScheduleKey(_currentProcTag, schedName);
        repairTrainInfo =
            (firstSched['_trains'] as List<Map<String, dynamic>>).toList();
      } else {
        _currentScheduleTag = '';
        repairTrainInfo = [];
      }
    } else {
      // 如果没有工序节点，清空相关数据
      _currentProcTag = '';
      _currentScheduleTag = '';
      repairTrainInfo = [];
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
    } else if (_currentTab == 3) {
      repairMainNodePage = repairMainNodeInfo3;
    }
    final procList = repairMainNodePage;
    final children = <Widget>[];
    for (int i = 0; i < procList.length; i++) {
      final proc = procList[i];
      final procCode = proc['repairMainNodeCode']?.toString() ?? 'proc_$i';
      final procName = proc['repairMainNodeName']?.toString() ?? '';
      final count = proc['count'] is int ? proc['count'] as int : 0;
      final isProcSelected = _currentProcTag == procCode;
      children.add(
        GestureDetector(
          onTap: () {
            _onProcTagTap(proc);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Colors.grey.shade300, width: 0.5),
                left: BorderSide(
                  color: isProcSelected ? Colors.blue : Colors.transparent,
                  width: isProcSelected ? 3 : 0,
                ),
              ),
              color: isProcSelected
                  ? Colors.blue.withOpacity(0.1)
                  : Colors.grey.shade50,
            ),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    procName,
                    style: TextStyle(
                      fontSize: 13,
                      color: isProcSelected ? Colors.blue : Colors.black,
                      fontWeight:
                          isProcSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                    textAlign: TextAlign.left,
                  ),
                ),
                if (count != 0) ...[
                  const SizedBox(width: 4),
                  Container(
                    constraints:
                        const BoxConstraints(minWidth: 18, minHeight: 18),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: isProcSelected ? Colors.blue : Colors.red,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      '$count',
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
        ),
      );

      if (isProcSelected) {
        final schedNodes = _extractScheduleNodesFromProc(proc);
        for (final sched in schedNodes) {
          final schedName = sched['scheduleNodeName'] as String;
          final schedCount = sched['count'] as int;
          final schedKey = _procScheduleKey(procCode, schedName);
          final isSchedSelected = _currentScheduleTag == schedKey;
          children.add(
            GestureDetector(
              onTap: () {
                _onScheduleTagTap(proc, sched);
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                margin: const EdgeInsets.only(left: 10),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: Colors.grey.shade200, width: 0.5),
                    left: BorderSide(
                      color: isSchedSelected
                          ? Colors.amber.shade400
                          : Colors.transparent,
                      width: isSchedSelected ? 2 : 0,
                    ),
                  ),
                  color: isSchedSelected
                      ? Colors.amber.withOpacity(0.1)
                      : Colors.white,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.schedule,
                      size: 13,
                      color: isSchedSelected
                          ? Colors.amber.shade800
                          : Colors.grey.shade600,
                    ),
                    const SizedBox(width: 3),
                    Flexible(
                      child: Text(
                        schedName,
                        style: TextStyle(
                          fontSize: 12,
                          color: isSchedSelected
                              ? Colors.amber.shade900
                              : Colors.black87,
                          fontWeight: isSchedSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                        textAlign: TextAlign.left,
                      ),
                    ),
                    if (schedCount != 0) ...[
                      const SizedBox(width: 4),
                      Container(
                        constraints:
                            const BoxConstraints(minWidth: 16, minHeight: 16),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: isSchedSelected
                              ? Colors.amber.shade700
                              : Colors.grey.shade400,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$schedCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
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
          );
        }
      }
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: children,
    );
  }

  /// 工序标签点击事件
  void _onProcTagTap(Map<String, dynamic> proc) {
    setState(() {
      _currentProcTag = proc['repairMainNodeCode']?.toString() ?? '';
      final schedNodes = _extractScheduleNodesFromProc(proc);
      if (schedNodes.isNotEmpty) {
        final firstSched = schedNodes[0];
        final schedName = firstSched['scheduleNodeName'] as String;
        _currentScheduleTag = _procScheduleKey(_currentProcTag, schedName);
        repairTrainInfo =
            (firstSched['_trains'] as List<Map<String, dynamic>>).toList();
      } else {
        _currentScheduleTag = '';
        repairTrainInfo = [];
      }
    });
  }

  /// 排程节点点击事件
  void _onScheduleTagTap(
      Map<String, dynamic> proc, Map<String, dynamic> sched) {
    setState(() {
      _currentProcTag = proc['repairMainNodeCode']?.toString() ?? '';
      final schedName = sched['scheduleNodeName'] as String;
      _currentScheduleTag = _procScheduleKey(_currentProcTag, schedName);
      repairTrainInfo =
          (sched['_trains'] as List<Map<String, dynamic>>).toList();
    });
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
            onSubmitted: (v) {
              final trainNum = v.trim();
              if (trainNum.isEmpty) {
                SmartDialog.showToast('车号查询为空');
                return;
              }
              _searchTrainByNum(trainNum);
              if (repairTrainInfo.isNotEmpty) {
                Navigator.of(context).pop();
              }
            },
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
                  if (repairTrainInfo.isNotEmpty) {
                    Navigator.of(context).pop();
                  }
                } else {
                  SmartDialog.showToast('车号查询为空');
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

    // 在所有标签页中搜索
    searchInNodeList(repairMainNodeInfo);
    searchInNodeList(repairMainNodeInfo1);
    searchInNodeList(repairMainNodeInfo2);
    searchInNodeList(repairMainNodeInfo3);

    if (foundTrains.isNotEmpty) {
      setState(() {
        repairTrainInfo = foundTrains;
      });
      SmartDialog.showToast('找到 ${foundTrains.length} 条记录');
    } else {
      SmartDialog.showToast('车号查询为空');
    }
  }

  /// 构建机车详细信息列表
  Widget _buildLocomotiveDetailList() {
    if (repairTrainInfo.isEmpty) {
      return const Center(
        child: Text('暂无机车数据', style: TextStyle(color: Colors.grey)),
      );
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: repairTrainInfo.length,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemBuilder: (context, index) {
        final loco = repairTrainInfo[index];
        final timeFormat = DateFormat('yyyy-MM-dd HH:mm:ss');
        // D4 等无工序节点的修程走 trainEntry/selectAll 兜底，停留地点字段名不同需兼容
        final stopPlaceText =
            (loco['stopPlace'] ?? loco['stoppingPlace'] ?? '').toString().trim();
        final mainNodeText =
            (loco['repairMainNodeName'] ?? '').toString().trim();
        return GestureDetector(
          onTap: () {
            if (repairTrainInfo.isNotEmpty && index < repairTrainInfo.length) {
              // 根据当前标签（C4/C5/临修）取对应的修程 code
              String? repairProcCode;
              if (_currentTab == 0) repairProcCode = Global.repairProcCodeC4;
              else if (_currentTab == 1) repairProcCode = Global.repairProcCodeC5;
              else if (_currentTab == 2) repairProcCode = Global.repairProcCodeLinXiu;
              else if (_currentTab == 3) repairProcCode = Global.repairProcCodeD4;
              print('[检修进度列表→详情] tab=$_currentTab repairProcCode=$repairProcCode');
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) =>
                      PreparationDetailPage(
                        locoInfo: repairTrainInfo[index],
                        repairProcCode: repairProcCode,
                      ),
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
                        '${loco['typeName'] ?? ''}-${formatTrainNumWithEnds(loco['trainNum'], extractEnds(loco))}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (loco['arrivePlatformTime'] != null)
                        Text(
                          "入段时间: ${timeFormat.format(DateTime.parse(loco['arrivePlatformTime']))}",
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      const SizedBox(height: 8),
                      Text(
                          "停留机车地点：${stopPlaceText == 'null-null' || stopPlaceText == 'null' ? '' : stopPlaceText}",
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          )),
                      const SizedBox(height: 8),
                      Text(
                          "工序节点：$mainNodeText",
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          )),
                      const SizedBox(height: 8),
                      Text(
                          "排程节点：${(loco['scheduleNodeName']?.toString().trim() ?? loco['currentScheduleNodeName']?.toString().trim() ?? '').isEmpty ? '未排程' : (loco['scheduleNodeName']?.toString().trim() ?? loco['currentScheduleNodeName']?.toString().trim() ?? '未排程')}",
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          )),
                      const SizedBox(height: 8),
                      Text(
                          "工序转入时间：${loco['mainNodeChangeTime'] != null ? timeFormat.format(DateTime.parse(loco['mainNodeChangeTime'])) : ''}",
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          )),
                      const SizedBox(height: 8),
                      Text(
                          "计划转出时间：${loco['theoreticEndTime'] != null ? timeFormat.format(DateTime.parse(loco['theoreticEndTime'])) : ''}",
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          )),
                    ],
                  ),

                  const SizedBox(height: 8),

                  // 自检、互检、专检信息展示
                  Row(
                    children: [
                      _buildInspectionItem('自检',
                          loco['taskCertainPackageCount']?.toString() ?? '0'),
                      const SizedBox(width: 16),
                      _buildInspectionItem('互检',
                          loco['mutualInspectionCount']?.toString() ?? '0'),
                      const SizedBox(width: 16),
                      _buildInspectionItem('专检',
                          loco['specialInspectionCount']?.toString() ?? '0'),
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
  //修程 code（从检修进度列表按标签 C4/C5/临修 带入，供作业进度页查工序节点）
  final String? repairProcCode;

  const PreparationDetailPage({Key? key, this.locoInfo, this.repairMainCode, this.repairProcCode})
      : super(key: key);

  @override
  _PreparationDetailPageState createState() => _PreparationDetailPageState();
}

class _PreparationDetailPageState extends State<PreparationDetailPage> {
  final logger = AppLogger.logger;
  Map<String, dynamic> numberInfo = {};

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

  @override
  void initState() {
    super.initState();
    getNumber();
    _loadJt28Status();
  }

  // ===== 机统28状态（按当前账号权限范围） =====
  List<Map<String, dynamic>> jt28StatusList = [];
  bool jt28StatusLoading = false;
  String? jt28StatusError;
  bool jt28StatusExpanded = false;

  int? _jt28DispatchStatusOf(Map<String, dynamic> item) {
    final ds = item['dispatchStatus'];
    if (ds is num) return ds.toInt();
    return int.tryParse(ds?.toString() ?? '');
  }

  /// 10-40 待派工；50-65 待开工/作业中；70/80 待检；90/95 已完成/已放行
  int _jt28BucketOf(int? status) {
    if (status == null) return -1;
    if (status >= 10 && status <= 40) return 0;
    if (status >= 50 && status <= 65) return 1;
    if (status == 70 || status == 80) return 2;
    if (status >= 90) return 3;
    return -1;
  }

  Future<void> _loadJt28Status() async {
    final loco = widget.locoInfo;
    final trainEntryCode = (loco?['code'] ?? '').toString().trim();
    if (trainEntryCode.isEmpty) return;
    setState(() {
      jt28StatusLoading = true;
      jt28StatusError = null;
    });
    try {
      final user = Global.profile.permissions?.user;
      final bodyData = <String, dynamic>{
        'code': null,
        'trainType': (loco?['typeName'] ?? '').toString(),
        'machineModel': (loco?['typeCode'] ?? '').toString(),
        'faultyComponent': '',
        'queryConfigCodeList': <dynamic>[],
        'queryRoleId': null,
        'queryStartTime': null,
        'queryEndTime': null,
        'repairPerson': null,
        'trainEntryCode': trainEntryCode,
        'deptId': user?.dept?.parentId,
        'deptName': user?.dept?.parentName,
      };
      final r = await ProductApi().selectRepairSys28ByConfigCodeList(
        queryParametrs: {'pageNum': 1, 'pageSize': 200},
        data: bodyData,
      );
      Map? data;
      if (r is Map) {
        final inner = r['data'];
        if (inner is Map) {
          final inner2 = inner['data'];
          data = inner2 is Map ? inner2 : inner;
        } else {
          data = r;
        }
      }
      final rows = data?['rows'];
      final list = <Map<String, dynamic>>[];
      final seenCodes = <String>{};
      if (rows is List) {
        for (final e in rows) {
          if (e is! Map) continue;
          final row = Map<String, dynamic>.from(e);
          final code = (row['code'] ?? '').toString();
          // 同一 code 只保留一条，避免视图关联查询造成重复计数
          if (code.isNotEmpty && !seenCodes.add(code)) continue;
          list.add(row);
        }
      }
      if (!mounted) return;
      setState(() {
        jt28StatusList = list;
        jt28StatusLoading = false;
      });
    } catch (e) {
      logger.e('[检修进度-机统28状态] 加载失败: $e');
      if (!mounted) return;
      setState(() {
        jt28StatusLoading = false;
        jt28StatusError = '机统28状态加载失败，点击重试';
      });
    }
  }

  void _openJt28Detail(Map<String, dynamic> row) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => JtSearch(
          trainNum: (widget.locoInfo?['trainNum'] ?? '').toString(),
          trainNumCode: (widget.locoInfo?['trainNumCode'] ?? '').toString(),
          typeName: (widget.locoInfo?['typeName'] ?? '').toString(),
          typeCode: (widget.locoInfo?['typeCode'] ?? '').toString(),
          trainEntryCode: (widget.locoInfo?['code'] ?? '').toString(),
          initialCode: (row['code'] ?? '').toString(),
        ),
      ),
    ).then((_) {
      if (mounted) {
        getNumber();
        _loadJt28Status();
      }
    });
  }

  String _jt28Text(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      final v = (row[key] ?? '').toString().trim();
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  Widget _buildJt28StatusCard() {
    final counts = [0, 0, 0, 0];
    for (final row in jt28StatusList) {
      final bucket = _jt28BucketOf(_jt28DispatchStatusOf(row));
      if (bucket >= 0) counts[bucket]++;
    }
    final total = jt28StatusList.length;

    String overallText;
    Color overallColor;
    if (total == 0) {
      overallText = '未提报';
      overallColor = Colors.grey;
    } else if (counts[2] > 0) {
      overallText = '待检';
      overallColor = kJt28DispatchStatusColor[70]!;
    } else if (counts[3] == total) {
      overallText = '已完成';
      overallColor = kJt28DispatchStatusColor[90]!;
    } else {
      overallText = '处理中';
      overallColor = kJt28DispatchStatusColor[50]!;
    }

    return Card(
      margin: EdgeInsets.zero,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '机统28状态',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    '按当前账号权限范围',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: overallColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    overallText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (jt28StatusLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (jt28StatusError != null)
              InkWell(
                onTap: _loadJt28Status,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      const Icon(Icons.refresh, size: 16, color: Colors.grey),
                      const SizedBox(width: 6),
                      Text(
                        jt28StatusError!,
                        style: const TextStyle(
                            fontSize: 13, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              )
            else if (total == 0)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '本车暂无机统28记录',
                  style: TextStyle(fontSize: 13, color: Colors.grey),
                ),
              )
            else ...[
              Row(
                children: [
                  _buildJt28SummaryItem(
                      '待派工', counts[0], kJt28DispatchStatusColor[40]!),
                  _buildJt28SummaryItem(
                      '待开工/作业中', counts[1], kJt28DispatchStatusColor[50]!),
                  _buildJt28SummaryItem(
                      '待互检/专检', counts[2], kJt28DispatchStatusColor[70]!),
                  _buildJt28SummaryItem(
                      '已完成/已放行', counts[3], kJt28DispatchStatusColor[90]!),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '共 $total 条',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const Divider(height: 16),
              ...() {
                final visible = jt28StatusExpanded
                    ? jt28StatusList
                    : jt28StatusList.take(3).toList();
                final rows = <Widget>[];
                for (var i = 0; i < visible.length; i++) {
                  if (i > 0) {
                    rows.add(const Divider(height: 1));
                  }
                  rows.add(_buildJt28StatusRow(visible[i]));
                }
                return rows;
              }(),
              if (jt28StatusList.length > 3)
                Align(
                  alignment: Alignment.center,
                  child: TextButton(
                    onPressed: () {
                      setState(() {
                        jt28StatusExpanded = !jt28StatusExpanded;
                      });
                    },
                    child: Text(
                      jt28StatusExpanded
                          ? '收起'
                          : '展开全部（${jt28StatusList.length}）',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildJt28SummaryItem(String label, int count, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration:
                    BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJt28StatusRow(Map<String, dynamic> row) {
    final statusCode = _jt28DispatchStatusOf(row);
    final fault = _jt28Text(row, [
      'faultDescription',
      'faultInformation',
      'faultDesc',
      'faultPhenomenon',
      'jt28DisplayText',
      'faultComponentName',
    ]);
    final process = _jt28Text(row, [
      'processMainNode',
      'repairMainNodeName',
      'repairMainNode',
    ]);
    final schedule = _jt28Text(row, ['scheduleNodeName']);
    final dept = _jt28Text(row, ['deptName']);
    final team = _jt28Text(row, ['teamName']);
    final repair = _jt28Text(row, ['repairName', 'repairUserName']);
    final reportDate =
        _jt28Text(row, ['reportDate', 'reportShowDate', 'createdTime']);
    final meta = [dept, team, repair]
        .where((e) => e.isNotEmpty)
        .join(' · ');

    return InkWell(
      onTap: () => _openJt28Detail(row),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fault.isEmpty ? '（无故障现象描述）' : fault,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w600),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (process.isNotEmpty || schedule.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '工序：${process.isEmpty ? '无' : process}  排程：${schedule.isEmpty ? '未排程' : schedule}',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black87),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (meta.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        meta,
                        style: const TextStyle(
                            fontSize: 12, color: Colors.grey),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (reportDate.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '提报：$reportDate',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.grey),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Jt28DispatchStatusBadge(
                statusCode: statusCode,
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('检修进度'),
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
                  title: '作业进度',
                  locoInfo: widget.locoInfo,
                  // 将locoInfo传递给TaskCard
                  onTap: () async {
                    // 修程 code：优先用列表页按标签传入的 widget.repairProcCode（C4/C5/临修），
                    // 没有再从 locoInfo 三重兜底
                    final locoInfo = widget.locoInfo ?? <String, dynamic>{};
                    final repairProcCode = widget.repairProcCode ??
                        (locoInfo['repairProcCode'] ??
                                locoInfo['repair_procode'] ??
                                locoInfo['procCode'])
                            .toString();
                    final repairProcName = (locoInfo['repairProcName'] ??
                            locoInfo['repair_proce_name'] ??
                            locoInfo['procName'] ??
                            locoInfo['repairProc'])
                        ?.toString();
                    print('[检修进度→作业进度] repairProcCode=$repairProcCode '
                        '(来源=${widget.repairProcCode != null ? "列表页带入" : "locoInfo兜底"})');
                    logger.i('[检修进度→作业进度] locoInfo keys=${locoInfo.keys.toList()}');
                    logger.i('[检修进度→作业进度] repairProcCode=$repairProcCode repairProcName=$repairProcName');
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => WorkProgressPage(
                                trainInfo: widget.locoInfo,
                                repairProcCode: repairProcCode,
                                repairProcName: repairProcName,
                              )),
                    );
                  },
                ),
                TaskCard(
                  title: '异常',

                  locoInfo: widget.locoInfo, // 将locoInfo传递给TaskCard
                  onTap: () {
                    // List<String>? roles = Global.profile.permissions?.roles;
                    // 在这里处理待作业的点击事件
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
                    ).then((_) {
                      if (mounted) {
                        getNumber();
                        _loadJt28Status();
                      }
                    });
                  },
                ),
                TaskCard(
                  title: '机统28班组派工',
                  onTap: () {
                    // List<String>? roles = Global.profile.permissions?.roles;
                    // 在这里处理待作业的点击事件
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
                    ).then((_) {
                      if (mounted) {
                        getNumber();
                        _loadJt28Status();
                      }
                    });
                  },
                ),
                TaskCard(
                  title: '检修调令',

                  locoInfo: widget.locoInfo, // 将locoInfo传递给TaskCard
                  onTap: () {
                    // List<String>? roles = Global.profile.permissions?.roles;
                    // 在这里处理待作业的点击事件
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => TrainRepairProgressPage(
                                // 带端位的完整车号（5068A/5068B），
                                // 进度页才能只定位到对应的那一台
                                initialSearchText: formatTrainNumWithEnds(
                                  widget.locoInfo?['trainNum'],
                                  extractEnds(widget.locoInfo),
                                ),
                              )),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 24),
            _buildJt28StatusCard(),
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
              '${widget.locoInfo?['typeName'] ?? ''} ${formatTrainNumWithEnds(widget.locoInfo?['trainNum'], extractEnds(widget.locoInfo))}',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              widget.locoInfo != null &&
                      widget.locoInfo!['arrivePlatformTime'] != null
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
            // D4 等无工序节点的修程走 trainEntry/selectAll，字段名为 stoppingPlace
            value: (widget.locoInfo?['stopPlace'] ??
                        widget.locoInfo?['stoppingPlace'] ??
                        '无')
                    .toString() ==
                'null-null'
                ? '无'
                : (widget.locoInfo?['stopPlace'] ??
                        widget.locoInfo?['stoppingPlace'] ??
                        '无')
                    .toString()),
        const SizedBox(height: 8),
        // 每一项单独一行显示
        _InfoItem(
            label: '工序节点',
            value: widget.locoInfo?['repairMainNodeName'] != ''
                ? (widget.locoInfo?['repairMainNodeName'] ?? '无')
                : '无'),
        const SizedBox(height: 8),
        _InfoItem(
            label: '工序转入时间',
            value: widget.locoInfo != null &&
                    widget.locoInfo!['mainNodeChangeTime'] != null
                ? timeFormat.format(
                    DateTime.parse(widget.locoInfo!['mainNodeChangeTime']))
                : '无'),
        const SizedBox(height: 8),
        _InfoItem(
            label: '工序转出时间',
            value: widget.locoInfo != null &&
                    widget.locoInfo!['theoreticEndTime'] != null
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

class TaskCard extends StatelessWidget {
  final String title;

  final Map<String, dynamic>? locoInfo;
  final VoidCallback? onTap;

  const TaskCard({
    Key? key,
    required this.title,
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
              ],
            ),
            Row(
              children: [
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
                  child: const Text('查看'),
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

class TrainRepairOrderPage extends StatefulWidget {
  final Map<String, dynamic>? locoInfo;
  const TrainRepairOrderPage({super.key, this.locoInfo});

  @override
  State<TrainRepairOrderPage> createState() => _TrainRepairOrderPageState();
}

class _TrainRepairOrderPageState extends State<TrainRepairOrderPage> {
  final logger = AppLogger.logger;

  bool _loading = true;
  List<Map<String, dynamic>> _rows = [];

  final Map<int, dynamic> _noticeMap = const {
    0: '调车调令',
    1: '检修计划',
    2: '临修调令',
    3: '机车配置签收',
    4: '售后服务-调查清单',
    5: '机车入段调令',
    6: '机务段下发调令',
    7: '作业人员修改调令',
    8: '转序调令',
    9: '轮径修改调令',
    10: '轮径尺寸调令',
    11: '轮径镟削调令',
    12: '修改派工单',
    13: '售后修程通知单',
    14: '放行调令',
    15: '放行申请',
    16: '计划排产调令',
    17: '售后通知单',
    18: '工人工装变更通知单',
    19: '材料工艺变更通知单',
    20: 'jt28提报单',
    22: '检修过程故障处置单',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
    });
    try {
      final trainEntryCode = (widget.locoInfo?['code'] ?? '').toString().trim();
      if (trainEntryCode.isEmpty) {
        setState(() {
          _rows = [];
          _loading = false;
        });
        return;
      }
      final r = await ProductApi().getTrainRepairDynamics(
          queryParametrs: {'trainEntryCode': trainEntryCode});
      final rows = (r is List)
          ? r
              .whereType<Map>()
              .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
              .toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      logger.e('加载检修调令失败: $e');
      if (!mounted) return;
      setState(() {
        _rows = [];
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final typeName = (widget.locoInfo?['typeName'] ?? '').toString();
    final trainNum = formatTrainNumWithEnds(
        widget.locoInfo?['trainNum'], widget.locoInfo?['ends']);
    final title =
        (typeName.isEmpty && trainNum.isEmpty) ? '检修调令' : '$typeName $trainNum';

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        backgroundColor: Colors.white,
        elevation: 1,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          )
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: _rows.isEmpty
                  ? ListView(
                      children: const [
                        SizedBox(height: 180),
                        Center(child: Text('暂无数据')),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16.0),
                      itemCount: _rows.length,
                      itemBuilder: (context, index) {
                        final it = _rows[index];
                        final st = it['shuntingType'];
                        final stInt =
                            st is int ? st : int.tryParse(st?.toString() ?? '');
                        final typeText =
                            _noticeMap[stInt] ?? (stInt?.toString() ?? '');
                        return Card(
                          margin: const EdgeInsets.only(bottom: 16.0),
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '流水号: ${it['shuntingEncode'] ?? ''}',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '调令类型: $typeText',
                                  style: const TextStyle(
                                    color: Colors.green,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '修程（故障）内容: ${it['faultContent'] ?? ''}',
                                  style: const TextStyle(fontSize: 14),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '检修进度内容及调令: ${it['repairProgressContent'] ?? ''}',
                                  style: const TextStyle(fontSize: 14),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '发送人员: ${it['sendUserName'] ?? ''}',
                                  style: const TextStyle(fontSize: 14),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '接受人员: ${it['receiveUserName'] ?? ''}',
                                  style: const TextStyle(fontSize: 14),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '开始时间: ${it['startTime'] ?? ''}',
                                  style: const TextStyle(fontSize: 14),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '结束时间: ${it['endTime'] ?? ''}',
                                  style: const TextStyle(fontSize: 14),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
    );
  }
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
              '${widget.locoInfo?['typeName'] ?? ''} ${formatTrainNumWithEnds(widget.locoInfo?['trainNum'], extractEnds(widget.locoInfo))}',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              widget.locoInfo != null &&
                      widget.locoInfo!['arrivePlatformTime'] != null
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
            // D4 等无工序节点的修程走 trainEntry/selectAll，字段名为 stoppingPlace
            value: (widget.locoInfo?['stopPlace'] ??
                        widget.locoInfo?['stoppingPlace'] ??
                        '无')
                    .toString() ==
                'null-null'
                ? '无'
                : (widget.locoInfo?['stopPlace'] ??
                        widget.locoInfo?['stoppingPlace'] ??
                        '无')
                    .toString()),
        const SizedBox(height: 8),
        _InfoItem(
            label: '工序节点',
            value: widget.locoInfo?['repairMainNodeName'] != ''
                ? (widget.locoInfo?['repairMainNodeName'] ?? '无')
                : '无'),
        const SizedBox(height: 8),
        _InfoItem(
            label: '工序转入时间',
            value: widget.locoInfo != null &&
                    widget.locoInfo!['mainNodeChangeTime'] != null
                ? timeFormat.format(
                    DateTime.parse(widget.locoInfo!['mainNodeChangeTime']))
                : '无'),
        const SizedBox(height: 8),
        _InfoItem(
            label: '工序转出时间',
            value: widget.locoInfo != null &&
                    widget.locoInfo!['theoreticEndTime'] != null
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
  final Map<String, dynamic>? task;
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
      final success = response is Map &&
          (response['code'] == 200 ||
              response['data'] is Map &&
                  ((response['data'] as Map)['code'] ?? '')
                      .toString()
                      .startsWith('S_'));
      if (success) {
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
