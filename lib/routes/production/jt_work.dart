import 'package:jcjx_phone/routes/production/jt_startwork.dart';
import 'package:jcjx_phone/routes/production/jt28_search.dart';

import '../../index.dart';

//机统28作业列表
class JtWorkList extends StatefulWidget {
  final String trainNum;
  final String trainNumCode;
  final String typeName;
  final String typeCode;
  final String trainEntryCode;
  const JtWorkList(
      {Key? key,
      required this.trainNum,
      required this.trainNumCode,
      required this.typeName,
      required this.typeCode,
      required this.trainEntryCode})
      : super(key: key);
  @override
  State<JtWorkList> createState() => _JtShowPageState();
}

class _JtShowPageState extends State<JtWorkList> {
  late Map<String, dynamic> info = {};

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
  // 机统28信息
  late List<dynamic> sys28List = [];

  // 零件信息
  late Map<String, dynamic> faultPart = {};

  Permissions? permissions;

  late TextEditingController repairDetailsController = TextEditingController();

  late TextEditingController actualStartDateController =
      TextEditingController();

  late TextEditingController faultyPartController = TextEditingController();

  late TextEditingController mutualInspectorController =
      TextEditingController();

  late TextEditingController qualityInspectorController =
      TextEditingController();

  List<dynamic> faultPartList = [];

  List<Map<String, dynamic>> faultPartListInfo = [];

  // 当前选中的节点
  Map<String, dynamic>? selectedNode;

  //
  late Map<String, dynamic> faultInfo;

  late Map<int, String> status = {
    0: '待施修',
    1: '待派工',
    2: '待互检',
    3: '待专检',
    4: '已完成',
    5: '已放行',
    6: '已开工',
  };

  // 添加分页相关变量
  int pageNum = 1;
  int pageSize = 10;
  int total = 0;
  bool isLoading = false;

  // 领活/开工动作进行中，防止连点
  bool _actionBusy = false;

  String get _currentUserId =>
      (Global.profile.permissions?.user.userId ?? '').toString();

  bool _isMe(dynamic id) {
    if (id == null) return false;
    final value = id.toString().trim();
    return value.isNotEmpty && value == _currentUserId;
  }

  /// 是否已有施修人（含配属段处置 -1）
  bool _hasRepairPersonnel(Map<String, dynamic> item) =>
      (item['repairPersonnel'] ?? '').toString().trim().isNotEmpty;

  /// 是否已开工：实际开工时间非空，或细化状态为 65 已开工 / completeStatus=6
  bool _isStarted(Map<String, dynamic> item) {
    final startTime = item['actualRepairStartDate'];
    if (startTime != null) {
      final text = startTime.toString().trim();
      if (text.isNotEmpty && text != 'null') return true;
    }
    final dispatchStatus = item['dispatchStatus'];
    final dispatch = dispatchStatus is num
        ? dispatchStatus.toInt()
        : int.tryParse('${dispatchStatus ?? ''}');
    if (dispatch == 65) return true;
    final completeStatus = item['completeStatus'];
    final complete = completeStatus is num
        ? completeStatus.toInt()
        : int.tryParse('${completeStatus ?? ''}');
    return complete == 6;
  }

  String _repairPersonName(Map<String, dynamic> item) {
    final name = (item['repairPersonnelName'] ??
            item['repairName'] ??
            item['repairUserName'] ??
            '')
        .toString()
        .trim();
    return name;
  }

  /// 已完成/已放行等终态：只读，不再展示领活/开工/取消
  String? _finishedLabel(Map<String, dynamic> item) {
    final completeStatus = item['completeStatus'];
    final complete = completeStatus is num
        ? completeStatus.toInt()
        : int.tryParse('${completeStatus ?? ''}');
    if (complete == 4) return '已完成';
    if (complete == 5 || complete == 7) return '已放行';
    // 已提交互检/专检：施修作业已结束，不允许再继续作业
    if (complete == 2) return '待互检';
    if (complete == 3) return '待专检';
    final dispatchStatus = item['dispatchStatus'];
    final dispatch = dispatchStatus is num
        ? dispatchStatus.toInt()
        : int.tryParse('${dispatchStatus ?? ''}');
    if (dispatch == 70) return '待互检';
    if (dispatch == 80) return '待专检';
    if (dispatch == 90) return '已完成';
    if (dispatch == 95) return '已放行';
    return null;
  }

  /// 当前登录人是否可领活、开工或继续作业，用于列表置顶和操作按钮
  bool _canCurrentUserOperate(Map<String, dynamic> item) {
    if (_finishedLabel(item) != null) return false;
    return !_hasRepairPersonnel(item) || _isMe(item['repairPersonnel']);
  }

  /// 领活/取消领活接口逐条返回，优先取本条结果的 message
  String _claimResultText(BizResult result, String code,
      {String fallback = '领取成功'}) {
    if (result.ok) {
      final data = result.data;
      if (data is List) {
        for (final row in data) {
          if (row is Map && row['code']?.toString() == code) {
            final message = (row['message'] ?? '').toString().trim();
            if (message.isNotEmpty) return message;
            return row['success'] == true ? fallback : '操作失败';
          }
        }
      }
      return result.message.isNotEmpty ? result.message : fallback;
    }
    return result.toastText;
  }

  Future<void> _claimJt28(Map<String, dynamic> item) async {
    final code = item['code']?.toString() ?? '';
    if (code.isEmpty || _actionBusy) return;
    _actionBusy = true;
    SmartDialog.showLoading(msg: '领活中');
    try {
      final result = await ProductApi().claimJt28([code]);
      SmartDialog.dismiss(status: SmartStatus.loading);
      if (mounted) showToast(_claimResultText(result, code));
    } catch (e) {
      SmartDialog.dismiss(status: SmartStatus.loading);
      logger.e('[机统28领活] 失败: $e');
      if (mounted) showToast('领活失败，请稍后重试');
    } finally {
      _actionBusy = false;
      // 领活结果落库后立即刷新列表，界面同步为“待开工”
      if (mounted) await getInfo();
    }
  }

  Future<void> _cancelClaimJt28(Map<String, dynamic> item) async {
    if (_actionBusy) return;
    final code = item['code']?.toString() ?? '';
    if (code.isEmpty) return;
    // 已开工不允许取消（按钮本身不展示，这里再兜底一次）
    if (_isStarted(item)) {
      showToast('机统28已开工，无法取消领取');
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('提示'),
        content: const Text('确认取消领取该机统28？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    if (!mounted) return;
    _actionBusy = true;
    SmartDialog.showLoading(msg: '取消中');
    try {
      final result = await ProductApi().cancelClaimJt28([code]);
      SmartDialog.dismiss(status: SmartStatus.loading);
      if (mounted) showToast(_claimResultText(result, code, fallback: '取消成功'));
    } catch (e) {
      SmartDialog.dismiss(status: SmartStatus.loading);
      logger.e('[机统28取消领活] 失败: $e');
      if (mounted) showToast('取消领活失败，请稍后重试');
    } finally {
      _actionBusy = false;
      if (mounted) getInfo();
    }
  }

  /// 开工：未开工先调用 saveOrUpdate(completeStatus=6)，成功后进入处置页；
  /// 已由本人开工直接进入“继续作业”，不重复写开工时间。
  Future<void> _startJt28(Map<String, dynamic> item) async {
    final code = item['code']?.toString() ?? '';
    if (code.isEmpty || _actionBusy) return;
    // 施修人已是本人且已开工：直接继续作业；
    // 施修人为空的历史数据仍走一次开工接口，由后端完成自动认领
    if (_isStarted(item) && _isMe(item['repairPersonnel'])) {
      await _openDisposal(item);
      return;
    }
    _actionBusy = true;
    SmartDialog.showLoading(msg: '开工中');
    BizResult result;
    try {
      result = await ProductApi().startJt28Work(code);
    } catch (e) {
      SmartDialog.dismiss(status: SmartStatus.loading);
      _actionBusy = false;
      logger.e('[机统28开工] 失败: $e');
      if (mounted) showToast('开工失败，请稍后重试');
      return;
    }
    // 先关闭 loading 再判断，避免页面已销毁时重复操作 Overlay
    SmartDialog.dismiss(status: SmartStatus.loading);
    _actionBusy = false;
    if (!mounted) return;

    if (!result.ok) {
      // 后端开工偶发返回 E_T_S007 且 message 为空，但记录实际已开工；
      // 以刷新后的真实状态为准，避免误判失败。
      await getInfo();
      if (!mounted) return;
      final latest = _findItemByCode(code);
      if (latest != null && _isStarted(latest)) {
        showToast('开工成功');
        await _openDisposal(latest);
        return;
      }
      // 已被他人领取 / 已完成放行等，按后端原因提示
      showToast(result.message.trim().isNotEmpty
          ? result.message
          : '开工失败，请刷新后确认状态');
      return;
    }
    showToast(result.message.isNotEmpty ? result.message : '开工成功');
    // 刷新后重新取这条记录，保证进入处置页的数据与列表最新状态一致
    await getInfo();
    if (!mounted) return;
    await _openDisposal(_findItemByCode(code) ?? item);
  }

  /// 按编码取刷新后列表中的最新记录
  Map<String, dynamic>? _findItemByCode(String code) {
    for (final e in sys28List) {
      if (e is Map && e['code']?.toString() == code) {
        return Map<String, dynamic>.from(e);
      }
    }
    return null;
  }

  Future<void> _openDisposal(Map<String, dynamic> item) async {
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FaultDisposalPage(
            faultDescription: item['faultDescription'] ?? '',
            typeName: widget.typeName,
            trainEntryCode: widget.trainEntryCode,
            trainNum: widget.trainNum,
            repairScheme:
                item['maintenanceNotice'] ?? item['repairScheme'] ?? '',
            maintenanceNotice: item['maintenanceNotice']?.toString() ?? '',
            trainNumCode: widget.trainNumCode,
            typeCode: widget.typeCode,
            code: item['code'] ?? '',
            repairPicture: item['repairPicture'] ?? '',
            processMainNode: (item['processMainNode'] ??
                    item['processMainNodeName'] ??
                    item['repairMainNodeName'] ??
                    '')
                .toString(),
            scheduleNodeName: (item['scheduleNodeName'] ??
                    item['schedleNodeName'] ??
                    '')
                .toString(),
            mutualName: item['mutualName']?.toString() ?? '',
            specialName: item['specialName']?.toString() ?? ''),
      ),
    );
    if (mounted) getInfo();
  }

  //获取机统28信息
  Future<void> getInfo() async {
    setState(() {
      isLoading = true;
    });

    Map<String, dynamic> queryParameters = {
      'trainEntryCode': widget.trainEntryCode,
      // 机统28可见范围由后端按当前登录人计算：本人持有 / 本班组未结束 / 候选人含本人
      // userId 仅用于标识登录人，不再作为“只看本人”的过滤条件
      'userId': Global.profile.permissions?.user.userId,
    };
    logger.i(
        '[机统28作业] GET /tasks/locomotiveMaintenanceLogDO/getNeedToWorkJt28 params=$queryParameters');

    try {
      var r =
          await ProductApi().getNeedToWorkJt28(queryParametrs: queryParameters);
      logger.i(
          '[机统28作业] 返回 ${r is List ? r.length : r.runtimeType} 条');
      if (r is List && r.isNotEmpty && r.first is Map) {
        logger.i('[机统28作业][RAW_FIRST_ITEM] ${jsonEncode(r.first)}');
      }
      final rows = r is List
          ? r
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];
      // 当前人可处理的记录置顶，其余记录保持接口原有顺序
      final actionable = <Map<String, dynamic>>[];
      final readonly = <Map<String, dynamic>>[];
      for (final row in rows) {
        (_canCurrentUserOperate(row) ? actionable : readonly).add(row);
      }
      setState(() {
        sys28List = [...actionable, ...readonly];
        isLoading = false;
      });
    } catch (e) {
      logger.e('获取机统28信息失败: $e');
      setState(() {
        isLoading = false;
      });
      // 显示错误信息
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('获取数据失败')),
        );
      });
    }
  }

  @override
  void initState() {
    //初始化动力类型
    getDynamicType();

    // // ✅ 初始化施修情况控制器
    repairDetailsController = TextEditingController();

    // // 初始化分页相关变量
    pageNum = 1;
    pageSize = 10;
    total = 0;
    isLoading = false;

    // // 初始化时加载第一页数据
    // WidgetsBinding.instance.addPostFrameCallback((_) {
    getInfo();
    // });

    super.initState();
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
        dynamciTypeSelected['code'] = dynamicTypeList[0]['code'];
        dynamciTypeSelected['name'] = dynamicTypeList[0]['name'];
        getJcType();
        logger.i(permissions);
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

  Future<void> getFaultPart() async {
    try {
      Map<String, dynamic> queryParameters = {
        'typeCode': jcTypeListSelected['code'],
        'pageNum': 0,
        'pageSize': 0,
        'name': faultyPartController.text,
      };
      logger.i(queryParameters);
      var r = await ProductApi().getFaultPart(queryParameters);
      if (mounted) {
        setState(() {
          //将List<dynamic>转换为List<Map<String, dynamic>>
          faultPartListInfo = (r['rows'] as List)
              .map((item) => item as Map<String, dynamic>)
              .toList();
        });
      }
    } catch (e, stackTrace) {
      logger.e('getFaultPart 方法中发生异常: $e\n堆栈信息: $stackTrace');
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
      if (mounted) {
        setState(() {
          trainNumCodeList = r.toMapList();
        });
      }
    } catch (e, stackTrace) {
      logger.e('getTrainNumCodeList 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  //获取互检专检人员信息
  void getUserList() async {
    try {
      Map<String, dynamic> queryParameters = {
        'configNodeCode': jcTypeListSelected['code'],
        'riskLevel': faultInfo['riskLevel'],
        'team': 100
      };
      logger.i(queryParameters);
      // var r = await ProductApi().getCheckPerson(queryParameters);
      if (mounted) {
        setState(() {});
      }
    } catch (e, stackTrace) {
      logger.e('getTrainInfo 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('机统28作业'),
      ),
      body: _buildBody(),
    );
  }

  /// 构建美化状态卡片
  Widget _buildStatusBadge(int? statusCode) {
    String statusText = '';
    Color bgColor = Colors.grey;
    const textColor = Colors.white;

    // 优先匹配派工状态(10-95)，与机统28实际派工界面一致
    const dispatchText = <int, String>{
      10: '待技术科修程',
      20: '待安指派工',
      30: '待技术员修程',
      40: '待车间派工',
      50: '待领活',
      60: '待开工',
      65: '已开工',
      70: '待互检',
      80: '待专检',
      90: '已完成',
      95: '已放行',
    };
    const dispatchColor = <int, Color>{
      10: Color(0xFFD97706),
      20: Color(0xFFB45309),
      30: Color(0xFFEA580C),
      40: Color(0xFF0D9488),
      50: Color(0xFF14B8A6),
      60: Color(0xFFC2410C),
      65: Color(0xFF2563EB),
      70: Color(0xFF7C3AED),
      80: Color(0xFFDB2777),
      90: Color(0xFF16A34A),
      95: Color(0xFF059669),
    };

    if (statusCode != null && dispatchText.containsKey(statusCode)) {
      statusText = dispatchText[statusCode]!;
      bgColor = dispatchColor[statusCode]!;
    } else if (statusCode != null && status[statusCode] != null) {
      statusText = status[statusCode]!;
      // 根据状态设置不同颜色
      switch (statusCode) {
        case 0: // 待施修
          bgColor = Colors.orangeAccent;
          break;
        case 1: // 待派工
          bgColor = Colors.blueAccent;
          break;
        case 2: // 待互检
          bgColor = Colors.purpleAccent;
          break;
        case 3: // 待专检
          bgColor = Colors.indigoAccent;
          break;
        case 4: // 已完成
          bgColor = Colors.green;
          break;
        case 5: // 已放行
          bgColor = Colors.teal;
          break;
        case 6: // 已开工
          bgColor = Colors.lightBlue;
          break;
        default:
          bgColor = Colors.grey;
      }
    } else {
      statusText = '未知状态';
      bgColor = Colors.grey;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: bgColor.withOpacity(0.3),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        statusText,
        style: TextStyle(
          color: textColor,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildBody() {
    return Container(
      width: MediaQuery.of(context).size.width,
      height: MediaQuery.of(context).size.height,
      decoration: const BoxDecoration(color: Colors.white),
      child: ListView(
        children: <Widget>[
          Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: <Widget>[
              // ZjcFormSelectCell(
              //   title: "动力类型",
              //   text: dynamciTypeSelected["name"],
              //   hintText: "请选择",
              //   showRedStar: true,
              //   clickCallBack: () {
              //     if (dynamicTypeList.isEmpty) {
              //       showToast("无动力类型选择");
              //     } else {
              //       ZjcCascadeTreePicker.show(
              //         context,
              //         data: dynamicTypeList,
              //         labelKey: 'name',
              //         valueKey: 'code',
              //         childrenKey: 'children',
              //         title: "选择动力类型",
              //         clickCallBack: (selectItem, selectArr) {
              //           logger.i(selectArr);
              //           setState(() {
              //             dynamciTypeSelected["code"] = selectItem["code"];
              //             dynamciTypeSelected["name"] = selectItem["name"];
              //             getJcType();
              //           });
              //         },
              //       );
              //     }
              //   },
              // ),
              // 顶部机型/车号不再展示（由检修作业页面带入的机车确定）
              // 添加分页信息显示和控制
              // if (total > 0)
              //   Padding(
              //     padding: const EdgeInsets.all(8.0),
              //     child: Row(
              //       mainAxisAlignment: MainAxisAlignment.spaceBetween,
              //       children: [
              //         Text('共 $total 条记录'),
              //         Text('第 $pageNum / ${((total - 1) ~/ pageSize) + 1} 页'),
              //       ],
              //     ),
              //   ),
              // //展示列表信息
              // if (isLoading)
              //   const Center(child: CircularProgressIndicator())
              if (sys28List.isNotEmpty)
                Column(
                  children: [
                    ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: sys28List.length,
                      itemBuilder: (context, index) {
                        Map<String, dynamic> item = sys28List[index];
                        final rawDispatchStatus = item['dispatchStatus'];
                        final dispatchStatus = rawDispatchStatus is num
                            ? rawDispatchStatus.toInt()
                            : int.tryParse('${rawDispatchStatus ?? ''}');
                        // 待领活状态仍需区分：已指派施修人可直接开工，未指派才需领活
                        final waitingClaim = dispatchStatus == 50;
                        final hasRepairPersonnel = _hasRepairPersonnel(item);
                        final mine = _isMe(item['repairPersonnel']);
                        final started = _isStarted(item);
                        final holderName = _repairPersonName(item);
                        final finishedLabel = _finishedLabel(item);
                        // 施修人为空：领活；已指派本人：直接开工/继续作业
                        // 待开工且本人已领活：可取消领活；他人已持有或已结束：只读
                        final canOperate = _canCurrentUserOperate(item);
                        final canStartWork = canOperate && mine;
                        return Jt28StartWorkListItem(
                          item: item,
                          statusMap: status,
                          buildStatusBadge: _buildStatusBadge,
                          showAction: canOperate,
                          startWorkButtonText: started ? '继续作业' : '开工',
                          disabledActionText: canOperate
                              ? null
                              : (finishedLabel ??
                                  '已被${holderName.isNotEmpty ? holderName : '他人'}领取'),
                          onViewMedia: item['repairPicture'] != null &&
                                  item['repairPicture'].toString().isNotEmpty
                              ? () {
                                  PhotoPreviewDialog.show(
                                      context,
                                      item['repairPicture'] ?? '',
                                      ProductApi().getFaultVideoAndImage);
                                }
                              : null,
                          onClaim: canOperate && !hasRepairPersonnel
                              ? () => _claimJt28(item)
                              : null,
                          onCancelClaim:
                              canOperate && mine && !started && !waitingClaim
                                  ? () => _cancelClaimJt28(item)
                                  : null,
                          onStartWork: canStartWork
                              ? () async {
                                  await _startJt28(item);
                                }
                              : null,
                        );
                      },
                    ),
                    // 分页控制按钮
                    if (total > pageSize)
                      Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            ElevatedButton(
                              onPressed: pageNum <= 1
                                  ? null
                                  : () {
                                      setState(() {
                                        pageNum = 1;
                                      });
                                      getInfo();
                                    },
                              child: const Text('首页'),
                            ),
                            ElevatedButton(
                              onPressed: pageNum <= 1
                                  ? null
                                  : () {
                                      setState(() {
                                        pageNum--;
                                      });
                                      getInfo();
                                    },
                              child: const Text('上一页'),
                            ),
                            ElevatedButton(
                              onPressed:
                                  pageNum >= ((total - 1) ~/ pageSize) + 1
                                      ? null
                                      : () {
                                          setState(() {
                                            pageNum++;
                                          });
                                          getInfo();
                                        },
                              child: const Text('下一页'),
                            ),
                            ElevatedButton(
                              onPressed: pageNum >=
                                      ((total - 1) ~/ pageSize) + 1
                                  ? null
                                  : () {
                                      setState(() {
                                        pageNum = ((total - 1) ~/ pageSize) + 1;
                                      });
                                      getInfo();
                                    },
                              child: const Text('末页'),
                            ),
                          ],
                        ),
                      ),
                  ],
                )
              else if (!isLoading)
                const Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Text(
                    '暂无数据',
                    style: TextStyle(fontSize: 16, color: Colors.grey),
                  ),
                )
            ],
          ),
        ],
      ),
    );
  }
}
