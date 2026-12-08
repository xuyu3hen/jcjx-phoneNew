import 'package:intl/intl.dart';

import '../../index.dart';
import 'repair_train.dart';

//待范围作业
class PackagePartInfo extends StatefulWidget {
  //机车信息
  final Map<String, dynamic>? locoInfo;
  // 分包作业项信息
  final List<Map<String, dynamic>> taskInstructContentList;
  // 父作业包信息：用于校验是否已领活（领活是开工的硬前置）
  final Map<String, dynamic>? parentPackage;

  const PackagePartInfo({
    Key? key,
    this.locoInfo,
    required this.taskInstructContentList,
    this.parentPackage,
  }) : super(key: key);
  @override
  State<PackagePartInfo> createState() => _PackagePartInfoState();
}

class _PackagePartInfoState extends State<PackagePartInfo> {
  var logger = AppLogger.logger;

  List<Map<String, dynamic>> packageList = [];

  @override
  void initState() {
    super.initState();
    // 不要 print 整个项点列表：内容可能很大，字符串化会拖慢分包页打开
    AppLogger.logger.i(
        '[分包] 打开父包=${widget.parentPackage?['code']} 项点=${widget.taskInstructContentList.length}');
  }

  @override
  Widget build(BuildContext context) {
    return InspectionPackagePage(
      locoInfo: widget.locoInfo,
      packageList: widget.taskInstructContentList,
      parentPackage: widget.parentPackage,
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
  final Map<String, dynamic>? parentPackage;
  const InspectionPackagePage(
      {super.key,
      this.locoInfo,
      required this.packageList,
      this.parentPackage});

  @override
  State<InspectionPackagePage> createState() => _InspectionPackagePageState();
}

class _InspectionPackagePageState extends State<InspectionPackagePage> {
  List<Map<String, dynamic>> packageListUse = [];
  /// 是否正在后台刷新（不再用全屏转圈遮挡整个列表，首帧先渲染父包带过来的数据）
  bool _refreshing = false;
  var logger = AppLogger.logger;

  /// 上次已知的作业项状态，接口慢或瞬时返回 0 时沿用，避免「待互检」闪成未完成
  final Map<String, Map<String, dynamic>> _knownRows = {};

  /// 正在开工的作业项 code，避免连点重复提交
  String _startingCode = '';

  @override
  void initState() {
    super.initState();
    // 进过分包页即视为已进入作业流程：父作业包不再允许取消领活
    final parentCode = (widget.parentPackage?['code'] ?? '').toString();
    if (parentCode.isNotEmpty) {
      Global.packageClaimLockedCodes.add(parentCode);
    }
    packageListUse = widget.packageList;
    getCertainPackage();
  }

  Future<void> getCertainPackage() async {
    if (!mounted) return;
    if (widget.packageList.isEmpty) {
      setState(() {
        packageListUse = const [];
        _refreshing = false;
      });
      return;
    }
    setState(() => _refreshing = true);
    Map<String, dynamic> params = {
      'packageCode': widget.packageList[0]['packageCode'],
      'pageSize': 0,
      'pageNum': 0
    };
    var certainPackageList =
        await ProductApi().getTaskCertainPackage(queryParametrs: params);
    if (mounted) {
      setState(() {
        //将List<dynamic>转换为List<Map<String, dynamic>>
        final rows = certainPackageList is List ? certainPackageList : const [];
        packageListUse = rows
            .whereType<Map>()
            .map((item) => _mergeWithKnown(Map<String, dynamic>.from(item)))
            .toList();
        _refreshing = false;
        logger.i('[分包] 作业项数=${packageListUse.length} 状态='
            '${packageListUse.take(10).map((e) => "${e['code']}:${e['complete']}(${e['complete'].runtimeType})").toList()}');
        // 打印未识别状态，便于排查线上“做完了但什么都不显示”
        final unknown = packageListUse
            .where((e) {
              final flag = _completeFlag(e);
              return !_isCompleted(e) &&
                  flag != '0' &&
                  flag != '4' &&
                  flag != '6';
            })
            .map((e) =>
                '${e['code']}(complete=${e['complete']}, completeTime=${e['completeTime']})')
            .take(10)
            .toList();
        if (unknown.isNotEmpty) {
          logger.w('[分包] 未识别状态作业项=$unknown');
        }
      });
      // 分包页每次拉到最新状态后，立即把进度回写给父作业包，
      // 这样返回列表时不需要退出重进即可看到 completeCount/total 变化
      _syncParentProgress();
    }
  }

  /// 把当前分包下的完成项数回写到父作业包（父页面与这里共享同一个 Map 引用）
  void _syncParentProgress() {
    final parent = widget.parentPackage;
    if (parent == null || packageListUse.isEmpty) return;
    final total = packageListUse.length;
    final completed = packageListUse.where(_isCompleted).length;
    parent['total'] = total;
    parent['completeCount'] = completed;
    parent['progress'] = total == 0 ? 0.0 : completed / total;
    logger.i('[分包] 回写父包进度 completed=$completed/$total '
        'package=${parent['code']}');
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
        title: const Text('检修作业-作业包分包'),
        backgroundColor: Colors.white,
        elevation: 1,
      ),
      body: Column(
        children: [
          // 后台刷新中的小进度条，提示"正在同步最新状态"，但不遮挡已渲染的列表
          if (_refreshing)
            const LinearProgressIndicator(
              minHeight: 2,
              backgroundColor: Colors.transparent,
              valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. 机车基本信息
                  _buildTrainInfo(),
                  const SizedBox(height: 16),
                  // 父包未领活提示：领活是开工的硬前置
                  if (!_parentClaimedByMe()) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF4E5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFF59E0B)),
                      ),
                      child: const Text(
                        '该作业包尚未领取，请返回作业包列表领取主修/辅修后再开工',
                        style: TextStyle(fontSize: 13, color: Color(0xFF92400E)),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  // 2. 作业项列表（父包带过来的首帧数据立即可见，后台同步回来后再刷新）
                  ...packageListUse.map((task) => _buildTaskItem(task)).toList(),
                ],
              ),
            ),
          ),
        ],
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
              '${widget.locoInfo?['typeName'] ?? ''} ${widget.locoInfo?['trainNum'] ?? ''}',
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

  /// 查看作业项详情：与检修作业「查看」一致，只读翻阅已做完的项点数据和图片。
  /// 项点页需要「作业包 + taskCertainPackageList」，这里用当前作业项组包，
  /// 并优先取作业包列表里带完整作业内容的同名项点。
  Future<void> _viewTaskDetail(Map<String, dynamic> task) async {
    final pkg = widget.packageList.isNotEmpty
        ? widget.packageList.first
        : const <String, dynamic>{};
    final code = (task['code'] ?? '').toString();
    var point = Map<String, dynamic>.from(task);
    final rawPoints = pkg['taskCertainPackageList'];
    if (rawPoints is List) {
      for (final p in rawPoints.whereType<Map>()) {
        if ((p['code'] ?? '').toString() == code) {
          point = Map<String, dynamic>.from(p);
          break;
        }
      }
    }
    final info = Map<String, dynamic>.from(pkg)
      ..['taskCertainPackageList'] = <Map<String, dynamic>>[point];
    logger.i('[分包] 查看作业项: code=$code name=${task['name']} '
        '项点内容=${point['taskInstructContentList'] is List ? (point['taskInstructContentList'] as List).length : 0}');

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => InspectionVertexPage(
          locoInfo: widget.locoInfo,
          packageInfo: info,
          count: 0,
          index: 0,
          readOnly: true,
        ),
      ),
    );
    if (mounted) await getCertainPackage();
  }

  static const List<String> _executorKeys = [
    'executorName',
    'executeUserName',
    'executeUser',
    'operatorName',
    'operator',
    'submitUserName',
    'submitUser',
    'repairerName',
    'repairer',
    'realName',
    'userName',
    'nickName',
    'createByName',
    'updateByName',
    'chiefRepairName',
  ];

  /// 合并历史状态：接口慢或瞬时返回 0/空时，沿用上次已知的状态与完成信息，
  /// 避免「待互检」在刷新时闪成未完成
  Map<String, dynamic> _mergeWithKnown(Map<String, dynamic> row) {
    final code = (row['code'] ?? '').toString();
    if (code.isEmpty) return row;
    final flag = _completeFlag(row);
    final known = _knownRows[code];
    final knownFlag = known == null ? '' : _completeFlag(known);
    if (flag.isNotEmpty && flag != '0') {
      _knownRows[code] = Map<String, dynamic>.from(row);
      return row;
    }
    if (known != null && knownFlag.isNotEmpty && knownFlag != '0') {
      final merged = Map<String, dynamic>.from(row);
      merged['complete'] = known['complete'];
      final time = (merged['completeTime'] ?? '').toString().trim();
      if (time.isEmpty || time == 'null') {
        merged['completeTime'] = known['completeTime'];
      }
      for (final key in _executorKeys) {
        if ((merged[key] ?? '').toString().trim().isEmpty &&
            known[key] != null) {
          merged[key] = known[key];
        }
      }
      return merged;
    }
    _knownRows[code] = Map<String, dynamic>.from(row);
    return row;
  }

  String _executorOf(Map<String, dynamic> row) {
    for (final key in _executorKeys) {
      final v = (row[key] ?? '').toString().trim();
      if (v.isNotEmpty && v != 'null') return v;
    }
    return '';
  }

  String _fmtCompleteTime(dynamic value) {
    final s = (value ?? '').toString().trim();
    if (s.isEmpty || s == 'null') return '';
    final dt = DateTime.tryParse(s);
    if (dt == null) return s;
    return DateFormat('yyyy-MM-dd HH:mm').format(dt);
  }

  /// 执行人、完成时间各占一行，完整展示不省略
  List<Widget> _completionLines(Map<String, dynamic> task) {
    final executor = _executorOf(task);
    final time = _fmtCompleteTime(task['completeTime']);
    return [
      if (executor.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            '执行人：$executor',
            style: const TextStyle(fontSize: 11, color: Colors.black45),
          ),
        ),
      if (time.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            '完成时间：$time',
            style: const TextStyle(fontSize: 11, color: Colors.black45),
          ),
        ),
    ];
  }

  // 构建单个作业项（如车内2、车底）
  Widget _buildTaskItem(Map<String, dynamic> task) {
    final completeFlag = _completeFlag(task);
    final isCompleted = _isCompleted(task);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey[300]!),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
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
                  // 名称 + 进度（如“车内2 0/16”）
                  Text(
                    "${task['name']}",
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (isCompleted || completeFlag == '4')
                    ..._completionLines(task),
                  if (!isCompleted &&
                      completeFlag == '6' &&
                      _fmtCompleteTime(task['startTime']).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '开工时间：${_fmtCompleteTime(task['startTime'])}',
                        style: const TextStyle(
                            fontSize: 11, color: Colors.black45),
                      ),
                    ),

                  // 进度条
                ],
              ),
            ),
            // 开工按钮
            const SizedBox(width: 12),

            // 开工按钮 - 仅在任务未完成、父包已领活且为本人任务时显示
            if (!isCompleted && completeFlag == '0' && _canStartItem(task))
              ElevatedButton(
                onPressed: _startingCode.isNotEmpty
                    ? null
                    : () async {
                        final code = (task['code'] ?? '').toString();
                        setState(() {
                          _startingCode = code;
                        });
                        try {
                          Map<String, dynamic> queryParametrs =
                              _buildStartWorkPayload(task);
                          final result = await ProductApi()
                              .startCertainPackageWork(queryParametrs);
                          if (!mounted) return;
                          if (!result.ok) {
                            SmartDialog.showToast(result.toastText);
                            // 并发下他人先开工，后端返回「已由XX开工，仅可查看」，
                            // 刷新列表让本项点切到查看态
                            if (mounted) getCertainPackage();
                            return;
                          }
                          var navResult = await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => InspectionVertexOnePage(
                                locoInfo: widget.locoInfo,
                                packageInfo: task,
                              ),
                            ),
                          );
                          // 检查多种可能的返回值
                          if (navResult == true || navResult == null) {
                            // 刷新数据，null表示页面被直接关闭
                            await getCertainPackage();
                          }
                        } finally {
                          if (mounted) {
                            setState(() {
                              _startingCode = '';
                            });
                          }
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green, // 背景色设为绿色
                  foregroundColor: Colors.white, // 文字颜色设为白色
                ),
                child: Text(_startingCode.isEmpty ? '开工' : '开工中...'),
              )
            // 父包或本项点已被他人实际开工：仅可查看（不显示开工/继续）
            else if (!isCompleted &&
                (_parentActualIsOther() || _itemActualIsOther(task)))
              SizedBox(
                height: 30,
                child: OutlinedButton.icon(
                  onPressed: () => _viewTaskDetail(task),
                  icon: const Icon(Icons.visibility, size: 14),
                  label:
                      const Text('查看', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              )
            else if (!isCompleted && completeFlag == '6')
              ElevatedButton(
                onPressed: () async {
                  // task['startTime'] = DateTime.now().toString();
                  // Map<String, dynamic> queryParametrs = task;
                  // await ProductApi().startCertainPackageWork(queryParametrs);
                  var result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => InspectionVertexOnePage(
                        locoInfo: widget.locoInfo,
                        packageInfo: task,
                      ),
                    ),
                  );
                  // 检查多种可能的返回值
                  if (result == true || result == null) {
                    // 刷新数据，null表示页面被直接关闭
                    await getCertainPackage();
                    if (result == true) {}
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green, // 背景色设为绿色
                  foregroundColor: Colors.white, // 文字颜色设为白色
                ),
                child: const Text('继续作业'),
              )
            else
              // 状态徽标 + 正下方的查看入口
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _buildCompleteBadge(completeFlag),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 28,
                    child: OutlinedButton.icon(
                      onPressed: () => _viewTaskDetail(task),
                      icon: const Icon(Icons.visibility, size: 14),
                      label:
                          const Text('查看', style: TextStyle(fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ),
                ],
              ),
            const SizedBox(width: 12),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 兼容后端 complete 返回字符串/数字/布尔的差异，统一成 '0'/'1'/'6'
  String _completeFlag(Map<String, dynamic> task) {
    final raw = task['complete'];
    if (raw == null) return '';
    if (raw is bool) return raw ? '1' : '0';
    return raw.toString();
  }

  /// 是否已完成现场作业：
  /// 0=未开工、6=已开工 一律不算完成（即使后端回写了 completeTime）；
  /// 1=待互检、2=待专检、3=已完成、5=已放行 说明现场作业已做完；
  /// 4=异常 不算完成；状态缺失时才用 completeTime 兜底。
  bool _isCompleted(Map<String, dynamic> task) {
    final flag = _completeFlag(task);
    switch (flag) {
      case '1':
      case '2':
      case '3':
      case '5':
        return true;
      case '0':
      case '4':
      case '6':
        return false;
    }
    final completeTime = (task['completeTime'] ?? '').toString().trim();
    return completeTime.isNotEmpty && completeTime != 'null';
  }

  /// 已完成/待互检/待专检/异常/已放行的状态标识（按范围作业同一套口径）
  Widget _buildCompleteBadge(String flag) {
    String text;
    Color color;
    IconData icon;
    switch (flag) {
      case '0':
        text = '未开工';
        color = const Color(0xFF94A3B8);
        icon = Icons.schedule;
        break;
      case '1':
        text = '待互检';
        color = const Color(0xFFF59E0B);
        icon = Icons.hourglass_top;
        break;
      case '2':
        text = '待专检';
        color = const Color(0xFFF59E0B);
        icon = Icons.hourglass_top;
        break;
      case '4':
        text = '异常';
        color = const Color(0xFFEF4444);
        icon = Icons.error_outline;
        break;
      case '5':
        text = '已放行';
        color = const Color(0xFF10B981);
        icon = Icons.check_circle;
        break;
      case '6':
        text = '已开工';
        color = const Color(0xFF2563EB);
        icon = Icons.play_circle_outline;
        break;
      case '3':
        text = '已完成';
        color = Colors.green;
        icon = Icons.check_circle;
        break;
      default:
        text = '已完成';
        color = Colors.green;
        icon = Icons.check_circle;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  /// 当前登录人 id
  String _currentUserId() =>
      (Global.profile.permissions?.user.userId ?? '').toString();

  bool _isMeId(dynamic id) {
    final uid = _currentUserId();
    return uid.isNotEmpty && id != null && id.toString() == uid;
  }

  /// 实际施修人 id（后端开工时原子写入）
  String _actualExecutorId(Map<String, dynamic> task) =>
      (task['actualExecutorId'] ?? '').toString().trim();

  String _parentActualExecutorId() =>
      (widget.parentPackage?['actualExecutorId'] ?? '').toString().trim();

  bool _parentHasActual() => _parentActualExecutorId().isNotEmpty;

  bool _parentActualIsMe() {
    final id = _parentActualExecutorId();
    return id.isNotEmpty && _isMeId(id);
  }

  /// 父包已被他人实际开工：本人只能查看
  bool _parentActualIsOther() =>
      _parentHasActual() && !_parentActualIsMe();

  /// 本项点已被他人实际开工
  bool _itemActualIsOther(Map<String, dynamic> task) {
    final id = _actualExecutorId(task);
    return id.isNotEmpty && !_isMeId(id);
  }

  /// 父作业包是否已由当前人领取（领活是分包开工的硬前置）
  bool _parentClaimedByMe() {
    final pkg = widget.parentPackage;
    if (pkg == null) return true; // 无父包信息时不额外拦截，兼容旧入口
    final uid = _currentUserId();
    if (uid.isEmpty) return true;
    return (pkg['executorId']?.toString() == uid) ||
        (pkg['assistantId']?.toString() == uid);
  }

  /// 作业项是否可开工：父包已领活、父包未被他人实际开工、
  /// 本项点未被他人开工，且项点执行人为空或本人
  bool _canStartItem(Map<String, dynamic> task) {
    if (!_parentClaimedByMe()) return false;
    if (_parentActualIsOther()) return false;
    if (_itemActualIsOther(task)) return false;
    // 注意：这里不再校验项点 executorId 是否等于本人。
    // 原因：后端答复明确 executorId 保持为「计划/派工执行人」，actualExecutorId 才是「实际施修人」。
    // 辅修只要领了父包辅修角色，任何项点都能调开工接口；
    // 后端用 ACTUAL_EXECUTOR_ID IS NULL 原子认领保证并发安全，
    // 前端不应在项点级再用 executorId 拦辅修。
    return true;
  }

  /// 开工接口只传必要字段：剔除作业项/作业内容/数据项等大集合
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

class InspectionVertexOnePage extends StatefulWidget {
  final Map<String, dynamic>? packageInfo;
  final Map<String, dynamic>? locoInfo;

  const InspectionVertexOnePage(
      {super.key, required this.packageInfo, required this.locoInfo});

  @override
  State<InspectionVertexOnePage> createState() =>
      _InspectionVertexOnePageState();
}

class _InspectionVertexOnePageState extends State<InspectionVertexOnePage> {
  // 模拟已采集的照片（可扩展为文件路径列表）
  var logger = AppLogger.logger;

  final List<String> _photos = ['photo_1']; // 示例：存储照片标识
  //展示照片文件
  final List<XFile> _files = [];
  final List<XFile> _videos = []; // 存储视频文件
  int _currentIndex = 0;

  Map<String, dynamic>? currentPackage;

  //作业项点内容
  List<Map<String, dynamic>> packagePoints = [];

  Map<String, dynamic> currentPackagePoint = {};

  List<Map<String, dynamic>> taskContentItemList = [];

  List<Map<String, dynamic>> taskInstructContentList = [];

  @override
  void initState() {
    super.initState();
    List<Map<String, dynamic>> list = [];
    if (widget.packageInfo != null) {
      list.add(widget.packageInfo!);
    }
    packagePoints = list;
    _loadTaskContentItems();

    logger.i(packagePoints);
  }

  void _loadTaskContentItems() {
    // 清空之前的数据
    taskContentItemList.clear();

    // 只在初始化时加载数据
    if (packagePoints.isNotEmpty && _currentIndex < packagePoints.length) {
      currentPackagePoint = packagePoints[_currentIndex];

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

  @override
  Widget build(BuildContext context) {
    int number = packagePoints.length;

    if (packagePoints.isNotEmpty) {
      if (_currentIndex < packagePoints.length) {
        currentPackagePoint = packagePoints[_currentIndex];
      }
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => Navigator.pop(context, true),
        ),
        title: const Text('检修作业-项点'),
        backgroundColor: Colors.white,
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 12, top: 8, bottom: 8),
            child: ElevatedButton.icon(
              onPressed: _reportJT6,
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
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. 机车基本信息
            _buildTrainInfo(),
            const SizedBox(height: 16),

            // 2. 整备进度条
            LinearProgressIndicator(
              value: (_currentIndex + 1) / number,
              color: Colors.green,
              backgroundColor: Colors.grey[300],
              minHeight: 8,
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
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          currentPackagePoint['name']?.toString() ?? '未知项点',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (_currentRiskLevel().isNotEmpty) ...[
                        const SizedBox(width: 8),
                        _buildRiskLevelBadge(_currentRiskLevel()),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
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
              color: Colors.grey[300],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 标题行：必须采集 + 拍照按钮
                  Row(
                    children: [
                      Text(
                        _needPhoto() ? '必须采集' : '按需采集',
                        style: TextStyle(
                          color: _needPhoto() ? Colors.red : Colors.grey[700],
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: _pickMedia, // 拍照/录像（微信风格相机）
                        icon: const Icon(
                          Icons.camera_alt,
                          color: Colors.blue,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // 照片/视频列表
                  if (_files.isNotEmpty)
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
                        subtitle: TextField(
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

            // 6. 进入下一项按钮
            SizedBox(
              width: double.infinity,
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      // 风险等级 A/B 必须拍照才能进入下一项；C、D 可直接下一步
                      onPressed: _needPhoto() && _files.isEmpty
                          ? null
                          : () async {
                              // 完成所有操作后返回成功结果
                              await upLoadFileList();
                              await saveContentItem();
                              await completePackage();
                              // 将图片清空
                              _files.clear();
                              if (_currentIndex < packagePoints.length - 1) {
                                // 如果还有下一项，则更新索引以显示下一项
                                setState(() {
                                  _currentIndex++;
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
                      child: _currentIndex < (packagePoints.length) - 1
                          ? const Text('进入下一项')
                          : const Text('完成'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------- 交互逻辑（可扩展） ----------------------
  void _reportJT6() {
    // 报机统28 → 进入 机统28-提报（普通版 Vehicle28Form = submit_28.dart）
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
  }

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

  void _pickMedia() async {
    // 直接打开微信风格相机：短按拍照、长按录像
    final result = await ZjcCommonUtils.openWechatCamera(
      context,
      maxRecordDuration: const Duration(minutes: 1),
    );
    if (result == null || !mounted) return;
    final XFile file = result['file'];
    final bool isVideo = result['isVideo'];
    setState(() {
      _files.add(file);
      if (isVideo) {
        _videos.add(file);
      } else {
        _photos.add(file.path);
      }
    });
  }

  void _deleteMedia(XFile media) {
    setState(() {
      _files.remove(media);
      _photos.remove(media.path);
      _videos.remove(media);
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
      logger.i(currentPackagePoint['code']);
      // var r = await ProductApi().uploadCertainPackageImg(queryParametrs: {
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
    final timeFormat = DateFormat('yyyy-MM-dd HH:mm:ss');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '${widget.locoInfo?['typeName'] ?? ''} ${widget.locoInfo?['trainNum'] ?? ''}',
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
            value: widget.locoInfo?['stopPlace'] != 'null-null'
                ? (widget.locoInfo?['stopPlace'] ?? '无')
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
