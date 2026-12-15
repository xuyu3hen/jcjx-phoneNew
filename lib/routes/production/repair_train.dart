import 'package:intl/intl.dart';
import 'dart:async';
import 'dart:isolate';

import 'package:camera/camera.dart' show ResolutionPreset;
import 'package:jcjx_phone/routes/production/jt_work.dart';
import 'package:jcjx_phone/routes/production/package_complete.dart';
import 'package:jcjx_phone/routes/production/package_mutual.dart';
import 'package:jcjx_phone/routes/production/package_special.dart';
import 'package:jcjx_phone/routes/production/special_work.dart';
import 'package:path_provider/path_provider.dart';
import '../../index.dart';
import 'mutual_work.dart';

/// 主页面：机车检修
class TrainRepairPage extends StatefulWidget {
  const TrainRepairPage({super.key});

  @override
  State<TrainRepairPage> createState() => _TrainRepairPageState();
}

class _TrainRepairPageState extends State<TrainRepairPage> {
  int _currentTab = 0; // 0: 在整机车，1: 已整机车

  // 创建 Logger 实例
  var logger = AppLogger.logger;

  int num = 0;

  int count1 = 0;

  int count2 = 0;

  int count3 = 0;

  int count4 = 0;

  String _currentProcTag = '';

  List<Map<String, dynamic>> repairTrainInfo = [];

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  // 初始化数据加载
  Future<void> _loadInitialData() async {
    // 1. 登录/首页触发的预加载正在进行 → 复用同一个 Future，不发第二次请求
    final inFlight = Global.awaitUserRepairTrainPreload();
    if (inFlight != null) {
      await inFlight;
    } else if (Global.isUserRepairTrainDataLoaded) {
      // 2. 已有成功缓存（不受时间限制）→ 立即展示，后台静默刷新，退出重进不重新转圈
      _adoptGlobalCache();
      Global.startUserRepairTrainPreload();
      return;
    } else {
      // 3. 没有缓存也没有在途请求 → 主动加载
      await Global.startUserRepairTrainPreload();
    }

    if (!mounted) return;
    if (Global.isUserRepairTrainDataLoaded) {
      _adoptGlobalCache();
    } else if (_globalCacheHasAnyData()) {
      // 加载失败但有历史缓存：展示旧数据，让用户仍可作业，同时提示
      _adoptGlobalCache();
      showToast('数据刷新失败，当前为上次缓存数据');
    } else {
      // 既没加载成功也没有任何历史数据：显示错误态，可点击重试
      setState(() {
        _isLoading = false;
        _loadError = true;
      });
    }
  }

  // Global 缓存里是否有任意可用数据
  bool _globalCacheHasAnyData() =>
      Global.cachedUserRepairMainNodeInfoC4.isNotEmpty ||
      Global.cachedUserRepairMainNodeInfoC5.isNotEmpty ||
      Global.cachedUserRepairMainNodeInfoLinXiu.isNotEmpty ||
      Global.cachedUserRepairMainNodeInfoD4.isNotEmpty;

  // 采用 Global 缓存并刷新本页状态
  void _adoptGlobalCache() {
    setState(() {
      repairMainNodeInfo = Global.cachedUserRepairMainNodeInfoC4;
      repairMainNodeInfo1 = Global.cachedUserRepairMainNodeInfoC5;
      repairMainNodeInfo2 = Global.cachedUserRepairMainNodeInfoLinXiu;
      repairMainNodeInfo3 = Global.cachedUserRepairMainNodeInfoD4;
      count1 = 0;
      count2 = 0;
      count3 = 0;
      count4 = 0;
      for (final element in repairMainNodeInfo) {
        count1 += (element['count'] as int? ?? 0);
      }
      for (final element in repairMainNodeInfo1) {
        count2 += (element['count'] as int? ?? 0);
      }
      for (final element in repairMainNodeInfo2) {
        count3 += (element['count'] as int? ?? 0);
      }
      for (final element in repairMainNodeInfo3) {
        count4 += (element['count'] as int? ?? 0);
      }
      _isLoading = false;
      _loadError = false;
    });
    // 默认选中当前标签第一个工序节点（在 build 后刷新一次确保右侧展示）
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
    await Global.startUserRepairTrainPreload();
    if (!mounted) return;
    if (Global.isUserRepairTrainDataLoaded || _globalCacheHasAnyData()) {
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
    await Global.startUserRepairTrainPreload();
    if (!mounted) return;
    if (Global.isUserRepairTrainDataLoaded) {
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

  bool _isLoading = true; // 加载状态标识
  bool _loadError = false; // 加载失败且无任何缓存时为 true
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

  // 加载失败视图：给出重试入口，不再是让用户对着空页面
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
        '检修作业-机车',
        style: TextStyle(color: Colors.black),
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
              // 标签：D4（未配置工序节点时按修程平铺本人作业车辆）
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
      _currentProcTag = firstProc['repairMainNodeCode'];
      final scheduleNodes = _extractScheduleNodesFromProc(firstProc);
      if (scheduleNodes.isNotEmpty) {
        final firstSchedule = scheduleNodes[0];
        _currentScheduleTag = _procScheduleKey(
            _currentProcTag, firstSchedule['scheduleNodeName']);
        repairTrainInfo = _safeTrainEntryList(firstSchedule['trainEntryList']);
      } else {
        _currentScheduleTag = null;
        repairTrainInfo = [];
      }
    } else {
      // 如果没有工序节点，清空相关数据
      _currentProcTag = '';
      _currentScheduleTag = null;
      repairTrainInfo = [];
    }
    // postframe 调用时需要主动触发一次重建，右侧机车列表才能立即显示
    if (mounted) setState(() {});
  }

  List<Map<String, dynamic>> repairMainNodePage = [];

  /// 构建工序节点标签列表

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
                          color:
                              isProcSelected ? Colors.blue : Colors.black,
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
                final sCount =
                    sched['count'] is int ? sched['count'] as int : 0;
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
    // 可以在这里添加获取对应工序数据的逻辑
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

  /// 根据车号搜索机车，跳转到对应修程(C4/C5/临修)和工序/排程节点
  void _searchTrainByNum(String trainNum) {
    // 命中结果：记录机车所在的修程标签页、工序节点、排程节点
    List<Map<String, dynamic>> hits = [];

    void searchInNodeList(int tabIndex, String tabName,
        List<Map<String, dynamic>> nodeList) {
      for (var node in nodeList) {
        if (node['trainEntryList'] is List) {
          for (var train in node['trainEntryList']) {
            if (train is Map<String, dynamic> &&
                (train['trainNum']?.toString().contains(trainNum) ?? false)) {
              hits.add({
                'tabIndex': tabIndex,
                'tabName': tabName,
                'proc': node,
                'procName': (node['repairMainNodeName'] ?? '').toString(),
                'schedName': (train['scheduleNodeName'] ??
                        train['currentScheduleNodeName'] ??
                        '未排程')
                    .toString(),
                'trainNum': (train['trainNum'] ?? '').toString(),
              });
            }
          }
        }
      }
    }

    // 在所有修程标签页中搜索
    searchInNodeList(0, 'C4', repairMainNodeInfo);
    searchInNodeList(1, 'C5', repairMainNodeInfo1);
    searchInNodeList(2, '临修', repairMainNodeInfo2);
    searchInNodeList(3, 'D4', repairMainNodeInfo3);

    if (hits.isEmpty) {
      showToast('未找到相关车号');
      return;
    }

    // 按位置(标签页+工序+排程)去重，同一位置可能有多条机车
    final List<Map<String, dynamic>> locations = [];
    final Set<String> seen = {};
    for (final h in hits) {
      final key =
          '${h['tabIndex']}_${h['proc']['repairMainNodeCode']}_${h['schedName']}';
      if (seen.add(key)) locations.add(h);
    }

    if (locations.length == 1) {
      _jumpToTrainLocation(locations.first);
    } else {
      _showTrainLocationDialog(locations);
    }
  }

  /// 跳转到机车所在的修程标签页与工序/排程节点，命中车号排在列表最前
  void _jumpToTrainLocation(Map<String, dynamic> hit) {
    final proc = hit['proc'] as Map<String, dynamic>;
    final schedName = hit['schedName'].toString();
    final procCode = proc['repairMainNodeCode'];
    final scheduleNodes = _extractScheduleNodesFromProc(proc);
    Map<String, dynamic>? sched;
    for (final s in scheduleNodes) {
      if ((s['scheduleNodeName'] ?? '').toString() == schedName) {
        sched = s;
        break;
      }
    }
    if (!mounted) return;
    final hitNum = hit['trainNum'].toString();
    final trains = sched != null
        ? _safeTrainEntryList(sched['trainEntryList'])
        : _safeTrainEntryList(proc['trainEntryList']);
    // 命中的机车排在最前：搜索后第一张卡片就是结果，无需滑动
    bool isHit(Map<String, dynamic> t) =>
        t['trainNum']?.toString().contains(hitNum) ?? false;
    final matched = trains.where(isHit).toList();
    final others = trains.where((t) => !isHit(t)).toList();
    setState(() {
      _currentTab = hit['tabIndex'] as int;
      _currentProcTag = procCode;
      _currentScheduleTag =
          sched != null ? _procScheduleKey(procCode, schedName) : null;
      repairTrainInfo = [...matched, ...others];
    });
    showToast('已定位到 ${hit['tabName']} · ${hit['procName']} · $schedName');
  }

  /// 多处命中时弹窗选择要跳转的位置
  void _showTrainLocationDialog(List<Map<String, dynamic>> locations) {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text('找到 ${locations.length} 处，请选择'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: locations.map((loc) {
                return ListTile(
                  dense: true,
                  leading: const Icon(Icons.train, color: Colors.blue),
                  title: Text(
                    '${loc['tabName']} · ${loc['procName']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '排程节点：${loc['schedName']}  车号：${loc['trainNum']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _jumpToTrainLocation(loc);
                  },
                );
              }).toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
          ],
        );
      },
    );
  }

  /// 构建机车详细信息列表
  Widget _buildLocomotiveDetailList() {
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
        // D4 等无工序节点的修程走兜底接口，停留地点字段名为 stoppingPlace
        final stopPlaceText =
            (loco['stopPlace'] ?? loco['stoppingPlace'] ?? '').toString().trim();
        return GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) =>
                    PreparationDetailPage(locoInfo: repairTrainInfo[index]),
              ),
            );
          },
          child: Card(
            margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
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
                        (() {
                          final typeName =
                              (loco['typeName'] ?? '').toString().trim();
                          final trainNum = formatTrainNumWithEnds(
                            loco['trainNum'],
                            extractEnds(loco),
                          );
                          if (typeName.isEmpty) return trainNum;
                          if (trainNum.isEmpty) return typeName;
                          return '$typeName $trainNum';
                        })(),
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
                          "工序节点：${(loco['repairMainNodeName'] ?? '').toString().trim().isEmpty ? '' : loco['repairMainNodeName']}",
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          )),
                      const SizedBox(height: 8),
                      Text(
                        "排程节点：${(loco['scheduleNodeName'] ?? loco['currentScheduleNodeName'] ?? '') != '' ? (loco['scheduleNodeName'] ?? loco['currentScheduleNodeName'] ?? '') : ''}",
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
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

  //获取待作业数量
  void getNumber() async {
    Map<String, dynamic> params = {
      'trainEntryCode': widget.locoInfo?['code'],
      'userId': Global.profile.permissions?.user.userId
    };
    try {
      var r = await ProductApi()
          .getPackageAndInspectionStatistics(queryParametrs: params);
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
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('检修作业-明细'),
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
                  title: '待范围作业',
                  subtitle: '工序节点范围作业包清单',
                  count:
                      '${numberInfo['completePackageCount'] ?? 0}/${numberInfo['totalPackageCount'] ?? 0}',
                  locoInfo: widget.locoInfo, // 将locoInfo传递给TaskCard
                  onTap: () {
                    // 在这里处理待作业的点击事件
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) =>
                              PackageInfo(locoInfo: widget.locoInfo)),
                    ).then((_) {
                      // 统一刷新链：无论页面以何种方式返回，都刷新统计
                      if (mounted) getNumber();
                    });
                  },
                ),
                // TaskCard(
                //   title: '待派工',
                //   subtitle: '当前机车下需处理的活件总数',
                //   count: '1',
                // ),
                // TaskCard(
                //   title: '待销活',
                //   subtitle: '当前机车下本人需要销活的活件总数',
                //   count: '1',
                // ),
                TaskCard(
                  title: '待机统28作业内容',
                  subtitle: '机车机统28作业清单',
                  count:
                      '${numberInfo['completeJt28Count'] ?? 0}/${numberInfo['totalJt28Count'] ?? 0}',
                  locoInfo: widget.locoInfo, // 将locoInfo传递给TaskCard
                  onTap: () {
                    // 在这里处理待作业的点击事件
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) =>
                              // MutualPackageList(
                              //       trainNum: widget.locoInfo?['trainNum'] ?? '',
                              //       trainNumCode:
                              //           widget.locoInfo?['trainNumCode'] ?? '',
                              //       typeName: widget.locoInfo?['typeName'] ?? '',
                              //       typeCode: widget.locoInfo?['typeCode'] ?? '',
                              //       trainEntryCode: widget.locoInfo?['code'] ?? '',
                              //     )
                              JtWorkList(
                                trainNum: widget.locoInfo?['trainNum'] ?? '',
                                trainNumCode:
                                    widget.locoInfo?['trainNumCode'] ?? '',
                                typeName: widget.locoInfo?['typeName'] ?? '',
                                typeCode: widget.locoInfo?['typeCode'] ?? '',
                                // 与统计卡/其他列表保持同一入段编码口径
                                trainEntryCode:
                                    widget.locoInfo?['code'] ?? '',
                              )),
                    ).then((_) {
                      // 统一刷新链：无论页面以何种方式返回，都刷新统计
                      if (mounted) getNumber();
                    });
                  },
                ),
                TaskCard(
                  title: '待范围互检作业',
                  subtitle: '工序互检作业清单',
                  count: '${numberInfo['needToMutualInspectionCount'] ?? 0}',
                  locoInfo: widget.locoInfo, // 将locoInfo传递给TaskCard
                  onTap: () async {
                    // 在这里处理待作业的点击事件
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => MutualPackageList(
                                trainNum: widget.locoInfo?['trainNum'] ?? '',
                                trainNumCode:
                                    widget.locoInfo?['trainNumCode'] ?? '',
                                typeName: widget.locoInfo?['typeName'] ?? '',
                                typeCode: widget.locoInfo?['typeCode'] ?? '',
                                trainEntryCode: widget.locoInfo?['code'] ?? '',
                              )),
                    ).then((_) {
                      // 统一刷新链：无论页面以何种方式返回，都刷新统计
                      if (mounted) getNumber();
                    });
                  },
                ),
                TaskCard(
                  title: '待范围专检作业',
                  subtitle: '工序专检作业清单',
                  count: '${numberInfo['needToSpecialInspectionCount'] ?? 0}',
                  locoInfo: widget.locoInfo, // 将locoInfo传递给TaskCard
                  onTap: () {
                    // 在这里处理待作业的点击事件
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => SpecialPackageList(
                                trainNum: widget.locoInfo?['trainNum'] ?? '',
                                trainNumCode:
                                    widget.locoInfo?['trainNumCode'] ?? '',
                                typeName: widget.locoInfo?['typeName'] ?? '',
                                typeCode: widget.locoInfo?['typeCode'] ?? '',
                                trainEntryCode: widget.locoInfo?['code'] ?? '',
                              )),
                    ).then((_) {
                      // 统一刷新链：无论页面以何种方式返回，都刷新统计
                      if (mounted) getNumber();
                    });
                  },
                ),
                TaskCard(
                  title: '待机统28互检作业',
                  subtitle: '工序互检作业清单',
                  count:
                      '${numberInfo['jt28NeedToMutualInspectionCount'] ?? 0}',
                  locoInfo: widget.locoInfo, // 将locoInfo传递给TaskCard
                  onTap: () {
                    // 在这里处理待作业的点击事件
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => MutualWorkList(
                                trainNum: widget.locoInfo?['trainNum'] ?? '',
                                trainNumCode:
                                    widget.locoInfo?['trainNumCode'] ?? '',
                                typeName: widget.locoInfo?['typeName'] ?? '',
                                typeCode: widget.locoInfo?['typeCode'] ?? '',
                                trainEntryCode: widget.locoInfo?['code'] ?? '',
                              )),
                    ).then((_) {
                      // 统一刷新链：无论页面以何种方式返回，都刷新统计
                      if (mounted) getNumber();
                    });
                  },
                ),
                TaskCard(
                  title: '待机统28专检作业',
                  subtitle: '工序专检作业清单',
                  count:
                      '${numberInfo['jt28NeedToSpecialInspectionCount'] ?? 0}',
                  locoInfo: widget.locoInfo, // 将locoInfo传递给TaskCard
                  onTap: () {
                    // 在这里处理待作业的点击事件
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => SpecialWorkList(
                                trainNum: widget.locoInfo?['trainNum'] ?? '',
                                trainNumCode:
                                    widget.locoInfo?['trainNumCode'] ?? '',
                                typeName: widget.locoInfo?['typeName'] ?? '',
                                typeCode: widget.locoInfo?['typeCode'] ?? '',
                                trainEntryCode: widget.locoInfo?['code'] ?? '',
                              )),
                    ).then((_) {
                      // 统一刷新链：无论页面以何种方式返回，都刷新统计
                      if (mounted) getNumber();
                    });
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
    return LocoInfoCard(locoInfo: widget.locoInfo);
  }

  Widget _buildActionButtons() {
    return Row(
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
        //     onPressed: () {
        //       // 跳转到ApplyList页面
        //       Navigator.push(
        //         context,
        //         MaterialPageRoute(
        //           builder: (context) => ApplyList(
        //             trainNum: widget.locoInfo?['trainNum'] ?? '',
        //             trainNumCode: widget.locoInfo?['trainNumCode'] ?? '',
        //             typeName: widget.locoInfo?['typeName'] ?? '',
        //             typeCode: widget.locoInfo?['typeCode'] ?? '',
        //             trainEntryCode: widget.locoInfo?['code'] ?? '',
        //           ),
        //         ),
        //       );
        //     },
        //     style: ElevatedButton.styleFrom(
        //       backgroundColor: Colors.blue,
        //       foregroundColor: Colors.white,
        //     ),
        //     child: const Text('检修调度命令'),
        //   ),
        // ),
        const SizedBox(width: 8),
        Expanded(
          child: ElevatedButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => Vehicle28Form(
                    locoInfo: widget.locoInfo,
                  ),
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            child: const Text('机统28提报'),
          ),
        ),
      ],
    );
  }
}

/// 机车基本信息紧凑卡片（明细 / 作业包 / 项点 共用）
/// 工序节点与排程节点放同一行，整体压缩高度，把空间留给更重要的作业包
class LocoInfoCard extends StatelessWidget {
  final Map<String, dynamic>? locoInfo;
  const LocoInfoCard({super.key, required this.locoInfo});

  String _fmt(dynamic v) {
    if (v == null) return '无';
    try {
      return DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.parse(v.toString()));
    } catch (_) {
      return '无';
    }
  }

  @override
  Widget build(BuildContext context) {
    final li = locoInfo;
    // D4 等无工序节点的修程走兜底接口，停留地点字段名为 stoppingPlace
    final stopRaw =
        (li?['stopPlace'] ?? li?['stoppingPlace'])?.toString() ?? '';
    final stop = stopRaw != 'null-null' && stopRaw.trim().isNotEmpty
        ? stopRaw
        : '无';
    final mainNode =
        (li?['repairMainNodeName']?.toString().trim() ?? '').isNotEmpty
            ? li!['repairMainNodeName'].toString()
            : '无';
    final schedA = li?['scheduleNodeName']?.toString().trim() ?? '';
    final schedB = li?['currentScheduleNodeName']?.toString().trim() ?? '';
    final schedNode =
        (schedA.isNotEmpty || schedB.isNotEmpty) ? (schedA.isNotEmpty ? schedA : schedB) : '无';
    final header =
        '${li?['typeName'] ?? ''} ${formatTrainNumWithEnds(li?['trainNum'], extractEnds(li))}';
    final arrive = li != null && li['arrivePlatformTime'] != null
        ? _fmt(li['arrivePlatformTime'])
        : '--';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 标题行：车型车号 + 入段时间（紧凑并排）
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  header,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '入段 $arrive',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // 每个字段独占一行，value 允许完整换行显示
          _pair('工序节点', mainNode),
          const SizedBox(height: 6),
          _pair('排程节点', schedNode),
          const SizedBox(height: 6),
          _pair('停留地点', stop),
          const SizedBox(height: 6),
          _pair('工序转入', _fmt(li?['mainNodeChangeTime'])),
          const SizedBox(height: 6),
          _pair('工序转出', _fmt(li?['theoreticEndTime'])),
        ],
      ),
    );
  }

  Widget _pair(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 70,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              color: Colors.black87,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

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
      onTap: onTap ??
          () {
            // 默认的点击处理逻辑
            if (title == '待作业') {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const PackageInfo()),
              );
            }
          },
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
            Text(
              count,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

//待范围作业
class PackageInfo extends StatefulWidget {
  //机车信息
  final Map<String, dynamic>? locoInfo;

  const PackageInfo({
    Key? key,
    this.locoInfo,
  }) : super(key: key);
  @override
  State<PackageInfo> createState() => _PackageInfoState();
}

class _PackageInfoState extends State<PackageInfo> {
  var logger = AppLogger.logger;

  List<Map<String, dynamic>> packageList = [];

  @override
  void initState() {
    super.initState();
    // getWorkPackage();
  }

  void getWorkPackage() async {
    Map<String, dynamic> params = {
      'trainEntryCode': widget.locoInfo?['code'],
      'userId': Global.profile.permissions?.user.userId
    };
    logger.i(params);
    var r = await ProductApi().getPersonalWorkPackage(queryParametrs: params);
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

  var logger = AppLogger.logger;

  List<Map<String, dynamic>> packageList = [];

  // 在状态类中添加变量
  List<Map<String, dynamic>> pendingUploadData = [];
  bool isUploading = false;

  // 工序节点分组：code → name / sort
  final Map<String, String> _nodeNameMap = {};
  final Map<String, int> _nodeSortMap = {};
  // 工序节点分组的展开状态；未设置时默认展开当前节点分组
  final Map<String, bool> _nodeExpandedOverride = {};

  // 作业包按机车缓存：再次进入同一机车时先展示缓存，再后台静默刷新
  static final Map<String, List<Map<String, dynamic>>> _packageCache = {};
  // 内存缓存最近一次网络成功时间（毫秒），用于短 TTL 去重，避免短时间内重复拉整包
  static final Map<String, int> _packageCacheAt = {};
  // 磁盘缓存签名：内容没变化时不重复 jsonEncode + 写盘
  static final Map<String, String> _packageDiskSignature = {};
  // 工序节点名称/排序按修程缓存：避免每次进入都重复请求
  static final Map<String, Map<String, String>> _nodeNameCache = {};
  static final Map<String, Map<String, int>> _nodeSortCache = {};
  static const Duration _packageCacheTtl = Duration(seconds: 15);
  bool _isLoadingPackages = true;
  bool _loadPackagesFailed = false;
  int _packageLoadSeq = 0;
  // 同一页面的作业包加载复用同一个 Future，防止初始化/自动重试/点击刷新并发重复请求
  Future<void>? _packageInflight;
  // 已有网络数据后，磁盘缓存不能再覆盖内存中的新数据
  bool _hasNetworkPackageData = false;

  String get _packageCacheKey =>
      '${widget.locoInfo?['code']}_${Global.profile.permissions?.user.userId}';

  /// 当前机车所属修程编码
  String get _locoProcCode =>
      (widget.locoInfo?['repairProcCode'] ??
              widget.locoInfo?['repair_procode'] ??
              widget.locoInfo?['procCode'])
          ?.toString() ??
      '';

  /// 磁盘缓存路径：按机车+用户隔离，冷启动时先展示缓存再刷新
  Future<String> get _packageDiskCachePath async {
    final dir = await getApplicationDocumentsDirectory();
    final safe = _packageCacheKey.replaceAll(RegExp(r'[^\w]'), '_');
    return '${dir.path}/package_cache_$safe.json';
  }

  /// 冷启动：从磁盘读作业包缓存，命中则立即展示，再由 getWorkPackage 后台刷新
  Future<void> _loadPackageDiskCache() async {
    try {
      final file = File(await _packageDiskCachePath);
      if (!await file.exists()) return;
      final text = await file.readAsString();
      // 缓存文件可能较大，解析放到后台 isolate，避免冷启动卡白屏
      final decoded = text.length > 64 * 1024
          ? await Isolate.run<dynamic>(() => jsonDecode(text))
          : jsonDecode(text);
      if (decoded is List) {
        final list = decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        // 网络数据已先返回时，磁盘缓存不再覆盖
        if (list.isNotEmpty && mounted && !_hasNetworkPackageData) {
          setState(() {
            Global.packageList = list;
            _packageCache[_packageCacheKey] = list;
            _isLoadingPackages = false;
          });
          logger.i('[检修作业-作业包] 命中磁盘缓存 ${list.length} 条，已立即展示');
        }
      }
    } catch (e) {
      logger.w('[检修作业-作业包] 读取磁盘缓存失败: $e');
    }
  }

  /// 列表 UI 真正用到的字段签名，用于判断磁盘缓存是否需要重写
  String _packageListSignature(List<Map<String, dynamic>> list) {
    final buffer = StringBuffer();
    for (final item in list) {
      buffer
        ..write(item['code'] ?? '')
        ..write('|')
        ..write(item['complete'] ?? '')
        ..write('|')
        ..write(item['completeCount'] ?? '')
        ..write('/')
        ..write(item['total'] ?? '')
        ..write('|')
        ..write(item['executorId'] ?? '')
        ..write('|')
        ..write(item['assistantId'] ?? '')
        ..write('|')
        ..write(item['startTime'] ?? '')
        ..write(';');
    }
    return buffer.toString();
  }

  /// 作业包加载成功后写入磁盘缓存，供下次冷启动秒开（后台执行，不阻塞 UI）
  Future<void> _writePackageDiskCache(
      List<Map<String, dynamic>> list) async {
    try {
      final signature = _packageListSignature(list);
      if (_packageDiskSignature[_packageCacheKey] == signature) return;
      // 整个列表可能很大，jsonEncode 放到后台 isolate，避免刷新时卡顿
      final text = await Isolate.run<String>(() => jsonEncode(list));
      await File(await _packageDiskCachePath).writeAsString(text);
      _packageDiskSignature[_packageCacheKey] = signature;
    } catch (e) {
      logger.w('[检修作业-作业包] 写入磁盘缓存失败: $e');
    }
  }

  /// 重试上传时的后端状态验证（_InspectionPackagePageState 版）
  Future<bool> _verifyPendingCompletion(String taskPackageCode, String pointCode) async {
    try {
      final raw = await ProductApi().getTaskCertainPackageRaw(
        queryParametrs: {'packageCode': taskPackageCode, 'pageNum': 1, 'pageSize': 200},
      );
      final rows = ProductApi.parseSelectAllRows(raw);
      final rowList = rows is List ? rows : const [];
      for (final row in rowList.whereType<Map>()) {
        if ((row['code']?.toString() ?? '') == pointCode) {
          final complete = row['complete'];
          final completeTime = row['completeTime']?.toString() ?? '';
          bool done = false;
          final v = complete is int
              ? complete
              : (complete is String ? int.tryParse(complete) : null);
          done = (v != null && (v == 3 || v == 5));
          if (!done && completeTime.isNotEmpty) done = true;
          logger.i('[重试验证] code=$pointCode complete=$complete 通过=$done');
          return done;
        }
      }
      logger.w('[重试验证] code=$pointCode 未找到');
      return false;
    } catch (e) {
      logger.w('[重试验证] 验证异常: $e');
      return false;
    }
  }

// 添加方法用于加载本地待上传数据
  Future<void> _loadPendingUploadData() async {
    try {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      String? pendingDataString = prefs.getString('pending_upload_data');
      if (pendingDataString != null) {
        List<dynamic> pendingDataList = json.decode(pendingDataString);
        List<Map<String, dynamic>> loadedData = pendingDataList
            .map((item) => item as Map<String, dynamic>)
            .toList();

        // 按时间戳排序，保证流程顺序
        loadedData.sort((a, b) {
          int timestampA = a['timestamp'] ?? 0;
          int timestampB = b['timestamp'] ?? 0;
          return timestampA.compareTo(timestampB);
        });

        setState(() {
          pendingUploadData = loadedData;
        });
      }
    } catch (e) {
      logger.e('加载待上传数据失败: $e');
    }
  }

// 添加方法用于清除已上传的数据
  Future<void> _clearUploadedData() async {
    try {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove('pending_upload_data');
      setState(() {
        pendingUploadData = [];
      });
      SmartDialog.showToast('已上传数据已清除');
    } catch (e) {
      logger.e('清除已上传数据失败: $e');
    }
  }

// 添加方法用于上传所有待上传的数据
// 修改上传方法以处理视频，并按时间戳顺序上传（保证流程顺序）
  // silent=true 时不弹 loading 遮罩（自动重试场景用）
  Future<void> _uploadAllPendingData({bool silent = false}) async {
    if (pendingUploadData.isEmpty) {
      if (!silent) SmartDialog.showToast('没有需要上传的数据');
      return;
    }

    setState(() {
      isUploading = true;
    });

    try {
      // 按时间戳排序，保证流程顺序
      List<Map<String, dynamic>> sortedData = List.from(pendingUploadData);
      sortedData.sort((a, b) {
        int timestampA = a['timestamp'] ?? 0;
        int timestampB = b['timestamp'] ?? 0;
        return timestampA.compareTo(timestampB);
      });

      List<Map<String, dynamic>> failedUploads = [];

      for (int i = 0; i < sortedData.length; i++) {
        var data = sortedData[i];

        try {
          if (!silent) {
            SmartDialog.showLoading(
                msg: '正在上传第${i + 1}/${sortedData.length}项数据...');
          }

          // 1. 上传图片和视频
          List<File> imageFiles = [];
          List<File> videoFiles = [];

          // 处理所有媒体文件
          if (data['allMedia'] != null && data['allMedia'] is List) {
            for (var media in data['allMedia']) {
              if (media is Map<String, dynamic>) {
                File file = File(media['path']);
                if (media['type'] == 'video') {
                  videoFiles.add(file);
                } else {
                  imageFiles.add(file);
                }
              }
            }
          }

          // 上传图片/视频：分批并发，失败只重传单个文件
          // 上次已经传成功的媒体（mediaUploaded=true）不重复上传
          final pointPackageCode = data['packageCode']?.toString() ?? '';
          if (data['mediaUploaded'] == true) {
            logger.i('[待上传] 媒体已上传过，跳过重传 code=$pointPackageCode');
          } else {
            final failedMedia = <File>[];
            if (imageFiles.isNotEmpty) {
              failedMedia.addAll(await ProductApi().uploadCertainPackageMedia(
                packageCode: pointPackageCode,
                files: imageFiles,
              ));
            }
            if (videoFiles.isNotEmpty) {
              failedMedia.addAll(await ProductApi().uploadCertainPackageMedia(
                packageCode: pointPackageCode,
                files: videoFiles,
                batchSize: 1,
                concurrency: 2,
              ));
            }
            if (failedMedia.isNotEmpty) {
              // 只保留失败文件，下次重试不再重传已成功的文件
              final failedPaths = failedMedia.map((f) => f.path).toSet();
              final videoPaths = videoFiles.map((f) => f.path).toSet();
              data['allMedia'] = ((data['allMedia'] as List?) ?? const [])
                  .where((m) => m is Map && failedPaths.contains(m['path']))
                  .toList();
              data['photos'] = failedMedia
                  .where((f) => !videoPaths.contains(f.path))
                  .map((f) => f.path)
                  .toList();
              data['videos'] = failedMedia
                  .where((f) => videoPaths.contains(f.path))
                  .map((f) => f.path)
                  .toList();
              throw Exception('${failedMedia.length} 个文件上传失败');
            }
            data['mediaUploaded'] = true;
          }

          // 2. 保存作业项数据
          if (data['taskContentItems'] != null &&
              data['taskContentItems'] is List) {
            List<Map<String, dynamic>> taskContentItems =
                (data['taskContentItems'] as List)
                    .map((item) => item as Map<String, dynamic>)
                    .toList();

            if (taskContentItems.isNotEmpty) {
              var saveResult = await ProductApi()
                  .saveOrUpdateTaskContentItem(taskContentItems);
              if (saveResult == null ||
                  (saveResult is List && saveResult.isEmpty)) {
                throw Exception('作业项数据保存失败');
              }
            }
          }

          // 3. 完成包装
          final pointCode = data['packageCode']?.toString() ?? '';
          List<Map<String, dynamic>> completeParams = [
            {
              'code': pointCode,
              'completeTime': data['completeTime'],
            }
          ];

          int finishResult =
              await ProductApi().finishCertainPackage(completeParams);
          if (finishResult != 200) {
            throw Exception('完成包装失败，返回码: $finishResult');
          }

          // ★后端状态验证：selectAll 确认这条 code 真的标记完成
          final taskPackageCode = data['taskPackageCode']?.toString() ?? '';
          if (taskPackageCode.isNotEmpty && pointCode.isNotEmpty) {
            bool verified = await _verifyPendingCompletion(taskPackageCode, pointCode);
            if (!verified) {
              throw Exception('后端验证失败 code=$pointCode 未查到完成记录');
            }
          }

          if (!silent) SmartDialog.dismiss();
          logger.i('第${i + 1}项数据上传成功并验证: ${data['packageName']}');
        } catch (e) {
          if (!silent) SmartDialog.dismiss();
          logger.e('上传第${i + 1}项数据失败: $e');
          failedUploads.add(data);
        }
      }

      if (failedUploads.isEmpty) {
        // 所有数据上传成功，清除本地存储
        await _clearUploadedData();
        if (!silent) SmartDialog.showToast('所有数据上传完成');
      } else {
        // 部分数据上传失败，保存失败的数据（按时间戳排序）
        failedUploads.sort((a, b) {
          int timestampA = a['timestamp'] ?? 0;
          int timestampB = b['timestamp'] ?? 0;
          return timestampA.compareTo(timestampB);
        });

        SharedPreferences prefs = await SharedPreferences.getInstance();
        String failedDataString = json.encode(failedUploads);
        await prefs.setString('pending_upload_data', failedDataString);

        setState(() {
          pendingUploadData = failedUploads;
        });

        if (!silent) SmartDialog.showToast('部分数据上传失败，已保存失败项');
      }
    } catch (e) {
      if (!silent) SmartDialog.dismiss();
      logger.e('上传数据过程中发生错误: $e');
      if (!silent) SmartDialog.showToast('上传失败，请重试');
    } finally {
      setState(() {
        isUploading = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    // 命中缓存先立即展示，避免每次进入都白屏等待
    final cached = _packageCache[_packageCacheKey];
    final fetchedAt = _packageCacheAt[_packageCacheKey];
    final isFresh = cached != null &&
        cached.isNotEmpty &&
        fetchedAt != null &&
        DateTime.now().millisecondsSinceEpoch - fetchedAt <
            _packageCacheTtl.inMilliseconds;
    if (cached != null && cached.isNotEmpty) {
      Global.packageList = cached;
      _isLoadingPackages = false;
    } else {
      // 没有本机车的缓存时先清空，避免短暂显示上一台机车的数据
      Global.packageList = [];
      // 内存未命中，尝试磁盘缓存（冷启动秒开）：命中后立即展示，再由 getWorkPackage 后台刷新
      _loadPackageDiskCache();
    }
    if (isFresh) {
      // 15 秒内重复进入同一机车：直接复用内存数据，避免再次拉取整个作业包大响应；
      // 工序节点映射是页面实例私有的，这里单独补齐
      unawaited(_ensureMainNodes(_locoProcCode));
    } else {
      getWorkPackage();
    }
    _loadPendingUploadData();
    // 进入作业包页面后，如果本地有待上传的数据，后台静默自动重试上传
    // （不阻塞首屏展示，也不弹 loading，只有 Toast 提示结果）
    Future.microtask(() => _autoRetryPending());
  }

  // 是否正在进行项点作业（InspectionVertexPage 内）。自动重试需避让，
  // 避免与用户正在进行的 finishCertainPackage 竞争同一作业包的 completeCount。
  bool _userWorking = false;

  /// 自动重试本地待上传的数据（静默模式，不弹 loading）
  Future<void> _autoRetryPending() async {
    // 如果用户正在作业（InspectionVertexPage 未返回），跳过自动重试，
    // 等下一次进入作业包页面时再试，避免和当前作业竞争后端 completeCount 写入
    if (_userWorking) {
      logger.i('[作业包] 用户正在作业，跳过自动重试');
      return;
    }
    await _loadPendingUploadData();
    if (pendingUploadData.isEmpty) return;
    logger.i('[作业包] 检测到 ${pendingUploadData.length} 条待上传数据，开始后台重试');
    final before = pendingUploadData.length;
    try {
      // 复用已有的上传逻辑，但静默执行（不弹 loading）
      await _uploadAllPendingData(silent: true);
    } catch (e) {
      logger.w('[作业包] 后台重试上传异常: $e');
    }
    if (!mounted) return;
    final remaining = pendingUploadData.length;
    final successCount = before - remaining;
    if (successCount > 0) {
      // 只在有数据真的传成功时才刷新后端进度，且要等当前帧用户不在作业
      // （_userWorking 此时为 false，用户仍停留在列表页）
      await getWorkPackage(force: true);
      if (!mounted) return;
      SmartDialog.showToast('已自动上传 $successCount 条待上传数据');
    } else {
      // 全部重试失败：不刷新，避免用旧的后端进度覆盖本地可能的新 completeCount
      logger.w('[作业包] 自动重试全部失败，暂不刷新后端进度，等待用户手动刷新');
    }
  }

  /// 加载作业包列表。
  /// [force] 为 true 时忽略短 TTL 缓存（手动刷新、领活/开工后回读）。
  /// 同一页面的并发调用复用同一个请求，避免初始化、自动重试、点击刷新重复拉整包。
  Future<void> getWorkPackage({bool force = false}) async {
    final inflight = _packageInflight;
    if (inflight != null) {
      await inflight;
      if (!force) return;
    }
    final future = _loadPackagesFromServer(force: force);
    _packageInflight = future;
    try {
      await future;
    } finally {
      if (identical(_packageInflight, future)) {
        _packageInflight = null;
      }
    }
  }

  Future<void> _loadPackagesFromServer({required bool force}) async {
    // 短 TTL 内直接复用内存缓存：避免返回列表页、切页时重复下载数 MB 的整包数据
    if (!force) {
      final cached = _packageCache[_packageCacheKey];
      final fetchedAt = _packageCacheAt[_packageCacheKey];
      final fresh = cached != null &&
          cached.isNotEmpty &&
          fetchedAt != null &&
          DateTime.now().millisecondsSinceEpoch - fetchedAt <
              _packageCacheTtl.inMilliseconds;
      if (fresh) {
        if (mounted) {
          setState(() {
            Global.packageList = cached;
            _isLoadingPackages = false;
            _loadPackagesFailed = false;
          });
        }
        unawaited(_ensureMainNodes(_locoProcCode));
        logger.i('[检修作业-作业包] 命中会话缓存，跳过重复请求');
        return;
      }
    }

    // 请求序号：慢的旧请求返回时不再覆盖新数据，避免出现作业包“变少”
    final seq = ++_packageLoadSeq;
    Map<String, dynamic> params = {
      'trainEntryCode': widget.locoInfo?['code'],
      'userId': Global.profile.permissions?.user.userId
    };
    // 工序节点与作业包互不依赖：并行请求，缩短首屏等待
    final nodeFuture = _ensureMainNodes(_locoProcCode);
    final sw = Stopwatch()..start();
    try {
      final r = await ProductApi().getPersonalWorkPackage(queryParametrs: params);
      // 接口异常时可能返回非 List（错误对象），这里统一兜底，避免页面一直空着
      final list = (r is List)
          ? r
              .map((item) => item is Map<String, dynamic>
                  ? item
                  : Map<String, dynamic>.from(item as Map))
              .toList()
          : <Map<String, dynamic>>[];
      final itemNodeNames = <String, String>{};
      for (final item in list) {
        final code = (item['repairMainNodeCode'] ?? '').toString();
        final name = (item['repairMainNodeName'] ?? '').toString();
        if (code.isNotEmpty && name.isNotEmpty) {
          itemNodeNames[code] = name;
        }
      }
      if (!mounted || seq != _packageLoadSeq) return;
      setState(() {
        Global.packageList = list;
        _nodeNameMap.addAll(itemNodeNames);
        _isLoadingPackages = false;
        _loadPackagesFailed = false;
      });
      _hasNetworkPackageData = true;
      if (list.isNotEmpty) {
        _packageCache[_packageCacheKey] = list;
        _packageCacheAt[_packageCacheKey] =
            DateTime.now().millisecondsSinceEpoch;
        // 后台写磁盘缓存，供下次冷启动秒开
        unawaited(_writePackageDiskCache(list));
      }
      sw.stop();
      logger.i('[检修作业-作业包] 请求耗时=${sw.elapsedMilliseconds}ms '
          '作业包=${list.length} 修程=$_locoProcCode');
    } catch (e) {
      logger.e('[检修作业-作业包] 加载作业包失败: $e');
      if (!mounted || seq != _packageLoadSeq) return;
      setState(() {
        _isLoadingPackages = false;
        _loadPackagesFailed = Global.packageList.isEmpty;
      });
    }
    await nodeFuture;
  }

  /// 工序节点名称/排序：命中缓存则直接使用，否则按修程加载一次并缓存
  Future<void> _ensureMainNodes(String procCode) async {
    final cachedNames = _nodeNameCache[procCode];
    if (cachedNames != null && cachedNames.isNotEmpty) {
      _nodeNameMap.addAll(cachedNames);
      final cachedSort = _nodeSortCache[procCode];
      if (cachedSort != null) _nodeSortMap.addAll(cachedSort);
      if (mounted) setState(() {});
      return;
    }
    await _loadMainNodes(procCode);
    _nodeNameCache[procCode] = Map<String, String>.from(_nodeNameMap);
    _nodeSortCache[procCode] = Map<String, int>.from(_nodeSortMap);
    if (mounted) setState(() {});
  }

  /// 加载工序节点列表，构建 code → name / sort 映射
  Future<void> _loadMainNodes(String repairProcCode) async {
    try {
      await _fetchMainNodes(repairProcCode);
      // 修程过滤后仍有节点没有中文名 → 再查一次全量，保证分组标题始终是中文名称
      final missing = <String>{};
      for (final item in Global.packageList) {
        final code = (item['repairMainNodeCode'] ?? '').toString();
        if (code.isEmpty) continue;
        if ((_nodeNameMap[code] ?? '').trim().isEmpty) missing.add(code);
      }
      if (missing.isNotEmpty) {
        logger.w('[检修作业-作业包] 缺少节点名称 $missing，改查全量工序节点');
        await _fetchMainNodes('');
      }
      logger.i('[检修作业-作业包] 工序节点=${_nodeNameMap.length} 个: $_nodeNameMap');
    } catch (e) {
      logger.e('[检修作业-作业包] 加载工序节点失败: $e');
    }
  }

  Future<void> _fetchMainNodes(String repairProcCode) async {
    final query = <String, dynamic>{'pageNum': 0, 'pageSize': 0};
    if (repairProcCode.isNotEmpty) query['repairProcCode'] = repairProcCode;
    final r = await ProductApi().getRepairMainNodeAll(queryParametrs: query);
    if (!mounted) return;
    setState(() {
      final rows = r.rows ?? const [];
      for (int i = 0; i < rows.length; i++) {
        final code = rows[i].code?.toString() ?? '';
        if (code.isEmpty) continue;
        _nodeSortMap[code] = rows[i].sort ?? i;
        final name = rows[i].name?.toString() ?? '';
        // 已有名称（来自作业包数据）时不覆盖
        if (name.isNotEmpty && !_nodeNameMap.containsKey(code)) {
          _nodeNameMap[code] = name;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // final timeFormat = DateFormat('yyyy-MM-dd HH:mm:ss'); // 时间格式化
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context, true);
            } else {
              // 如果无法pop，尝试使用maybePop或者给出提示
              Navigator.maybePop(context);
            }
          },
        ),
        title: const Text('检修作业-作业包'),
        backgroundColor: Colors.white,
        elevation: 1,
        actions: [
          // 手动刷新：作业包数量异常或未加载全时可直接重拉
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              setState(() {
                _isLoadingPackages = Global.packageList.isEmpty;
                _loadPackagesFailed = false;
              });
              getWorkPackage(force: true);
            },
          ),
        ],
      ),
      body: _buildLazyBody(),
    );
  }

  /// 懒加载渲染：作业包较多时只构建可视区域内的卡片，
  /// 避免整页一次性构建几十上百个卡片导致卡顿或灰屏
  Widget _buildLazyBody() {
    final rows = <Widget Function()>[
      // 1. 机车基本信息
      () => _buildTrainInfo(),
      () => const SizedBox(height: 16),
      // 2. 作业包按工序节点分组展示（可折叠）
      ..._buildPackageContent(),
    ];
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(16.0),
          sliver: SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, index) => rows[index](),
          ),
        ),
      ],
    );
  }

  /// 构建机车基本信息区域
  Widget _buildTrainInfo() {
    return LocoInfoCard(locoInfo: widget.locoInfo);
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

  /// 当前机车所属工序节点编码（locoInfo 未带编码时用名称兜底）
  String get _currentNodeCode {
    final code = (widget.locoInfo?['repairMainNodeCode'] ?? '').toString();
    if (code.isNotEmpty) return code;
    final name = (widget.locoInfo?['repairMainNodeName'] ?? '').toString();
    if (name.isEmpty) return '';
    for (final entry in _nodeNameMap.entries) {
      if (entry.value == name) return entry.key;
    }
    return '';
  }

  bool _isCurrentNode(String nodeCode) {
    final current = _currentNodeCode;
    if (current.isNotEmpty) return nodeCode == current;
    // 编码对不上时按名称匹配
    final name = (widget.locoInfo?['repairMainNodeName'] ?? '').toString();
    return name.isNotEmpty && (_nodeNameMap[nodeCode] ?? '') == name;
  }

  /// 作业包内容：加载中/加载失败给出明确反馈，避免白屏
  List<Widget Function()> _buildPackageContent() {
    if (Global.packageList.isEmpty && _isLoadingPackages) {
      return [
        () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Column(
                  children: [
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                    SizedBox(height: 12),
                    Text('正在加载作业包...', style: TextStyle(color: Colors.grey)),
                  ],
                ),
              ),
            ),
      ];
    }
    if (Global.packageList.isEmpty && _loadPackagesFailed) {
      return [
        () => Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Column(
                children: [
                  const Text('作业包加载失败，请检查网络后重试',
                      style: TextStyle(color: Color(0xFF6B7280))),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _isLoadingPackages = true;
                        _loadPackagesFailed = false;
                      });
                      getWorkPackage();
                    },
                    child: const Text('重新加载'),
                  ),
                ],
              ),
            ),
      ];
    }
    return _buildGroupedPackageList();
  }

  /// 按工序节点（repairMainNodeCode）分组，当前节点置顶，其余按节点 sort 排序
  List<Widget Function()> _buildGroupedPackageList() {
    final Map<String, List<MapEntry<int, Map<String, dynamic>>>> grouped = {};
    for (int i = 0; i < Global.packageList.length; i++) {
      final item = Global.packageList[i];
      final key = (item['repairMainNodeCode'] ?? '').toString();
      grouped.putIfAbsent(key, () => []).add(MapEntry(i, item));
    }

    final keys = grouped.keys.toList()
      ..sort((a, b) {
        final ca = _isCurrentNode(a);
        final cb = _isCurrentNode(b);
        if (ca != cb) return ca ? -1 : 1;
        final sa = _nodeSortMap[a] ?? 9999;
        final sb = _nodeSortMap[b] ?? 9999;
        if (sa != sb) return sa.compareTo(sb);
        return (_nodeNameMap[a] ?? '').compareTo(_nodeNameMap[b] ?? '');
      });

    final rows = <Widget Function()>[
      () => _buildGroupToolbar(Global.packageList.length, keys),
    ];
    for (final key in keys) {
      final entries = grouped[key]!;
      final isCurrent = _isCurrentNode(key);
      // 默认全部展开，避免只看到当前节点分组以为作业包“变少”
      final expanded = _nodeExpandedOverride[key] ?? true;
      rows.add(() => _buildGroupHeader(
            key,
            entries.length,
            expanded: expanded,
            isCurrent: isCurrent,
          ));
      if (expanded) {
        for (final entry in entries) {
          // 保留原下标，供项点页回写 Global.packageList
          rows.add(() => _buildTaskItem(entry.value, entry.key));
        }
      }
    }
    return rows;
  }

  /// 分组工具条：显示总数并提供全部展开/收起
  Widget _buildGroupToolbar(int total, List<String> keys) {
    final smallStyle =
        TextStyle(fontSize: 12, color: Colors.grey.shade600);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Text('共 $total 个作业包 · ${keys.length} 个工序节点',
              style: smallStyle),
          const Spacer(),
          GestureDetector(
            onTap: () => _setAllGroupsExpanded(true, keys),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text('展开全部',
                  style: smallStyle.copyWith(color: const Color(0xFF2563EB))),
            ),
          ),
          GestureDetector(
            onTap: () => _setAllGroupsExpanded(false, keys),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text('收起全部',
                  style: smallStyle.copyWith(color: const Color(0xFF2563EB))),
            ),
          ),
        ],
      ),
    );
  }

  void _setAllGroupsExpanded(bool expanded, List<String> keys) {
    setState(() {
      for (final key in keys) {
        _nodeExpandedOverride[key] = expanded;
      }
    });
  }

  /// 工序节点分组标题（下拉/收起）
  Widget _buildGroupHeader(
    String nodeCode,
    int count, {
    required bool expanded,
    required bool isCurrent,
  }) {
    final name = (_nodeNameMap[nodeCode] ?? '').trim();
    // 始终展示中文名称：映射缺失时用当前机车自带的节点名称兜底，绝不展示编码
    final currentName =
        (widget.locoInfo?['repairMainNodeName'] ?? '').toString().trim();
    final displayName = name.isNotEmpty
        ? name
        : (_isCurrentNode(nodeCode) && currentName.isNotEmpty
            ? currentName
            : '');
    final title = displayName.isNotEmpty
        ? displayName
        : (nodeCode.isEmpty ? '未分组作业包' : '未知工序节点');
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() {
          _nodeExpandedOverride[nodeCode] = !expanded;
        });
      },
      child: Container(
        margin: const EdgeInsets.only(top: 12, bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isCurrent ? const Color(0xFFDBEAFE) : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isCurrent
                ? const Color(0xFF3B82F6).withOpacity(0.5)
                : Colors.grey.shade300,
          ),
        ),
        child: Row(
          children: [
            Icon(Icons.account_tree_rounded,
                size: 18,
                color: isCurrent
                    ? const Color(0xFF1E40AF)
                    : Colors.grey.shade600),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                isCurrent ? '$title（当前） ($count)' : '$title ($count)',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: isCurrent
                      ? const Color(0xFF1E40AF)
                      : Colors.grey.shade800,
                ),
              ),
            ),
            Icon(
              expanded ? Icons.expand_less : Icons.expand_more,
              size: 20,
              color: isCurrent
                  ? const Color(0xFF1E40AF)
                  : Colors.grey.shade600,
            ),
          ],
        ),
      ),
    );
  }

  /// 开工接口只传必要字段：剔除作业包内嵌的作业项/作业内容/数据项等大集合
  Map<String, dynamic> _buildStartWorkPayload(Map<String, dynamic> task) {
    final payload = <String, dynamic>{};
    final removed = <String>[];
    task.forEach((key, value) {
      if (value is List || value is Map) {
        removed.add(key);
        return;
      }
      payload[key] = value;
    });
    logger.i('[开工] 精简入参=${jsonEncode(payload)} 已剔除=$removed');
    return payload;
  }

  /// 兼容后端返回字符串/数字/null 的数值字段
  int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  String _currentUserId() =>
      (Global.profile.permissions?.user.userId ?? '').toString();

  bool _isMeId(dynamic id) {
    final uid = _currentUserId();
    return uid.isNotEmpty && id != null && id.toString() == uid;
  }

  /// 逗号/全角逗号/顿号/空格分隔的候选人串是否包含当前人
  bool _containsUser(dynamic raw) {
    final text = (raw ?? '').toString();
    final uid = _currentUserId();
    if (text.trim().isEmpty || uid.isEmpty) return false;
    return text
        .split(RegExp(r'[,，、;；\s]+'))
        .where((e) => e.trim().isNotEmpty)
        .any((e) => e.trim() == uid);
  }

  /// 实际施修人 id：后端开工时原子写入（第一个开工的人），可能为 int/String
  String _actualExecutorId(Map<String, dynamic> task) =>
      (task['actualExecutorId'] ?? '').toString().trim();

  String _actualExecutorName(Map<String, dynamic> task) =>
      (task['actualExecutorName'] ?? '').toString().trim();

  bool _hasActualExecutor(Map<String, dynamic> task) =>
      _actualExecutorId(task).isNotEmpty;

  bool _actualExecutorIsMe(Map<String, dynamic> task) {
    final id = _actualExecutorId(task);
    return id.isNotEmpty && _isMeId(id);
  }

  /// 作业包是否已进入作业流程：开工时间/状态、已做过的项数/进度、
  /// 已被实际施修人认领，以及本次会话点过开工或进过分包页，都视为不可再取消领活。
  bool _packageStarted(Map<String, dynamic> task) {
    final startTime = (task['startTime'] ?? '').toString().trim();
    final complete = (task['complete'] ?? '').toString().trim();
    final code = (task['code'] ?? '').toString();
    final hasStart = startTime.isNotEmpty && startTime != 'null';
    final progress = task['progress'];
    final progressValue = progress is num
        ? progress.toDouble()
        : double.tryParse(progress?.toString() ?? '') ?? 0;
    final hasWorkRecord =
        _toInt(task['completeCount']) > 0 || progressValue > 0;
    final locked = code.isNotEmpty &&
        Global.packageClaimLockedCodes.contains(code);
    return _hasActualExecutor(task) ||
        hasStart ||
        complete == '5' ||
        hasWorkRecord ||
        locked;
  }

  /// 是否为主修候选人
  bool _isMainCandidate(Map<String, dynamic> task) =>
      _containsUser(task['repairPersonnel']);

  /// 是否为辅修候选人
  bool _isAssistantCandidate(Map<String, dynamic> task) =>
      _containsUser(task['assistant']);

  /// 主修不可领的原因，null 表示可领
  String? _mainClaimBlockedReason(Map<String, dynamic> task) {
    if (_packageStarted(task)) return '已开工或已进入作业，不能再领活';
    if ((task['executorId'] ?? '').toString().trim().isNotEmpty) {
      return '主修已被${task['executorName'] ?? '他人'}领取';
    }
    if (_isMeId(task['assistantId'])) return '你已领取辅修，不能再领主修';
    if (!_isMainCandidate(task)) return '你不是主修候选人';
    return null;
  }

  /// 辅修不可领的原因，null 表示可领
  String? _assistantClaimBlockedReason(Map<String, dynamic> task) {
    if (_packageStarted(task)) return '已开工或已进入作业，不能再领活';
    if ((task['assistantId'] ?? '').toString().trim().isNotEmpty) {
      return '辅修已被${task['assistantName'] ?? '他人'}领取';
    }
    if (_isMeId(task['executorId'])) return '你已领取主修，不能再领辅修';
    if (!_isAssistantCandidate(task)) return '你不是辅修候选人';
    return null;
  }

  /// 当前人是否已领取该作业包（主修或辅修）
  bool _claimedByMe(Map<String, dynamic> task) =>
      _isMeId(task['executorId']) || _isMeId(task['assistantId']);

  bool _claiming = false;
  bool _startingPackage = false;

  /// 直接写入主修/辅修字段并重建卡片，按钮文案与人员信息立即变化
  void _setClaimFields(Map<String, dynamic> task, bool main, dynamic id,
      dynamic name) {
    if (main) {
      task['executorId'] = id;
      task['executorName'] = name;
    } else {
      task['assistantId'] = id;
      task['assistantName'] = name;
    }
    if (mounted) setState(() {});
  }

  /// 领活/取消成功后先本地更新按钮状态，避免等待整包接口回读才变化；
  /// 真正的后端数据随后在后台刷新校正。
  void _applyClaimLocally(Map<String, dynamic> task,
      {required bool main, required bool claimed}) {
    final user = Global.profile.permissions?.user;
    final name = (user?.nickName ?? user?.userName ?? '').toString();
    _setClaimFields(task, main, claimed ? user?.userId : null,
        claimed ? name : null);
  }

  Future<void> _claimPackage(Map<String, dynamic> task,
      {required bool main}) async {
    final code = (task['code'] ?? '').toString();
    if (code.isEmpty || _claiming) return;
    _claiming = true;
    // 先乐观更新：点击后立即显示“取消主修/取消辅修”，不等接口返回
    final prevId = main ? task['executorId'] : task['assistantId'];
    final prevName = main ? task['executorName'] : task['assistantName'];
    _applyClaimLocally(task, main: main, claimed: true);

    final result = main
        ? await ProductApi().beMainRepair([code])
        : await ProductApi().beAssistantRepair([code]);
    _claiming = false;
    if (!mounted) return;
    final text = result.toastText;
    final success = result.ok && text.contains('成功');
    SmartDialog.showToast(text);
    if (!success) {
      // 已被他人领取等失败场景：回滚乐观状态，再由后台刷新校正
      _setClaimFields(task, main, prevId, prevName);
    }
    // 后台回读真实状态，不阻塞当前页面
    unawaited(getWorkPackage(force: true));
  }

  /// 取消领活：已开工的作业包禁止操作
  Future<void> _cancelPackage(Map<String, dynamic> task,
      {required bool main}) async {
    if (_packageStarted(task)) {
      SmartDialog.showToast('已开工，不能取消领取');
      return;
    }
    final code = (task['code'] ?? '').toString();
    if (code.isEmpty || _claiming) return;
    _claiming = true;
    final prevId = main ? task['executorId'] : task['assistantId'];
    final prevName = main ? task['executorName'] : task['assistantName'];
    _applyClaimLocally(task, main: main, claimed: false);

    final result = main
        ? await ProductApi().cancelMainRepair([code])
        : await ProductApi().cancelAssistantRepair([code]);
    _claiming = false;
    if (!mounted) return;
    final text = result.toastText;
    final success = result.ok && text.contains('成功');
    SmartDialog.showToast(text);
    if (!success) {
      _setClaimFields(task, main, prevId, prevName);
    }
    unawaited(getWorkPackage(force: true));
  }

  /// 统一领活入口：弹层内选择领取主修/辅修；不可领取的角色置灰并写明原因。
  /// 即使两个角色都不可领，也允许打开弹层查看具体原因。
  Future<void> _showClaimPicker(Map<String, dynamic> task) async {
    final mainReason = _mainClaimBlockedReason(task);
    final assistReason = _assistantClaimBlockedReason(task);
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
      await _claimPackage(task, main: true);
    } else if (choice == 'assist') {
      await _claimPackage(task, main: false);
    }
  }

  /// 弹层内单个领取选项：subtitle 为 null 表示可领取，否则置灰并展示原因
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

  /// 从 startWork 返回数组里找到指定 code 的那一条（后端逐包带 actualIsSelf）
  Map<String, dynamic>? _findStartResult(dynamic data, String code) {
    if (data is List) {
      for (final item in data) {
        if (item is Map && (item['code'] ?? '').toString() == code) {
          return Map<String, dynamic>.from(item);
        }
      }
      // 单包开工时数组只有一条，兜底取第一条
      if (data.isNotEmpty && data.first is Map) {
        return Map<String, dynamic>.from(data.first as Map);
      }
    }
    return null;
  }

  /// 进入作业页（整包→项点页；分包→分包页），用于「继续作业」
  Future<void> _openContinueWork(
      Map<String, dynamic> task, int completeCount, int? index) async {
    setState(() {
      _userWorking = true;
    });
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => _isWholePackage(task)
            ? InspectionVertexPage(
                locoInfo: widget.locoInfo,
                packageInfo: task,
                count: completeCount,
                index: index,
              )
            : PackagePartInfo(
                locoInfo: widget.locoInfo,
                taskInstructContentList: task['taskCertainPackageList'] != null
                    ? (task['taskCertainPackageList'] as List<dynamic>)
                        .map((item) => item is Map<String, dynamic>
                            ? item
                            : Map<String, dynamic>.from(item as Map))
                        .toList()
                    : <Map<String, dynamic>>[],
                parentPackage: task,
              ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _userWorking = false;
    });
    getWorkPackage();
    _loadPendingUploadData();
  }

  /// 以只读方式查看作业（他人已开工时），不渲染提交按钮
  Future<void> _viewPackageReadOnly(
      Map<String, dynamic> task, int? index) async {
    if (_isWholePackage(task)) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => InspectionVertexPage(
            locoInfo: widget.locoInfo,
            packageInfo: task,
            count: 0,
            index: index,
            readOnly: true,
          ),
        ),
      );
    } else {
      final taskList = task['taskCertainPackageList'] != null
          ? (task['taskCertainPackageList'] as List<dynamic>)
              .map((item) => item is Map<String, dynamic>
                  ? item
                  : Map<String, dynamic>.from(item as Map))
              .toList()
          : <Map<String, dynamic>>[];
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => PackagePartInfo(
            locoInfo: widget.locoInfo,
            taskInstructContentList: taskList,
            parentPackage: task,
          ),
        ),
      );
    }
    if (!mounted) return;
    getWorkPackage();
  }

  /// 整包开工：领活是硬前置；按返回数组逐包判定 actualIsSelf，
  /// 本人→继续作业；他人→静默切查看（readOnly），不弹错。
  Future<void> _startWholePackage(Map<String, dynamic> task) async {
    if (!_claimedByMe(task)) {
      SmartDialog.showToast('请先领取作业包后再开工');
      return;
    }
    // 点过开工后就不再允许取消领活（即使接口失败，也不回退领取状态）
    final taskCode = (task['code'] ?? '').toString();
    if (taskCode.isNotEmpty) Global.packageClaimLockedCodes.add(taskCode);
    if (mounted) setState(() {});
    if (_startingPackage) return;
    _startingPackage = true;
    final result = await ProductApi().startWork([_buildStartWorkPayload(task)]);
    _startingPackage = false;
    if (!mounted) return;
    if (!result.ok) {
      SmartDialog.showToast(result.toastText);
      // 失败也回读：并发下别人先开工，提示后刷新列表让卡片切到「查看」
      getWorkPackage();
      return;
    }
    // 后端返回数组：逐包带 actualIsSelf / actualExecutorId / startTime
    final mine = _findStartResult(result.data, taskCode);
    // 数组缺失（旧后端）时按 legacy 视为本人开工
    final actualIsSelf = mine == null || mine['actualIsSelf'] == true;
    final respActualId = (mine?['actualExecutorId'] ?? '').toString();
    final respActualName = (mine?['actualExecutorName'] ?? '').toString();
    final respStartTime = (mine?['startTime'] ?? '').toString();
    if (respActualId.isNotEmpty) {
      task['actualExecutorId'] = respActualId;
      task['actualExecutorName'] = respActualName;
    }
    if (respStartTime.isNotEmpty && respStartTime != 'null') {
      task['startTime'] = respStartTime;
    } else {
      task['startTime'] ??=
          DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
    }
    setState(() {
      _userWorking = true;
    });
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => InspectionVertexPage(
          locoInfo: widget.locoInfo,
          packageInfo: task,
          count: 0,
          index: Global.packageList.indexOf(task),
          readOnly: !actualIsSelf,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _userWorking = false;
    });
    getWorkPackage();
    _loadPendingUploadData();
  }

  /// 分包入口：不做包级开工，只校验领活并进入逐项开工页
  Future<void> _openSubPackage(Map<String, dynamic> task) async {
    if (!_claimedByMe(task)) {
      SmartDialog.showToast('请先领取作业包后再开工');
      return;
    }
    final taskList = task['taskCertainPackageList'] != null
        ? (task['taskCertainPackageList'] as List<dynamic>)
            .map((item) => item is Map<String, dynamic>
                ? item
                : Map<String, dynamic>.from(item as Map))
            .toList()
        : <Map<String, dynamic>>[];
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PackagePartInfo(
          locoInfo: widget.locoInfo,
          taskInstructContentList: taskList,
          parentPackage: task,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {});
    getWorkPackage();
  }

  /// 整包标识：接口 wholePackage=true 为整包，false 为分包
  bool _isWholePackage(Map<String, dynamic> task) =>
      task['wholePackage'] == true;

  /// 作业包类型角标：整包/分包一眼可辨
  Widget _packageTypeBadge(bool wholePackage) {
    final color =
        wholePackage ? const Color(0xFF2563EB) : const Color(0xFFF59E0B);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withOpacity(0.45)),
      ),
      child: Text(
        wholePackage ? '整包' : '分包',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  /// 作业包状态文案（1 已完成 / 2 异常 / 3 已放行 / 4 待检）
  String _packageStatusText(String complete) {
    switch (complete) {
      case '1':
        return '已完成';
      case '2':
        return '异常';
      case '3':
        return '已放行';
      case '4':
        return '待检';
      default:
        return '';
    }
  }

  /// 作业包卡片右侧紧凑按钮
  Widget _packageActionButton(String text, VoidCallback onPressed,
      {Color backgroundColor = Colors.green}) {
    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: backgroundColor,
        foregroundColor: Colors.white,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildTaskItem(Map<String, dynamic> task, [int? index]) {
    final total = _toInt(task['total']);
    final completeCount = _toInt(task['completeCount']);
    final progress =
        total > 0 ? (completeCount / total).clamp(0.0, 1.0).toDouble() : 0.0;

    // 开工判断：startTime/complete=5/已做过项点/点过开工或进过分包，均视为已开工
    final startTime = task['startTime']?.toString().trim() ?? '';
    final hasStartTime = startTime.isNotEmpty && startTime != 'null';
    final hasStarted = _packageStarted(task);
    final meMain = _isMeId(task['executorId']);
    final meAssist = _isMeId(task['assistantId']);
    final claimedByMe = meMain || meAssist;
    final isMainCandidate = _isMainCandidate(task);
    final isAssistCandidate = _isAssistantCandidate(task);
    final isCandidate = isMainCandidate || isAssistCandidate;
    final otherMainName = !_isMeId(task['executorId']) &&
            (task['executorId'] ?? '').toString().trim().isNotEmpty
        ? (task['executorName'] ?? '他人').toString()
        : '';
    final notFinished = total == 0 || completeCount < total;
    final packageCompleteValue = (task['complete'] ?? '').toString().trim();
    // 已完成/异常/放行/待检状态不再给开工入口
    final blockedStatus =
        const ['1', '2', '3', '4'].contains(packageCompleteValue);
    final packageStatusText = _packageStatusText(packageCompleteValue);

    // 实际施修人（后端原子写入）：优先级高于 startTime/complete，
    // 决定按钮走「继续作业 / 查看 / 开工」哪一态
    final actualId = _actualExecutorId(task);
    final hasActual = actualId.isNotEmpty;
    final actualIsMe = hasActual && _isMeId(actualId);
    final actualOtherName =
        hasActual && !actualIsMe ? _actualExecutorName(task) : '';

    // —— 主修 / 辅修 显示逻辑 ——
    // 有 actualExecutor 时：谁是实际施修人，谁就站在「主修 XXX」那一行；
    // 另一个领取人自动降级站在「辅修 XXX」那一行。
    // 没有 actualExecutor 时：按原始 executorId/assistantId 原样渲染。
    // 后端答复明确：executorId/assistantId 不改库，只新增 actualExecutorId，
    // 所以前端必须自己做这层「实际施修人 = 主修」的视图对调。
    String mainLineName;   // 显示在「主修 XXX」行的名字
    String assistLineName; // 显示在「辅修 XXX」行的名字
    if (hasActual) {
      final origExecutorName = task['executorName']?.toString().trim() ?? '';
      final origAssistantName = task['assistantName']?.toString().trim() ?? '';
      final origExecutorId = (task['executorId'] ?? '').toString();
      final origAssistantId = (task['assistantId'] ?? '').toString();
      // actualExecutorId 等于原始辅修 assistantId → 辅修站主修位、原主修降为辅修位
      if (origAssistantId.isNotEmpty && actualId == origAssistantId) {
        mainLineName = origAssistantName;
        assistLineName = origExecutorName;
      } else if (origExecutorId.isNotEmpty && actualId == origExecutorId) {
        // 主修实际开工：保持原位
        mainLineName = origExecutorName;
        assistLineName = origAssistantName;
      } else {
        // actualExecutor 不属于任何一个领取人（边界：管理员派工后直接开工）
        mainLineName = actualOtherName.isNotEmpty ? actualOtherName : '';
        assistLineName = origExecutorName;
      }
    } else {
      mainLineName = task['executorName']?.toString().trim() ?? '';
      assistLineName = task['assistantName']?.toString().trim() ?? '';
    }

    final hasExecutor = mainLineName.isNotEmpty;
    final hasAssistant = assistLineName.isNotEmpty;
    final anyWorker = hasExecutor || hasAssistant || hasStartTime;
    final ends = formatEndsSuffix(task['ends']);
    final packageName = '${task['name'] ?? ''}$ends';
    // 整包/分包角标置于卡片左上角，不占用标题行宽度
    final hasPackageType = task['wholePackage'] is bool;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey[300]!),
      ),
      child: Stack(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(12, hasPackageType ? 30 : 12, 12, 12),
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
                      Text(
                        "${index != null ? '${index + 1}. ' : ''}$packageName $completeCount/$total",
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),

                      // 作业者信息：分行展示，每行独立 ellipsis 防溢出
                      if (anyWorker) ...[
                        if (hasExecutor)
                          Text(
                            '主修 $mainLineName',
                            style: const TextStyle(fontSize: 12, color: Colors.blueAccent),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        if (hasExecutor && hasAssistant) const SizedBox(height: 2),
                        if (hasAssistant)
                          Text(
                            '辅修 $assistLineName',
                            style: const TextStyle(fontSize: 12, color: Colors.blueAccent),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        if ((hasExecutor || hasAssistant) && hasStartTime) const SizedBox(height: 2),
                        if (hasStartTime)
                          Text(
                            '开工 $startTime',
                            style: const TextStyle(fontSize: 12, color: Colors.grey),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        const SizedBox(height: 4),
                      ],

                      // 进度条
                      LinearProgressIndicator(
                        value: progress,
                        backgroundColor: Colors.grey[200],
                        color: Colors.blue,
                        minHeight: 8,
                      ),
                      // 已完成：标识与查看按钮放在进度条下一行
                      if (completeCount == total && total > 0) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.green.withOpacity(0.12),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: Colors.green),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.check_circle,
                                      size: 14, color: Colors.green),
                                  SizedBox(width: 4),
                                  Text(
                                    '已完成',
                                    style: TextStyle(
                                      color: Colors.green,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              height: 30,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: () async {
                                  // 不要拼接整个 task：单包可能内嵌上百项点，字符串化会明显卡顿
                                  final pointCount = task['taskCertainPackageList'] is List
                                      ? (task['taskCertainPackageList'] as List).length
                                      : 0;
                                  logger.i(
                                      '[检修作业-作业包] 点击查看: 机车=${widget.locoInfo?['typeName']} ${widget.locoInfo?['trainNum']} 入段码=${widget.locoInfo?['code']} 作业包=${task['code']} ${task['name']} 项点=$pointCount');
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => InspectionVertexPage(
                                        locoInfo: widget.locoInfo,
                                        packageInfo: task,
                                        count: 0,
                                        index: index,
                                        readOnly: true,
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.visibility, size: 16),
                                label: const Text('查看',
                                    style: TextStyle(fontSize: 13)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // —— 实际施修人分流（优先级最高，后端原子写入保证唯一）——
                    // 我是实际施修人 → 继续作业
                    if (hasActual && actualIsMe && notFinished)
                      _packageActionButton('继续作业',
                          () => _openContinueWork(task, completeCount, index)),
                    // 他人是实际施修人 → 仅查看（readOnly），不弹错、不开工、不领活
                    if (hasActual && !actualIsMe && notFinished) ...[
                      if (actualOtherName.isNotEmpty)
                        SizedBox(
                          width: 92,
                          child: Text(
                            '由$actualOtherName施修',
                            textAlign: TextAlign.right,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11,
                                color: Colors.grey,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                      const SizedBox(height: 6),
                      _packageActionButton(
                          '查看', () => _viewPackageReadOnly(task, index),
                          backgroundColor: Colors.grey),
                    ],
                    // —— 无人实际开工：领活 / 取消 / 开工 原逻辑 ——
                    if (!hasActual) ...[
                      // 已领活且尚未进入作业流程：显示取消入口；
                      // 一旦开工/做过项点/进过分包，取消入口直接隐藏（不是置灰）
                      if (claimedByMe && !hasStarted && !blockedStatus) ...[
                        if (meMain)
                          _packageActionButton('取消主修',
                              () => _cancelPackage(task, main: true),
                              backgroundColor: Colors.grey),
                        if (meMain && meAssist) const SizedBox(height: 6),
                        if (meAssist)
                          _packageActionButton('取消辅修',
                              () => _cancelPackage(task, main: false),
                              backgroundColor: Colors.grey),
                      ]
                      // 候选人未领活：统一「领活」按钮，弹层内选主修/辅修；
                      // 两个角色都不可领时也允许点开查看原因
                      else if (isCandidate && !hasStarted && !blockedStatus)
                        _packageActionButton(
                            '领活', () => _showClaimPicker(task),
                            backgroundColor: const Color(0xFF2563EB))
                      // 非候选人：只显示领取状态文字
                      else if (!claimedByMe &&
                          !isCandidate &&
                          !blockedStatus)
                        SizedBox(
                          width: 88,
                          child: Text(
                            otherMainName.isNotEmpty
                                ? '已被$otherMainName领取'
                                : '未领取',
                            textAlign: TextAlign.right,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.grey),
                          ),
                        ),
                      // 已领活未开工：整包显示开工，分包进入逐项开工
                      if (!hasStarted &&
                          claimedByMe &&
                          notFinished &&
                          !blockedStatus) ...[
                        if (_isWholePackage(task))
                          _packageActionButton(
                              '开工', () => _startWholePackage(task))
                        else
                          _packageActionButton(
                              '分包', () => _openSubPackage(task)),
                      ],
                      // 历史已开工但 actualExecutor 尚未回填：按 startTime 兜底继续作业
                      if (hasStarted && notFinished)
                        _packageActionButton('继续作业',
                            () => _openContinueWork(task, completeCount, index)),
                    ],
                    // 已完成/异常/放行/待检：只读状态标识
                    if (blockedStatus && packageStatusText.isNotEmpty)
                      Text(
                        packageStatusText,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: packageCompleteValue == '2'
                              ? const Color(0xFFEF4444)
                              : packageCompleteValue == '4'
                                  ? const Color(0xFFF59E0B)
                                  : const Color(0xFF10B981),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
              ],
            ),
          ),
          if (hasPackageType)
            Positioned(
              left: 10,
              top: 8,
              child: _packageTypeBadge(task['wholePackage'] as bool),
            ),
        ],
      ),
    );
  }
}

/// 项点状态缓存条目：同一作业包短时间内复用，避免重复 selectAll
class _PointStatusCacheEntry {
  final Map<String, Map<String, dynamic>> status;
  final DateTime cachedAt;
  _PointStatusCacheEntry(this.status, this.cachedAt);
  bool get isExpired => DateTime.now().difference(cachedAt).inSeconds > 30;
}

class InspectionVertexPage extends StatefulWidget {
  final Map<String, dynamic>? packageInfo;
  final Map<String, dynamic>? locoInfo;
  //index代表第几个作业包
  final int? index;
  //count代表完成的第几个
  final int count;
  //只读查看模式：仅翻阅已完成的项点内容，不允许拍照/编辑/提交
  final bool readOnly;

  const InspectionVertexPage(
      {super.key,
      required this.packageInfo,
      required this.locoInfo,
      required this.index,
      required this.count,
      this.readOnly = false});

  @override
  State<InspectionVertexPage> createState() => _InspectionVertexPageState();
}

class _InspectionVertexPageState extends State<InspectionVertexPage> {
  // 模拟已采集的照片（可扩展为文件路径列表）
  var logger = AppLogger.logger;

  final List<String> _photos = ['photo_1']; // 示例：存储照片标识
  //展示照片文件
  final List<XFile> _files = [];
  int _currentIndex = 0;

  // 后端真实状态：code → {'complete': int, 'completeTime': String, ...}
  final Map<String, Map<String, dynamic>> _serverPointStatus = {};
  bool _loadingServerStatus = true;

  /// 全局静态缓存：同一作业包短时间内不重复拉后端状态，进项点页秒开
  static final Map<String, _PointStatusCacheEntry> _pointStatusCache = {};

  Map<String, dynamic>? currentPackage;

  //作业项点内容
  List<Map<String, dynamic>> packagePoints = [];

  Map<String, dynamic> currentPackagePoint = {};

  List<Map<String, dynamic>> taskContentItemList = [];

  List<Map<String, dynamic>> taskInstructContentList = [];

// 新增的变量和方法
  List<Map<String, dynamic>> pendingUploadData = [];

  @override
  void initState() {
    super.initState();
    if (widget.packageInfo?['taskCertainPackageList'] is List) {
      packagePoints = (widget.packageInfo?['taskCertainPackageList'] as List)
          .map((item) => item is Map<String, dynamic>
              ? item
              : Map<String, dynamic>.from(item as Map))
          .toList();
    }

    // 先按 count 占位，后端状态拉回来后会校正；空列表时 clamp 会抛 ArgumentError
    _currentIndex = packagePoints.isEmpty
        ? 0
        : widget.count.clamp(0, packagePoints.length - 1);

    if (packagePoints.isNotEmpty) {
      currentPackagePoint = packagePoints[_currentIndex];
    }

    _rebuildTaskContentForCurrent();
    logger.i('[项点] 作业包=${widget.packageInfo?['code']} 项点=${packagePoints.length}');
    _loadPendingUploadData();

    // 只读查看已完成的作业包时，从后端补全各作业项已上传的图片/视频
    if (widget.readOnly) {
      _loadReviewFiles();
    }

    // 【加速第一步】先用作业包列表已带的 taskCertainPackageList 数据直接填充，
    // 页面立刻可用，不需要等后端 selectAll
    _primeFromPackageInfo();

    // 【加速第二步】查静态缓存：同一作业包 30 秒内不重复拉后端
    final packageCode = widget.packageInfo?['code']?.toString() ?? '';
    final cached = _pointStatusCache[packageCode];
    if (cached != null && !cached.isExpired && cached.status.isNotEmpty) {
      _serverPointStatus
        ..clear()
        ..addAll(cached.status);
      _loadingServerStatus = false;
      // 缓存命中也要校正起始索引（缓存里可能有漏传信息）
      // 但 readOnly 纯查看模式不校正，保持第一个
      if (!widget.readOnly) {
        int correctedIndex = _findFirstIncompleteIndex(_serverPointStatus);
        int newIndex = correctedIndex.clamp(0, packagePoints.length - 1);
        if (newIndex != _currentIndex) {
          _currentIndex = newIndex;
          currentPackagePoint = packagePoints[_currentIndex];
          _rebuildTaskContentForCurrent();
          SmartDialog.showToast('检测到漏传项，已自动跳到第 ${_currentIndex + 1} 项');
        }
      }
      if (mounted) setState(() {});
      logger.i('[项点] 命中缓存，起始索引=$_currentIndex');
      return;
    }

    // 缓存未命中：后台异步拉后端精确状态（不阻塞首帧渲染）
    Future.microtask(_loadServerPointStatus);
  }

  /// 从作业包列表已带数据中预填后端状态——页面秒开的关键
  void _primeFromPackageInfo() {
    if (packagePoints.isEmpty) {
      _loadingServerStatus = false;
      return;
    }
    // 作业包接口返回的 taskCertainPackageList 里每个项点已带 complete 字段
    for (final p in packagePoints) {
      final code = p['code']?.toString() ?? '';
      if (code.isNotEmpty) {
        _serverPointStatus[code] = {
          'code': code,
          'complete': p['complete'],
          'completeTime': p['completeTime'],
        };
      }
    }
    // 用预填数据直接校正起始索引（readOnly 查看模式不校正，保持第一个）
    if (!widget.readOnly) {
      int correctedIndex = _findFirstIncompleteIndex(_serverPointStatus);
      int newIndex = correctedIndex.clamp(0, packagePoints.length - 1);
      if (newIndex != _currentIndex) {
        _currentIndex = newIndex;
        currentPackagePoint = packagePoints[_currentIndex];
        _rebuildTaskContentForCurrent();
      }
    }
    _loadingServerStatus = false;
    logger.i('[项点] 预填状态，起始索引=$_currentIndex 总数=${packagePoints.length}');
  }

  /// 后台异步拉后端精确状态，覆盖预填数据并更新静态缓存
  Future<void> _loadServerPointStatus() async {
    if (packagePoints.isEmpty) return;
    final packageCode = widget.packageInfo?['code']?.toString();
    if (packageCode == null || packageCode.isEmpty) return;
    try {
      // pageSize 只需要略大于作业包实际项点数量，不要 500
      final pageSize = packagePoints.length + 20;
      final raw = await ProductApi().getTaskCertainPackageRaw(
        queryParametrs: {'packageCode': packageCode, 'pageNum': 1, 'pageSize': pageSize},
      );
      final rows = ProductApi.parseSelectAllRows(raw);
      final rowList = rows is List ? rows : const [];
      final Map<String, Map<String, dynamic>> status = {};
      for (final row in rowList.whereType<Map>()) {
        final code = row['code']?.toString() ?? '';
        if (code.isNotEmpty) {
          status[code] = Map<String, dynamic>.from(row);
        }
      }
      // 接口慢或分页返回不全时，不要用缺失/瞬时 0 覆盖已预填的状态，
      // 否则「待互检」会闪成未完成
      for (final entry in _serverPointStatus.entries) {
        final newRow = status[entry.key];
        final oldFlag = entry.value['complete']?.toString() ?? '';
        if (newRow == null) {
          status[entry.key] = entry.value;
          continue;
        }
        final newFlag = newRow['complete']?.toString() ?? '';
        if ((newFlag.isEmpty || newFlag == '0') &&
            oldFlag.isNotEmpty &&
            oldFlag != '0') {
          final merged = Map<String, dynamic>.from(newRow);
          merged['complete'] = entry.value['complete'];
          final t = (merged['completeTime'] ?? '').toString().trim();
          if (t.isEmpty || t == 'null') {
            merged['completeTime'] = entry.value['completeTime'];
          }
          status[entry.key] = merged;
        }
      }
      logger.i('[项点] 后端精确状态: 共 ${status.length} 条');

      // 写入静态缓存
      _pointStatusCache[packageCode] = _PointStatusCacheEntry(status, DateTime.now());

      // 对比预填数据和后端精确数据，只在有差异时才 setState 校正
      // readOnly 查看模式下不校正起始索引，始终保持从第一个项点开始
      int correctedIndex = _findFirstIncompleteIndex(status);
      int newIndex = correctedIndex.clamp(0, packagePoints.length - 1);
      bool changed = false;
      for (final code in status.keys) {
        final oldVal = _serverPointStatus[code]?['complete'];
        final newVal = status[code]?['complete'];
        if (oldVal != newVal) { changed = true; break; }
      }
      if (!widget.readOnly && newIndex != _currentIndex) changed = true;

      if (!mounted) return;
      if (changed) {
        setState(() {
          _serverPointStatus
            ..clear()
            ..addAll(status);
          if (!widget.readOnly && newIndex != _currentIndex) {
            _currentIndex = newIndex;
            currentPackagePoint = packagePoints[_currentIndex];
            _rebuildTaskContentForCurrent();
            SmartDialog.showToast('检测到漏传项，已自动跳到第 ${_currentIndex + 1} 项');
          }
        });
      } else {
        // 数据一致，只悄悄更新一下缓存引用，不 setState（避免闪屏）
        _serverPointStatus
          ..clear()
          ..addAll(status);
      }
    } catch (e) {
      logger.w('[项点] 拉后端精确状态失败（离线），用预填数据即可: $e');
    }
  }

  /// 后端 complete 状态值 → 中文文案
  /// 后端注解：0未完成/1待互检/2待专检/3已完成/4异常/5放行/6已开工
  String _completeLabel(dynamic complete) {
    final v = complete is int
        ? complete
        : (complete is String ? int.tryParse(complete) : null);
    switch (v) {
      case 0: return '未完成';
      case 1: return '待互检';
      case 2: return '待专检';
      case 3: return '已完成';
      case 4: return '异常';
      case 5: return '放行';
      case 6: return '已开工';
      default: return '--';
    }
  }

  /// 用后端状态判断某 index 的项点是否已完成
  /// 后端注解：0未完成/1待互检/2待专检/3已完成/4异常/5放行/6已开工
  /// 完成态 = 3（已完成）或 5（放行），或有 completeTime
  bool _isPointCompletedOnServer(int index) {
    if (index < 0 || index >= packagePoints.length) return false;
    final code = packagePoints[index]['code']?.toString() ?? '';
    if (code.isEmpty) return false;
    final row = _serverPointStatus[code];
    if (row == null) return false;
    final complete = row['complete'];
    final v = complete is int
        ? complete
        : (complete is String ? int.tryParse(complete) : null);
    if (v != null && (v == 3 || v == 5)) return true;
    // 有 completeTime 兜底也算完成
    if (row['completeTime'] != null && row['completeTime'].toString().isNotEmpty) {
      return true;
    }
    return false;
  }

  /// 找第一个后端未完成的项点索引；全部完成返回最后一个索引
  int _findFirstIncompleteIndex(Map<String, Map<String, dynamic>> status) {
    for (int i = 0; i < packagePoints.length; i++) {
      final code = packagePoints[i]['code']?.toString() ?? '';
      final row = status[code];
      if (row == null) {
        // 后端完全没这条 → 肯定没完成
        logger.i('[项点] 后端无记录 code=$code，视为漏传');
        return i;
      }
      final complete = row['complete'];
      final v = complete is int
          ? complete
          : (complete is String ? int.tryParse(complete) : null);
      bool done = (v != null && (v == 3 || v == 5));
      if (!done && row['completeTime'] != null && row['completeTime'].toString().isNotEmpty) {
        done = true;
      }
      if (!done) {
        logger.i('[项点] 第$i项 code=$code complete=$complete 漏传');
        return i;
      }
    }
    return packagePoints.isEmpty ? 0 : packagePoints.length - 1;
  }

  /// 真实后端完成数（用于进度条显示）
  int get _serverCompletedCount {
    int n = 0;
    for (int i = 0; i < packagePoints.length; i++) {
      if (_isPointCompletedOnServer(i)) n++;
    }
    return n;
  }

  /// 查看模式：整包只读查看，或当前选中项点后端已完成。
  /// 已完成的项点切换为查看界面，不允许再拍照/提交，避免重复提交。
  bool get _isViewMode =>
      widget.readOnly || _isPointCompletedOnServer(_currentIndex);

  /// 重新构建当前项点的 taskContentItemList / taskInstructContentList
  void _rebuildTaskContentForCurrent() {
    taskContentItemList = [];
    taskInstructContentList = [];
    if (currentPackagePoint['taskInstructContentList'] != null &&
        currentPackagePoint['taskInstructContentList'] is List) {
      taskInstructContentList =
          (currentPackagePoint['taskInstructContentList'] as List)
              .whereType<Map<String, dynamic>>()
              .map((item) => item)
              .toList();
    }
    for (Map<String, dynamic> item in taskInstructContentList) {
      if (item['taskContentItemList'] != null &&
          item['taskContentItemList'] is List) {
        taskContentItemList.addAll((item['taskContentItemList'] as List)
            .whereType<Map<String, dynamic>>()
            .map((item) => item)
            .toList());
      }
    }
  }

  /// 项点导航网格：显示所有项点及状态色，点击跳转
  /// onPointSelected 为 null 时直接 _selectIndex；提供回调时（弹窗模式）由调用方决定后续行为（如关闭弹窗）
  Widget _buildPointNavGrid({void Function(int index)? onPointSelected}) {
    if (packagePoints.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      margin: const EdgeInsets.only(top: 4),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('项点导航', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              _statusLegend(Colors.green, '已完成'),
              _statusLegend(Colors.orange, '未完成'),
            ],
          ),
          if (!_loadingServerStatus && _serverCompletedCount < packagePoints.length)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () {
                  // 跳到第一个未完成项
                  int target = _findFirstIncompleteIndex(_serverPointStatus)
                      .clamp(0, packagePoints.length - 1);
                  if (onPointSelected != null) {
                    onPointSelected(target);
                  } else {
                    _selectIndex(target);
                  }
                },
                style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                child: const Text('跳到第一个未完成', style: TextStyle(fontSize: 12)),
              ),
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: List.generate(packagePoints.length, (i) {
              final isCurrent = i == _currentIndex;
              final done = _isPointCompletedOnServer(i);
              // 2 态：已完成 / 未完成
              Color bgColor;
              Color fgColor;
              IconData? leadingIcon;
              if (_loadingServerStatus) {
                bgColor = Colors.grey.shade200;
                fgColor = Colors.grey;
              } else if (done) {
                bgColor = Colors.green.shade50;
                fgColor = Colors.green.shade800;
                leadingIcon = Icons.check_circle_outline;
              } else {
                bgColor = Colors.orange.shade50;
                fgColor = Colors.orange.shade800;
              }
              if (isCurrent) {
                bgColor = Colors.blue.shade100;
                fgColor = Colors.blue.shade900;
              }
              return GestureDetector(
                onTap: () {
                  if (onPointSelected != null) {
                    onPointSelected(i);
                  } else {
                    _selectIndex(i);
                  }
                },
                child: Container(
                  constraints: const BoxConstraints(minWidth: 72),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isCurrent ? Colors.blue : fgColor.withOpacity(0.4),
                      width: isCurrent ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: fgColor,
                          fontSize: 12,
                        ),
                      ),
                      if (leadingIcon != null) ...[
                        const SizedBox(width: 2),
                        Icon(leadingIcon, size: 14, color: fgColor),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  /// 弹出项点导航对话框：选中某项点后跳转并关闭弹窗
  Future<void> _showPointNavDialog() async {
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, _) {
            return Dialog(
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.75,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text('项点导航',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(width: 8),
                          Text(
                              _loadingServerStatus
                                  ? '--/${packagePoints.length}'
                                  : '$_serverCompletedCount/${packagePoints.length}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(Icons.close, size: 20),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const Divider(height: 1),
                      Flexible(
                        child: SingleChildScrollView(
                          child: _buildPointNavGrid(
                            onPointSelected: (idx) {
                              _selectIndex(idx);
                              Navigator.pop(ctx);
                            },
                          ),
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

  Widget _statusLegend(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 3),
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.black54)),
      ],
    );
  }

  // 从本地存储加载待上传数据
  Future<void> _loadPendingUploadData() async {
    try {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      String? pendingDataString = prefs.getString('pending_upload_data');
      if (pendingDataString != null) {
        List<dynamic> pendingDataList = json.decode(pendingDataString);
        List<Map<String, dynamic>> loadedData = pendingDataList
            .map((item) => item as Map<String, dynamic>)
            .toList();

        // 按时间戳排序，保证流程顺序
        loadedData.sort((a, b) {
          int timestampA = a['timestamp'] ?? 0;
          int timestampB = b['timestamp'] ?? 0;
          return timestampA.compareTo(timestampB);
        });

        setState(() {
          pendingUploadData = loadedData;
        });
      }
    } catch (e) {
      logger.e('加载待上传数据失败: $e');
    }
  }

// 保存待上传数据到本地
  Future<void> _savePendingUploadData() async {
    try {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      String pendingDataString = json.encode(pendingUploadData);
      await prefs.setString('pending_upload_data', pendingDataString);
    } catch (e) {
      logger.e('保存待上传数据失败: $e');
    }
  }

  /// 解析文件列表字段：兼容 List 与 JSON 字符串两种返回形式
  List<dynamic> _parseFileList(dynamic value) {
    dynamic list;
    if (value is List) {
      list = value;
    } else if (value is String && value.trim().startsWith('[')) {
      try {
        list = jsonDecode(value);
      } catch (_) {
        return const [];
      }
    }
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  /// 从作业项行中取已上传文件，兼容不同后端字段命名
  List<dynamic> _extractFileList(Map row) {
    const preferred = [
      'taskCertainContentFileList',
      'taskCertainFileList',
      'fileList',
      'files'
    ];
    for (final key in preferred) {
      final files = _parseFileList(row[key]);
      if (files.isNotEmpty) return files;
    }
    // 兜底：扫描所有名字里带 file 的字段
    for (final entry in row.entries) {
      if (!entry.key.toString().toLowerCase().contains('file')) continue;
      final files = _parseFileList(entry.value);
      if (files.isNotEmpty) return files;
    }
    return const [];
  }

  /// 只读查看：重新拉取作业项，补全 taskCertainContentFileList（已上传的图片/视频）
  Future<void> _loadReviewFiles() async {
    final packageCode = (widget.packageInfo?['packageCode'] ??
            (packagePoints.isNotEmpty
                ? packagePoints.first['packageCode']
                : null) ??
            widget.packageInfo?['code'] ??
            '')
        .toString();
    if (packageCode.isEmpty) {
      logger.w('[作业项查看] 缺少 packageCode，无法加载已上传文件');
      return;
    }
    try {
      final params = <String, dynamic>{
        'packageCode': packageCode,
        'pageSize': 0,
        'pageNum': 0,
      };
      logger.i('[作业项查看][API] GET /tasks/taskCertainPackage/selectAll '
          '环境=${F.appFlavor?.name} baseURL=${F.appBaseURL} 参数=${jsonEncode(params)}');
      final raw =
          await ProductApi().getTaskCertainPackageRaw(queryParametrs: params);
      // 把请求参数 + 原始返回落盘，便于线上排查“暂无采集内容”
      await _dumpReviewApi(params: params, raw: raw);
      final r = ProductApi.parseSelectAllRows(raw);
      final rows = r is List ? r : const [];
      logger.i('[作业项查看][API] 返回类型=${r.runtimeType} 作业项数=${rows.length}');
      if (rows.isNotEmpty && rows.first is Map) {
        logger.i('[作业项查看][API] 首条字段: ${(rows.first as Map).keys.toList()}');
      }
      final fileMap = <String, List<dynamic>>{};
      for (final row in rows) {
        if (row is! Map) continue;
        final code =
            (row['code'] ?? row['certainPackageCode'] ?? '').toString();
        final files = _extractFileList(row);
        if (files.isNotEmpty) {
          logger.i('[作业项查看][API] code=$code 文件数=${files.length} '
              '首条文件=${jsonEncode(files.first)}');
        }
        if (code.isNotEmpty && files.isNotEmpty) {
          fileMap[code] = files;
        }
      }
      if (rows.isNotEmpty && rows.first is Map) {
        final firstRow = rows.first as Map;
        final fileKeys = firstRow.entries
            .where((e) => e.key.toString().toLowerCase().contains('file'))
            .map((e) => '${e.key}(${e.value is List ? (e.value as List).length : e.value.runtimeType})')
            .join(', ');
        logger.i('[作业项查看][API] 首条作业项文件相关字段=[$fileKeys]');
      }
      if (!mounted) return;
      setState(() {
        for (final point in packagePoints) {
          final code = (point['code'] ?? '').toString();
          final files = fileMap[code];
          if (files != null && files.isNotEmpty) {
            point['taskCertainContentFileList'] = files;
          }
        }
      });
      final unmatched = fileMap.keys
          .where((code) =>
              !packagePoints.any((p) => (p['code'] ?? '').toString() == code))
          .toList();
      if (unmatched.isNotEmpty) {
        logger.w('[作业项查看][API] 有文件但页面上找不到对应项点 code=$unmatched');
      }
      final pageCodes = packagePoints
          .map((p) => (p['code'] ?? '').toString())
          .take(20)
          .toList();
      final rowCodes = rows
          .whereType<Map>()
          .map((r) => (r['code'] ?? r['certainPackageCode'] ?? '').toString())
          .take(20)
          .toList();
      logger.i('[作业项查看][API] 对照 页面项点code=$pageCodes 返回行code=$rowCodes');
      logger.i('[作业项查看] 已加载文件作业项=${fileMap.length}/${packagePoints.length}');
    } catch (e, stack) {
      logger.e('[作业项查看] 加载已上传文件失败: $e', e, stack);
    }
  }

  /// 把查看页 selectAll 的请求参数、原始返回与解析摘要写入文件，便于线上排查
  Future<void> _dumpReviewApi({
    required Map<String, dynamic> params,
    required dynamic raw,
  }) async {
    try {
      final rows = ProductApi.parseSelectAllRows(raw);
      final rowList = rows is List ? rows : const [];
      final summary = rowList.whereType<Map>().map((row) {
        final files = _parseFileList(row['taskCertainContentFileList']);
        return {
          'code': row['code'],
          'complete': row['complete'],
          'fileCount': files.length,
          'fileKeys': row.keys
              .map((k) => k.toString())
              .where((k) => k.toLowerCase().contains('file'))
              .toList(),
        };
      }).toList();
      final content = const JsonEncoder.withIndent('  ').convert({
        'time': DateTime.now().toString(),
        'env': F.appFlavor?.name,
        'baseURL': F.appBaseURL,
        'apiPrefix': F.apiPrefix,
        'method': 'GET',
        'url':
            '${F.appBaseURL}${F.apiPrefix}/tasks/taskCertainPackage/selectAll',
        'params': params,
        'pagePointCodes':
            packagePoints.map((p) => (p['code'] ?? '').toString()).toList(),
        'pagePointsMedia': packagePoints.map((p) {
          final media = p['taskCertainContentFileList'];
          return {
            'code': (p['code'] ?? '').toString(),
            'mediaCount': media is List ? media.length : 0,
            'mediaType': media.runtimeType.toString(),
          };
        }).toList(),
        'rowCount': rowList.length,
        'rowsSummary': summary,
        'rawResponse': raw,
      });
      Directory? dir;
      try {
        dir = await getExternalStorageDirectory();
      } catch (_) {}
      dir ??= await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/review_select_all_debug.json');
      await file.writeAsString(content);
      logger.i('[作业项查看][API] 请求与原始返回已写入: ${file.path}');
    } catch (e) {
      logger.e('[作业项查看][API] 写排查文件失败: $e');
    }
  }

  /// 只读查看：展示该项点已完成时上传的图片/视频，点击可翻阅
  Widget _buildUploadedMediaArea() {
    final code = currentPackagePoint['code']?.toString() ?? '';
    // 优先取页面项点自带的文件列表；没有则取后端 selectAll 行里的
    // （非只读页面里查看已完成项点时，文件列表在后端行里）
    var media = _parseFileList(currentPackagePoint['taskCertainContentFileList'])
        .whereType<Map<String, dynamic>>()
        .toList();
    if (media.isEmpty && code.isNotEmpty) {
      final row = _serverPointStatus[code];
      if (row != null) {
        media = _extractFileList(row)
            .whereType<Map<String, dynamic>>()
            .toList();
      }
    }
    if (media.isEmpty) {
      return const Text('暂无采集内容', style: TextStyle(color: Colors.grey));
    }
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: () => PhotoPreviewDialog.show2(
          context,
          media,
          title: '已采集内容（${media.length}）',
        ),
        icon: const Icon(Icons.photo_library_outlined, size: 18),
        label: Text('查看已采集内容（${media.length}）'),
      ),
    );
  }

  /// 只读查看：切换上一项/下一项，重新构建当前项点的内容
  void _selectIndex(int index) {
    if (index < 0 || index >= packagePoints.length) return;
    setState(() {
      _currentIndex = index;
      currentPackagePoint = packagePoints[index];
      taskContentItemList = [];
      taskInstructContentList = [];
      if (currentPackagePoint['taskInstructContentList'] is List) {
        taskInstructContentList =
            (currentPackagePoint['taskInstructContentList'] as List)
                .whereType<Map<String, dynamic>>()
                .map((item) => item)
                .toList();
      }
      for (final item in taskInstructContentList) {
        if (item['taskContentItemList'] is List) {
          taskContentItemList.addAll(
              (item['taskContentItemList'] as List)
                  .whereType<Map<String, dynamic>>()
                  .map((item) => item)
                  .toList());
        }
      }
    });
  }

  /// 取当前项点的风险等级：优先项点自身，其次取作业内容里的
  String _currentRiskLevel() {
    final own = currentPackagePoint['riskLevel']?.toString().trim() ?? '';
    if (own.isNotEmpty) return own;
    for (final item in taskInstructContentList) {
      final value = item['riskLevel']?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  /// 风险等级 A1~A3、B1~B3 必须拍照；C、D 无需拍照即可进入下一项
  bool _needPhoto() {
    final value = _currentRiskLevel().toUpperCase();
    // 后端未返回等级时沿用原来必须采集的逻辑
    if (value.isEmpty) return true;
    if (value.startsWith('C') || value.startsWith('D')) return false;
    return true;
  }

  /// 项点风险等级标签（A 高风险红 / B 中风险橙 / C 一般风险蓝）
  Widget _buildRiskLevelBadge(String riskLevel) {
    final value = riskLevel.trim();
    Color bg;
    Color fg;
    final upper = value.toUpperCase();
    if (upper.startsWith('A') || value.contains('高')) {
      bg = const Color(0xFFFDECEC);
      fg = const Color(0xFFD32F2F);
    } else if (upper.startsWith('B') || value.contains('中')) {
      bg = const Color(0xFFFFF3E0);
      fg = const Color(0xFFEF6C00);
    } else if (upper.startsWith('C') || value.contains('低')) {
      bg = const Color(0xFFE8F1FE);
      fg = const Color(0xFF1E6FD9);
    } else {
      bg = const Color(0xFFF2F2F2);
      fg = const Color(0xFF616161);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: fg.withOpacity(0.35)),
      ),
      child: Text(
        '风险等级 $value',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  /// 当前项点对应的后端状态行
  Map<String, dynamic>? _currentPointRow() {
    final code = currentPackagePoint['code']?.toString() ?? '';
    return code.isNotEmpty ? _serverPointStatus[code] : null;
  }

  /// 当前项点 complete 数值
  int? _currentPointCompleteValue() {
    final row = _currentPointRow();
    if (row == null) return null;
    final complete = row['complete'];
    if (complete is int) return complete;
    if (complete is num) return complete.toInt();
    return int.tryParse(complete?.toString() ?? '');
  }

  /// 人员字段兼容：字符串（逗号/顿号/分号/空格/换行分隔）或数组
  List<String> _splitNames(dynamic raw) {
    final result = <String>[];
    void add(dynamic value) {
      final text = (value ?? '').toString().trim();
      if (text.isEmpty || text == 'null') return;
      for (final name in text.split(RegExp(r'[,，、;；\s\r\n]+'))) {
        final n = name.trim();
        if (n.isNotEmpty && n != 'null' && !result.contains(n)) {
          result.add(n);
        }
      }
    }

    if (raw is List) {
      for (final item in raw) {
        add(item);
      }
    } else {
      add(raw);
    }
    return result;
  }

  /// 按候选字段顺序取第一个非空值
  dynamic _firstNonEmpty(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      final value = row[key];
      final text = (value ?? '').toString().trim();
      if (text.isNotEmpty && text != 'null') return value;
    }
    return null;
  }

  /// 点击「待互检 / 待专检」徽章：展示候选人列表和当前领取人
  Future<void> _showInspectionPersonnelDialog(int complete) async {
    final row = _currentPointRow() ?? <String, dynamic>{};
    final isMutual = complete == 1;
    final candidates = _splitNames(_firstNonEmpty(
      row,
      isMutual
          ? const [
              'mutualInspectionPersonnelName',
              'mutualInspectionPersonnelNames',
              'mutualInspectionPersonnel',
            ]
          : const [
              'specialInspectionPersonnelName',
              'specialInspectionPersonnelNames',
              'specialInspectionPersonnel',
            ],
    ));
    final claimerRaw = _firstNonEmpty(
      row,
      isMutual
          ? const ['mutualInspectionName', 'mutualInspectionUserName']
          : const ['specialInspectionName', 'specialInspectionUserName'],
    );
    final claimer = (claimerRaw ?? '').toString().trim();
    final hasClaimer = claimer.isNotEmpty && claimer != 'null';
    final label = isMutual ? '互检' : '专检';

    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Row(
            children: [
              Icon(
                isMutual ? Icons.people_alt_outlined : Icons.verified_user_outlined,
                size: 20,
                color: Colors.purple,
              ),
              const SizedBox(width: 6),
              Text('$label人员', style: const TextStyle(fontSize: 16)),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => Navigator.pop(dialogContext),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(dialogContext).size.height * 0.45,
              minWidth: 260,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(
                        width: 80,
                        child: Text(
                          '当前领取人',
                          style: TextStyle(fontSize: 13, color: Colors.grey),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          hasClaimer ? claimer : '未领取',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: hasClaimer
                                ? Colors.black87
                                : Colors.orange.shade700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  Text(
                    '$label候选人',
                    style: const TextStyle(
                        fontSize: 13, color: Colors.grey),
                  ),
                  const SizedBox(height: 8),
                  if (candidates.isEmpty)
                    Text(
                      '未配置$label候选人',
                      style: const TextStyle(
                          fontSize: 13, color: Colors.black45),
                    )
                  else
                    ...candidates.map(
                      (name) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('• ',
                                style: TextStyle(color: Colors.purple)),
                            Expanded(
                              child: Text(
                                name,
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: Colors.black87,
                                  height: 1.3,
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
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('知道了'),
            ),
          ],
        );
      },
    );
  }

  /// 当前选中项点的完成状态徽章（用后端 complete 字段真实值显示文案）
  /// 后端注解：0未完成/1待互检/2待专检/3已完成/4异常/5放行/6已开工
  Widget _buildCurrentPointStatusBadge() {
    final code = currentPackagePoint['code']?.toString() ?? '';
    final row = code.isNotEmpty ? _serverPointStatus[code] : null;

    Color bgColor;
    Color fgColor;
    IconData icon;
    String label;

    if (_loadingServerStatus) {
      bgColor = Colors.grey.shade100;
      fgColor = Colors.grey;
      icon = Icons.hourglass_empty;
      label = '加载中';
    } else if (row == null) {
      // 后端没记录 → 未开始
      bgColor = Colors.grey.shade100;
      fgColor = Colors.grey.shade700;
      icon = Icons.help_outline;
      label = '未开始';
    } else {
      final complete = row['complete'];
      final v = complete is int
          ? complete
          : (complete is String ? int.tryParse(complete) : null);

      // 颜色/图标按 complete 值分桶
      switch (v) {
        case 3: // 已完成
          bgColor = Colors.green.shade50;
          fgColor = Colors.green.shade800;
          icon = Icons.check_circle;
          break;
        case 5: // 放行
          bgColor = Colors.green.shade50;
          fgColor = Colors.green.shade800;
          icon = Icons.check_circle;
          break;
        case 4: // 异常
          bgColor = Colors.red.shade50;
          fgColor = Colors.red.shade800;
          icon = Icons.error;
          break;
        case 1: // 待互检
        case 2: // 待专检
          bgColor = Colors.purple.shade50;
          fgColor = Colors.purple.shade800;
          icon = Icons.verified_user_outlined;
          break;
        case 6: // 已开工
          bgColor = Colors.blue.shade50;
          fgColor = Colors.blue.shade800;
          icon = Icons.play_circle_outline;
          break;
        case 0: // 未完成
        default:
          bgColor = Colors.orange.shade50;
          fgColor = Colors.orange.shade800;
          icon = Icons.schedule;
      }
      label = _completeLabel(complete);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: fgColor.withOpacity(0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fgColor),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: fgColor,
            ),
          ),
        ],
      ),
    );
  }

  /// 项点已完成时展示：执行人 + 完成时间
  /// 从后端 selectAll 返回的 row 里取字段，执行人尝试多种常见字段名兜底
  Widget _buildPointCompletionInfo() {
    final code = currentPackagePoint['code']?.toString() ?? '';
    final row = code.isNotEmpty ? _serverPointStatus[code] : null;
    if (row == null) return const SizedBox.shrink();

    // 完成时间：后端 selectAll 返回的 completeTime
    final completeTime = row['completeTime']?.toString().trim() ?? '';

    // 执行人：尝试多种常见字段名（后端字段不确定时做兜底）
    String executor = '';
    for (final key in const [
      'executorName', 'executeUserName', 'executeUser',
      'operatorName', 'operator', 'submitUserName', 'submitUser',
      'repairerName', 'repairer', 'realName', 'userName', 'nickName',
      'createByName', 'updateByName', 'chiefRepairName',
    ]) {
      final v = row[key]?.toString().trim() ?? '';
      if (v.isNotEmpty) { executor = v; break; }
    }
    // 项点自身的 executorName 也试一下
    if (executor.isEmpty) {
      executor = currentPackagePoint['executorName']?.toString().trim() ?? '';
    }

    final List<Widget> parts = [];
    if (executor.isNotEmpty) {
      parts.add(Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.person, size: 12, color: Colors.grey),
          const SizedBox(width: 3),
          Text('执行人 $executor',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ));
    }
    if (completeTime.isNotEmpty) {
      parts.add(Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.access_time, size: 12, color: Colors.grey),
          const SizedBox(width: 3),
          Text('完成 $completeTime',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ));
    }

    if (parts.isEmpty) return const SizedBox.shrink();

    return Wrap(
      spacing: 12,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: parts,
    );
  }

  @override
  Widget build(BuildContext context) {
    int number = packagePoints.length;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => Navigator.pop(context, true),
        ),
        title: const Text('检修作业-项点'),
        backgroundColor: Colors.white,
        actions: [
          // 只读查看模式不提供上报入口
          if (!widget.readOnly)
            Container(
            margin: const EdgeInsets.only(right: 12, top: 8, bottom: 8),
            child: ElevatedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => Vehicle28Form(
                      locoInfo: widget.locoInfo is Map
                          ? Map<String, dynamic>.from(widget.locoInfo as Map)
                          : null,
                    ),
                  ),
                );
              },
              icon: const Icon(
                Icons.assignment_turned_in,
                color: Colors.white,
                size: 18,
              ),
              label: const Text(
                '报机统28',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
                elevation: 3,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. 机车基本信息
            _buildTrainInfo(),
            const SizedBox(height: 16),

            // 2. 真实后端进度条 + 项点导航按钮
            Row(
              children: [
                Expanded(
                  child: LinearProgressIndicator(
                    value: number > 0 ? _serverCompletedCount / number : 0.0,
                    color: Colors.green,
                    backgroundColor: Colors.grey[300],
                    minHeight: 8,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _loadingServerStatus
                      ? '--/$number'
                      : '$_serverCompletedCount/$number',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 4),
                OutlinedButton.icon(
                  onPressed: _showPointNavDialog,
                  icon: const Icon(Icons.view_list, size: 16),
                  label:
                      const Text('项点导航', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 2),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 3. 作业项点卡片：名称过长时换行完整展示，「作业内容」按钮放卡片下方
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 状态徽章行：右对齐，放在最上方
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      GestureDetector(
                        onTap: () {
                          final complete = _currentPointCompleteValue();
                          if (complete != null &&
                              (complete == 1 || complete == 2)) {
                            _showInspectionPersonnelDialog(complete);
                          }
                        },
                        child: _buildCurrentPointStatusBadge(),
                      ),
                      if (_currentRiskLevel().isNotEmpty) ...[
                        const SizedBox(width: 8),
                        _buildRiskLevelBadge(_currentRiskLevel()),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_currentIndex + 1}. ${currentPackagePoint['name']?.toString() ?? '未知项点'}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),

                  // 已完成/放行 → 展示执行人 + 完成时间
                  if (_isPointCompletedOnServer(_currentIndex)) ...[
                    _buildPointCompletionInfo(),
                    const SizedBox(height: 4),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () =>
                          _gotoSecondStation(taskInstructContentList),
                      child: const Text(
                        '作业内容',
                        style: TextStyle(color: Colors.blue),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // const SizedBox(height: 8),

            // // 4. 作业项：3右轴箱组装检查（红色强调）
            // Row(
            //   crossAxisAlignment: CrossAxisAlignment.start,
            //   children: [
            //     // 红色竖线标记
            //     Container(
            //       width: 4,
            //       height: 24,
            //       color: Colors.red,
            //     ),
            //     const SizedBox(width: 8),
            //     const Text(
            //       "$",
            //       style: TextStyle(
            //         color: Colors.red,
            //         fontSize: 16,
            //         fontWeight: FontWeight.bold,
            //       ),
            //     ),
            //   ],
            // ),
            const SizedBox(height: 16),

            // 5. 照片采集区（必须采集 + 拍照/删除功能）
            Container(
              padding: const EdgeInsets.all(12.0),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border:
                    Border.all(color: Colors.blue.shade300, width: 1.2),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        _isViewMode
                            ? '已采集'
                            : (_needPhoto() ? '必须采集' : '按需采集'),
                        style: TextStyle(
                          color: _isViewMode
                              ? Colors.green
                              : (_needPhoto()
                                  ? Colors.red
                                  : Colors.grey[700]),
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      // 采集数量提示：照片+视频合计最多 5 个
                      if (!_isViewMode) ...[
                        const SizedBox(width: 6),
                        Text(
                          '照片视频最多5张',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[600],
                          ),
                        ),
                      ],
                      const Spacer(),
                      // 查看模式（只读 或 项点已完成）不允许再拍照/录像，避免重复提交
                      if (!_isViewMode)
                        IconButton(
                          onPressed: _pickMedia, // 拍照逻辑（可扩展）
                          icon: const Icon(
                            Icons.camera_alt,
                            color: Colors.blue,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // 查看模式：展示该项点已完成时上传的媒体，可点击翻阅
                  if (_isViewMode) _buildUploadedMediaArea(),
                  if (!_isViewMode && _files.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      children: _files.map((media) {
                        bool isVideo = _videos.contains(media);

                        return GestureDetector(
                          onTap: () => ZjcCommonUtils.previewLocalMedia(context, media.path, isVideo: isVideo),
                          child: Stack(
                            children: [
                              Container(
                                width: 80,
                                height: 80,
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.grey),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: isVideo
                                      ? Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            VideoCoverWidget(videoPath: media.path, width: 80, height: 80),
                                            const Icon(
                                              Icons.play_circle_fill,
                                              size: 30,
                                              color: Colors.white70,
                                            ),
                                          ],
                                        )
                                      : Image.file(
                                          File(media.path),
                                          width: 80,
                                          height: 80,
                                          fit: BoxFit.cover,
                                        ),
                                ),
                              ),
                              // 删除按钮（圆形红底白叉，位于右上角）
                              Positioned(
                                top: 2,
                                right: 2,
                                child: GestureDetector(
                                  onTap: () => _deleteMedia(media),
                                  child: Container(
                                    width: 22,
                                    height: 22,
                                    decoration: const BoxDecoration(
                                      color: Colors.redAccent,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.close,
                                      color: Colors.white,
                                      size: 16,
                                    ),
                                  ),
                                ),
                              ),
                              // 视频标识
                              if (isVideo)
                                Positioned(
                                  bottom: 4,
                                  left: 4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 4, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                    child: const Text(
                                      '视频',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 8,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            // 展示taskContentItemList
            taskContentItemList.isEmpty
                ? const Center(
                    child: Text(''),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: taskContentItemList.length,
                    itemBuilder: (context, index) {
                      return ListTile(
                        title: Text.rich(
                          TextSpan(
                            children: [
                              const TextSpan(text: '数据名称:'),
                              TextSpan(
                                text:
                                    '${taskContentItemList[index]['name'] ?? ''}',
                                style: const TextStyle(color: Colors.blue),
                              ),
                              const TextSpan(text: '最小值可等于:'),
                              TextSpan(
                                text:
                                    '${taskContentItemList[index]['limitMin'] ?? ''}',
                                style: const TextStyle(color: Colors.blue),
                              ),
                              const TextSpan(text: '最大值可等于:'),
                              TextSpan(
                                text:
                                    '${taskContentItemList[index]['limitMax'] ?? ''}',
                                style: const TextStyle(color: Colors.blue),
                              ),
                              const TextSpan(text: '单位'),
                              TextSpan(
                                text:
                                    '${taskContentItemList[index]['limitUnit'] ?? ''}',
                                style: const TextStyle(color: Colors.blue),
                              ),
                            ],
                          ),
                        ),
                        subtitle: _isViewMode
                            ? Text(
                                '实际值: ${taskContentItemList[index]['realValue'] ?? '—'}',
                                style: const TextStyle(color: Colors.black87),
                              )
                            : TextField(
                                decoration: const InputDecoration(
                                  hintText: '请输入实际数值',
                                  border: OutlineInputBorder(),
                                ),
                                keyboardType: TextInputType.number,
                                onChanged: (value) {
                                  // 在这里处理输入值的变化
                                  // 你可以将值保存到 taskContentItemList[index] 的某个字段中
                                  taskContentItemList[index]['realValue'] = value;
                                },
                              ),
                      );
                    }),
                const SizedBox(height: 20),
                ],
              ),
            ),
          ),
          // 6. 底部固定操作栏：进入下一项/完成按钮常驻屏幕最下方，无需下拉
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Colors.grey.shade300)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.06),
                  blurRadius: 4,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: SizedBox(
              width: double.infinity,
              child: Column(
                children: [
                  // 查看模式（只读 或 当前项点已完成）：仅上一项 / 下一项 翻阅，不允许重复提交
                  if (_isViewMode)
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _currentIndex > 0
                                ? () => _selectIndex(_currentIndex - 1)
                                : null,
                            child: const Text('上一项'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: _currentIndex < packagePoints.length - 1
                                ? () => _selectIndex(_currentIndex + 1)
                                : null,
                            child: const Text('下一项'),
                          ),
                        ),
                      ],
                    )
                  else
                  Row(
                    children: [
                      // 下一项/完成按钮
                      Expanded(
                        child: SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            // 风险等级 A/B 必须拍照才能进入下一项；C、D 可直接下一步
                            onPressed: _needPhoto() && _files.isEmpty
                                ? null
                                : () async {
                                    int i = widget.index ?? 0;
                                    // 先尝试上传：只有后端真正记录成功了，才更新本地 completeCount
                                    // 这样即使网络波动导致部分项点上传失败，
                                    // 也不会出现"本地显示已完成但后端没记录"的回退问题
                                    bool ok = await _tryUploadOrSaveLocally();
                                    if (!ok) {
                                      // 上传失败：数据已存本地 pendingUploadData
                                      // 停留在当前项点，不进入下一项，避免漏传
                                      logger.w('项点上传失败，停留在当前项点，code=${currentPackagePoint['code']}');
                                      if (!mounted) return;
                                      SmartDialog.showToast('上传失败，请检查网络后重试当前项');
                                      return;
                                    }

                                    // 上传成功：更新本地 completeCount
                                    if (Global.packageList.isNotEmpty &&
                                        i < Global.packageList.length) {
                                      Global.packageList[i]['completeCount'] =
                                          _currentIndex + 1;
                                    }

                                    // 同步更新后端状态缓存（让导航网格即时变绿）
                                    final uploadedCode = currentPackagePoint['code']?.toString() ?? '';
                                    if (uploadedCode.isNotEmpty) {
                                      _serverPointStatus[uploadedCode] = {
                                        'code': uploadedCode,
                                        'complete': 4,
                                        'completeTime': DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
                                      };
                                    }

                                    // 将图片清空
                                    _files.clear();
                                    _photos.clear();
                                    _videos.clear();
                                    if (_currentIndex <
                                            packagePoints.length - 1) {
                                      // 如果还有下一项，则更新索引以显示下一项
                                      setState(() {
                                        _currentIndex++;
                                        // 更新当前项点
                                        if (_currentIndex <
                                            packagePoints.length) {
                                          currentPackagePoint =
                                              packagePoints[_currentIndex];
                                        }

                                        // 重新构建taskContentItemList，确保它始终基于当前项点的内容
                                        taskContentItemList = [];
                                        taskInstructContentList = [];

                                        if (currentPackagePoint[
                                                    'taskInstructContentList'] !=
                                                null &&
                                            currentPackagePoint[
                                                    'taskInstructContentList']
                                                is List) {
                                          taskInstructContentList =
                                              (currentPackagePoint[
                                                          'taskInstructContentList']
                                                      as List)
                                                  .whereType<Map<String, dynamic>>()
                                                  .map((item) => item)
                                                  .toList();
                                        }

                                        for (Map<String, dynamic> item
                                            in taskInstructContentList) {
                                          if (item['taskContentItemList'] !=
                                                  null &&
                                              item['taskContentItemList']
                                                  is List) {
                                            taskContentItemList.addAll(
                                                (item['taskContentItemList']
                                                        as List)
                                                    .whereType<Map<String, dynamic>>()
                                                    .map((item) => item)
                                                    .toList());
                                          }
                                        }
                                      });
                                    } else {
                                      debugPrint('已完成所有项');
                                      // 最后一项完成：给出一次轻量反馈，自动消失后返回列表
                                      await ZjcCommonUtils.showAllPointsCompleted(
                                        context,
                                        count: packagePoints.length,
                                      );
                                      if (!context.mounted) return;
                                      Navigator.pop(context, true);
                                    }
                                  }, // 当没有图片时禁用按钮
                            child: _currentIndex < packagePoints.length - 1
                                ? const Text('进入下一项')
                                : const Text('完成'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 在状态类中添加以下代码

// 添加视频相关变量
  final List<XFile> _videos = []; // 存储视频文件

  /// 单个项点照片+视频合计最多允许的数量，避免一次提交体积过大
  static const int _maxPointMedia = 5;

// 修改_takePhoto方法，重命名为_pickMedia以支持图片和视频选择
  void _pickMedia() async {
    // 直接打开微信风格相机：短按拍照、长按录像
    // 采集端就压缩：720p 预设 + 15 秒录像上限 + 拍照最长边 1280/质量 75
    // （wechat_camera_picker 3.8 拍照与录像共用同一分辨率预设）
    final result = await ZjcCommonUtils.openWechatCamera(
      context,
      maxRecordDuration: const Duration(seconds: 15),
      resolutionPreset: ResolutionPreset.high,
      compressImageMaxSide: 1280,
      compressImageQuality: 75,
    );
    if (result == null || !mounted) return;
    final XFile file = result['file'];
    final bool isVideo = result['isVideo'];
    // 照片+视频合计数量上限校验
    if (_files.length >= _maxPointMedia) {
      SmartDialog.showToast(
          '照片视频最多上传 $_maxPointMedia 张，本次拍摄未保存，请先删除多余文件后再拍');
      return;
    }
    setState(() {
      _files.add(file);
      if (isVideo) {
        _videos.add(file);
      } else {
        _photos.add(file.path);
      }
    });
  }

// 修改删除方法以处理视频
  void _deleteMedia(XFile media) {
    setState(() {
      _files.remove(media);
      _photos.remove(media.path);
      _videos.remove(media);
    });
  }

// 尝试上传数据，如果失败则保存到本地待上传
  // 返回 true 表示上传成功（后端已确认 complete 状态）；返回 false 表示上传失败
  Future<bool> _tryUploadOrSaveLocally() async {
    String completeTime =
        DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
    int timestamp = DateTime.now().millisecondsSinceEpoch;

    // 创建待上传数据项（无论上传成功与否，都先创建数据结构）
    Map<String, dynamic> uploadItem = {
      // ★作业包 code（selectAll 验证用）
      'taskPackageCode': widget.packageInfo?['code'],
      'packageCode': currentPackagePoint['code'],
      'packageName': currentPackagePoint['name'],
      'completeTime': completeTime,
      'photos': _photos,
      'videos': _videos.map((video) => video.path).toList(),
      'allMedia': _files
          .map((file) => {
                'path': file.path,
                'type': _videos.contains(file) ? 'video' : 'image'
              })
          .toList(),
      'taskContentItems': taskContentItemList,
      'timestamp': timestamp,
    };

    // 上传失败的文件（只把这些放进待上传，避免整包重来）
    final List<File> failedMedia = [];

    try {
      SmartDialog.showLoading(msg: '正在上传数据...');

      // 1. 分批并发上传图片和视频：失败只重传单个文件
      final uploadPointCode = currentPackagePoint['code']?.toString() ?? '';
      List<File> imageFiles = [];
      List<File> videoFiles = [];
      for (var file in _files) {
        File fileObj = File(file.path);
        if (_videos.contains(file)) {
          videoFiles.add(fileObj);
        } else {
          imageFiles.add(fileObj);
        }
      }

      if (imageFiles.isNotEmpty) {
        failedMedia.addAll(await ProductApi().uploadCertainPackageMedia(
          packageCode: uploadPointCode,
          files: imageFiles,
        ));
      }
      if (videoFiles.isNotEmpty) {
        failedMedia.addAll(await ProductApi().uploadCertainPackageMedia(
          packageCode: uploadPointCode,
          files: videoFiles,
          batchSize: 1,
          concurrency: 2,
        ));
      }
      if (failedMedia.isNotEmpty) {
        throw Exception('${failedMedia.length} 个文件上传失败');
      }

      // 媒体已全部上传成功，后续步骤失败重试时无需再传
      uploadItem['mediaUploaded'] = true;

      // 2. 保存作业项数据
      if (taskContentItemList.isNotEmpty) {
        var saveResult =
            await ProductApi().saveOrUpdateTaskContentItem(taskContentItemList);
        if (saveResult == null || (saveResult is List && saveResult.isEmpty)) {
          throw Exception('作业项数据保存失败');
        }
      }

      // 3. 完成包装
      final pointCode = currentPackagePoint['code']?.toString() ?? '';
      List<Map<String, dynamic>> completeParams = [
        {
          'code': pointCode,
          'completeTime': completeTime,
        }
      ];

      int finishResult =
          await ProductApi().finishCertainPackage(completeParams);
      if (finishResult != 200) {
        throw Exception('完成包装失败，返回码: $finishResult');
      }
      logger.i('[项点] finishCertainPackage 返回 200，开始后端状态验证 code=$pointCode');

      // ★关键：后端验证——finishCertainPackage 返回 200 不一定代表真的写入了数据库
      // （可能是网关返回假 200、后端内部事务回滚、异步写入延迟等）
      // 用 selectAll 立即查这条 code 的真实 complete 状态，确认后端真的标记完成
      bool verified = await _verifyCompletionOnServer(pointCode);
      if (!verified) {
        throw Exception('后端状态验证失败，code=$pointCode 未查到已完成记录');
      }

      // 所有步骤都成功并验证
      SmartDialog.dismiss();
      SmartDialog.showToast('数据上传成功');
      logger.i('数据上传成功并验证: ${currentPackagePoint['name']}');
      return true;
    } catch (e) {
      SmartDialog.dismiss();
      logger.w('数据上传失败，保存到本地待上传: $e');

      // 只有部分文件上传失败时，只保留失败文件，重试时不再重传已成功的文件
      if (failedMedia.isNotEmpty) {
        final failedPaths = failedMedia.map((f) => f.path).toSet();
        uploadItem['allMedia'] = (uploadItem['allMedia'] as List)
            .where((m) => m is Map && failedPaths.contains(m['path']))
            .toList();
        uploadItem['photos'] = (uploadItem['photos'] as List)
            .where((p) => failedPaths.contains(p))
            .toList();
        uploadItem['videos'] = (uploadItem['videos'] as List)
            .where((p) => failedPaths.contains(p))
            .toList();
      }

      try {
        setState(() {
          pendingUploadData.add(uploadItem);
        });
        pendingUploadData.sort((a, b) {
          int timestampA = a['timestamp'] ?? 0;
          int timestampB = b['timestamp'] ?? 0;
          return timestampA.compareTo(timestampB);
        });
        await _savePendingUploadData();
        SmartDialog.showToast('网络异常，数据已保存到待上传，请稍后重试');
        logger.i('数据已保存到本地待上传列表: ${currentPackagePoint['name']}');
      } catch (saveError) {
        logger.e('保存数据到本地失败: $saveError');
        SmartDialog.showToast('上传失败且保存本地失败，请重试');
      }
      return false;
    }
  }

  /// finishCertainPackage 之后用 selectAll 验证后端是否真的写入了 complete 状态
  /// 后端注解：3=已完成 / 5=放行 / 或有 completeTime 都算验证通过
  Future<bool> _verifyCompletionOnServer(String pointCode) async {
    if (pointCode.isEmpty) return false;
    final packageCode = widget.packageInfo?['code']?.toString() ?? '';
    if (packageCode.isEmpty) return false;
    try {
      // pageSize 比项点数略大即可，不要 500
      final pageSize = packagePoints.length + 10;
      final raw = await ProductApi().getTaskCertainPackageRaw(
        queryParametrs: {'packageCode': packageCode, 'pageNum': 1, 'pageSize': pageSize},
      );
      final rows = ProductApi.parseSelectAllRows(raw);
      final rowList = rows is List ? rows : const [];
      for (final row in rowList.whereType<Map>()) {
        if ((row['code']?.toString() ?? '') == pointCode) {
          final complete = row['complete'];
          final completeTime = row['completeTime']?.toString() ?? '';
          final v = complete is int
              ? complete
              : (complete is String ? int.tryParse(complete) : null);
          bool done = (v != null && (v == 3 || v == 5));
          if (!done && completeTime.isNotEmpty) done = true;
          logger.i('[项点验证] code=$pointCode complete=$complete completeTime=$completeTime 验证通过=$done');
          return done;
        }
      }
      logger.w('[项点验证] code=$pointCode 在后端 selectAll 中未找到，视为失败');
      return false;
    } catch (e) {
      logger.w('[项点验证] 验证请求异常: $e');
      // 验证本身失败（网络波动）→ 保守返回 false，走存本地重试流程
      return false;
    }
  }

  // ---------------------- 交互逻辑（可扩展） ----------------------
  void _reportJT6() {
    // 报JT6的业务逻辑（如提交数据、跳转页面）
    debugPrint('报JT6功能触发');
  }

// ... existing code ...
  _gotoSecondStation(List<Map<String, dynamic>> taskInstructContentList) {
    logger.i(taskInstructContentList);

    // 构建显示内容
    StringBuffer contentBuffer = StringBuffer();
    for (var i = 0; i < taskInstructContentList.length; i++) {
      final item = taskInstructContentList[i];
      final name = item['name'] ?? '无名称';
      final workContent = item['workContent'] ?? '无工作内容';

      contentBuffer.writeln('名称: $name');
      contentBuffer.writeln('工作内容: $workContent');
      if (i < taskInstructContentList.length - 1) {
        contentBuffer.writeln('-------------------');
      }
    }

    // 如果列表为空，显示提示信息
    if (taskInstructContentList.isEmpty) {
      contentBuffer.writeln('暂无作业内容');
    }

    // 使用WidgetsBinding.instance.addPostFrameCallback延迟显示弹窗
    WidgetsBinding.instance.addPostFrameCallback((_) {
      showDialog(
        context: context,
        builder: (BuildContext context) {
          return AlertDialog(
            title: const Text('作业内容'),
            content: SingleChildScrollView(
              child: Text(contentBuffer.toString()),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop();
                },
                child: const Text('确定'),
              ),
            ],
          );
        },
      );
    });
  }

  // void _takePhoto() async {
  //   // 调用相机采集照片（可结合image_picker库实现）
  //   debugPrint("拍照功能触发");

  //   final ImagePicker _picker = ImagePicker();
  //   final XFile? photo = await _picker.pickImage(
  //     source: ImageSource.camera,
  //     imageQuality: 80,
  //   );

  //   if (photo != null) {
  //     setState(() {
  //       _photos.add(photo.path);
  //       _files.add(photo);
  //     });
  //   }
  // }

  void _deletePhoto(XFile photo) {
    // 删除照片逻辑
    debugPrint('删除照片：$photo');
    setState(() {
      _files.remove(photo);
    });
  }

  void _gotoNextItem() {
    // 风险等级 A/B 必须拍照；C、D 无需拍照
    if (_needPhoto() && _files.isEmpty) {
      // 如果没有图片，显示提示信息并返回
      SmartDialog.showToast('请上传"必须采集"的照片');
      return;
    }
    // 进入下一项的业务逻辑（如校验照片、跳转步骤）
    upLoadFileList();
    saveContentItem();
    completePackage();
    // 将图片清空
    _files.clear();
    if (_currentIndex < packagePoints.length - 1) {
      // 如果还有下一项，则更新索引以显示下一项
      setState(() {
        _currentIndex++;
      });
    } else {
      debugPrint('已完成所有项');
      Navigator.pop(context, true);
    }
  }

  Future<void> upLoadFileList() async {
    try {
      List<File> files = _files.map((xFile) => File(xFile.path)).toList();
      // var r =
      await ProductApi().uploadCertainPackageImg(queryParametrs: {
        'certainPackageCodeList': currentPackagePoint['code'],
      }, imagedatas: files);
    } catch (e) {
      logger.e(e);
    }
  }

  Future<void> completePackage() async {
    try {
      List<Map<String, dynamic>> queryParameters = [];
      Map<String, dynamic> taskCertainPackageList = {
        'code': currentPackagePoint['code'],
        'completeTime':
            DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
      };
      queryParameters.add(taskCertainPackageList);
      var r = await ProductApi().finishCertainPackage(queryParameters);
      logger.i(r);
    } catch (e) {
      logger.e(e);
    }
  }

  //保存作业项数据
  Future<void> saveContentItem() async {
    try {
      var r =
          await ProductApi().saveOrUpdateTaskContentItem(taskContentItemList);
      logger.i(r);
    } catch (e) {
      logger.e(e);
    }
  }

  // ---------------------- 辅助方法：机车信息展示 ----------------------
  /// 构建机车基本信息区域
  Widget _buildTrainInfo() {
    return LocoInfoCard(locoInfo: widget.locoInfo);
  }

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
}
