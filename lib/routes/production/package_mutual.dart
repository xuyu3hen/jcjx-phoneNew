
import 'package:jcjx_phone/routes/production/package_mutual_deal.dart';

import '../../index.dart';

//范围作业互检
class MutualPackageList extends StatefulWidget {
  final String trainNum;
  final String trainNumCode;
  final String typeName;
  final String typeCode;
  final String trainEntryCode;
  const MutualPackageList(
      {Key? key,
      required this.trainNum,
      required this.trainNumCode,
      required this.typeName,
      required this.typeCode,
      required this.trainEntryCode})
      : super(key: key);
  @override
  State<MutualPackageList> createState() => _JtShowPageState();
}

class _JtShowPageState extends State<MutualPackageList> {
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

  // 添加分页相关变量
  int pageNum = 1;
  int pageSize = 10;
  int total = 0;
  bool isLoading = false;

  //获取机统28信息
  void getInfo() async {
    setState(() {
      isLoading = true;
    });

    Map<String, dynamic> queryParameters = {
      'pageNum': pageNum,
      'pageSize': pageSize,
      'completeStatus': 2,
      'trainEntryCode': widget.trainEntryCode,
      'mutualName': Global.profile.permissions?.user.nickName,
      // 'status': 0
    };
    logger.i(widget.trainNumCode);
    logger.i(widget.trainNum);
    logger.i(widget.typeName);
    logger.i(widget.typeCode);

    try {
      var r =
          await ProductApi().selectRepairSys28(queryParametrs: queryParameters);
      setState(() {
        info = r;
        sys28List = info['rows'];
        total = info['total'] ?? 0;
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

    // ✅ 初始化施修情况控制器
    repairDetailsController = TextEditingController();

    // 初始化分页相关变量
    pageNum = 1;
    pageSize = 10;
    total = 0;
    isLoading = false;

    // 初始化时加载第一页数据
    // WidgetsBinding.instance.addPostFrameCallback((_) {
    //   getInfo();
    // });
    // getFaultPart();
    getMutualRepairInfo();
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

  // Future<void> getFaultPart() async {
  //   try {
  //     Map<String, dynamic> queryParameters = {
  //       'typeCode': jcTypeListSelected["code"],
  //       'pageNum': 0,
  //       'pageSize': 0,
  //       'name': faultyPartController.text,
  //     };
  //     logger.i(queryParameters);
  //     var r = await ProductApi().getFaultPart(queryParameters);
  //     if (mounted) {
  //       setState(() {
  //         //将List<dynamic>转换为List<Map<String, dynamic>>
  //         faultPartListInfo = (r['rows'] as List)
  //             .map((item) => item as Map<String, dynamic>)
  //             .toList();
  //       });
  //     }
  //   } catch (e, stackTrace) {
  //     logger.e('getFaultPart 方法中发生异常: $e\n堆栈信息: $stackTrace');
  //   }
  // }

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

  //机车构型信息
  List<Map<String, dynamic>> faultPartListInfo1 = [];

  //故障信息
  Future<void> getFaultPart() async {
    logger.i(Global.typeInfo);
    try {
      Map<String, dynamic> queryParameters = {
        'typeCode': widget.typeCode,
        'pageNum': 0,
        'pageSize': 1,
        // 'name': faultyPartController.text,
      };

      var r = await ProductApi().getFaultPart(queryParameters);
      if (mounted) {
        setState(() {
          //将List<dynamic>转换为List<Map<String, dynamic>>
          Global.faultPartList = (r as List)
              .map((item) => Map<String, dynamic>.from(item as Map))
              .toList();
          logger.i(Global.faultPartList.length);
        });
      }
    } catch (e, stackTrace) {
      logger.e('getFaultPart 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  List<Map<String, dynamic>> mutualRepairList = [];
  // 按项点 code 记录正在处理的项点，避免整页按钮一起进入 loading
  final Set<String> _busyCodes = <String>{};

  bool _isCodeBusy(String code) => _busyCodes.contains(code);

  void _setCodeBusy(String code, bool busy) {
    if (!mounted) return;
    setState(() {
      if (busy) {
        _busyCodes.add(code);
      } else {
        _busyCodes.remove(code);
      }
    });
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

  /// need 为空/null 字符串按“需要”处理
  bool _needFlag(dynamic value) {
    if (value == null) return true;
    if (value is bool) return value;
    if (value is num) return value != 0;
    final s = value.toString().trim().toLowerCase();
    if (s.isEmpty || s == 'null') return true;
    if (s == 'false' || s == '0' || s == '否' || s == '免检') return false;
    return true;
  }

  Future<void> _reload() async {
    pageNum = 1;
    await getMutualRepairInfo();
  }

  bool _hasTime(dynamic value) {
    final text = (value ?? '').toString().trim();
    return text.isNotEmpty && text != 'null';
  }

  /// 领取失败用弹窗展示，避免 toast 一闪而过导致现场看不到原因
  Future<void> _showClaimError(String message) async {
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('领取失败'),
        content: SingleChildScrollView(
          child: SelectableText(
            message.isEmpty ? '未获取到失败原因，请查看日志后重试' : message,
            style: const TextStyle(fontSize: 14, height: 1.4),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _claim(Map<String, dynamic> item) async {
    final code = (item['code'] ?? '').toString();
    if (code.isEmpty) {
      SmartDialog.showToast('未获取到互检任务编码，请刷新列表后重试');
      return;
    }
    if (_isCodeBusy(code)) return;
    _setCodeBusy(code, true);
    try {
      logger.i('[互检领取][REQ] code=$code');
      final result = await ProductApi().claimMutualInspection([code]);
      logger.i('[互检领取][RESP] ok=${result.ok} code=${result.code} '
          'message=${result.message}');
      if (!mounted) return;
      if (result.ok) {
        SmartDialog.showToast(result.toastText);
      } else {
        await _showClaimError(result.toastText);
      }
      if (!mounted) return;
      await _reload();
    } catch (e, stackTrace) {
      logger.e('[互检领取] 异常: $e\n$stackTrace');
      if (mounted) await _showClaimError('领取失败：$e');
    } finally {
      _setCodeBusy(code, false);
    }
  }

  Future<void> _start(Map<String, dynamic> item) async {
    final code = (item['code'] ?? '').toString();
    if (code.isEmpty) {
      SmartDialog.showToast('未获取到互检任务编码，请刷新列表后重试');
      return;
    }
    if (_isCodeBusy(code)) return;
    _setCodeBusy(code, true);
    try {
      final result = await ProductApi().mutualInspectionStartWork([code]);
      if (!mounted) return;
      if (!result.ok) {
        SmartDialog.showToast(result.toastText);
        return;
      }
      SmartDialog.showToast(result.toastText);
      // 开工成功即进入互检作业页，不再经过“去检查”中间步骤
      item['mutualInspectionStartTime'] = DateTime.now().toString();
      setState(() {});
      await _openDeal(item);
    } catch (e, stackTrace) {
      logger.e('[互检开工] 异常: $e\n$stackTrace');
      if (mounted) SmartDialog.showToast('开工失败：$e');
    } finally {
      _setCodeBusy(code, false);
    }
  }

  Future<void> _cancelClaim(Map<String, dynamic> item) async {
    if (_hasTime(item['mutualInspectionStartTime'])) {
      SmartDialog.showToast('已开工，不能取消领取');
      return;
    }
    final code = (item['code'] ?? '').toString();
    if (code.isEmpty) {
      SmartDialog.showToast('未获取到互检任务编码，请刷新列表后重试');
      return;
    }
    if (_isCodeBusy(code)) return;
    _setCodeBusy(code, true);
    try {
      final result = await ProductApi().cancelMutualInspectionClaim([code]);
      if (!mounted) return;
      SmartDialog.showToast(result.toastText);
      await _reload();
    } catch (e, stackTrace) {
      logger.e('[互检取消领取] 异常: $e\n$stackTrace');
      if (mounted) SmartDialog.showToast('取消领取失败：$e');
    } finally {
      _setCodeBusy(code, false);
    }
  }

  Future<void> _openDeal(Map<String, dynamic> item) async {
    final value = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MutualDisposalPackagePage(
          faultDescription: item['faultDescription'] ?? '',
          typeName: widget.typeName,
          trainEntryCode: widget.trainEntryCode,
          trainNum: widget.trainNum,
          repairScheme:
              item['maintenanceNotice'] ?? item['repairScheme'] ?? '',
          trainNumCode: widget.trainNumCode,
          typeCode: widget.typeCode,
          code: item['code'],
          trainInfo: item,
          repairPictures: item['taskCertainContentFileList'] ?? [],
        ),
      ),
    );
    if (value == true) {
      await _reload();
    }
  }

  Future<void> getMutualRepairInfo() async {
    setState(() {
      isLoading = true;
    });

    // 只查询待互检：已完成历史行、已开工未提交自检项不进入列表
    final baseParams = <String, dynamic>{
      'userId': Global.profile.permissions?.user.userId,
      'trainEntryCode': widget.trainEntryCode,
      'completeStatus': 1,
    };

    try {
      final r = await ProductApi()
          .getNeedToMutualInspectionCertainPackageList(baseParams);

      final allData = <Map<String, dynamic>>[];
      for (final item in (r is List ? r : const [])) {
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final complete =
            (m['complete'] ?? m['completeStatus'] ?? '').toString();
        if (complete != '1') continue;
        if (_hasTime(m['mutualInspectionTime'])) continue;
        if (!_needFlag(m['needMutualInspection'])) continue;
        allData.add(m);
      }
      logger.i('[范围作业互检] 过滤后可操作项总数=${allData.length}');

      if (!mounted) return;
      setState(() {
        total = allData.length;

        int start = (pageNum - 1) * pageSize;
        if (start > allData.length) start = allData.length;
        int end = start + pageSize;
        if (end > allData.length) end = allData.length;

        if (pageNum == 1) {
          mutualRepairList = allData.sublist(0, end);
        } else {
          // 追加下一页时按 code 去重，避免刷新后重复行
          final existing =
              mutualRepairList.map((e) => (e['code'] ?? '').toString()).toSet();
          for (final row in allData.sublist(start, end)) {
            final code = (row['code'] ?? '').toString();
            if (code.isEmpty || existing.add(code)) {
              mutualRepairList.add(row);
            }
          }
        }

        isLoading = false;
      });
    } catch (e, s) {
      logger.e('获取互检信息失败: $e\n堆栈信息: $s');
      setState(() {
        isLoading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('获取数据失败')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('范围作业互检作业'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            Navigator.pop(context, true);
          },
        ),
      ),
      body: _buildBody(),
    );
  }

  /// 项点状态标签，按作业项点口径，与查询参数 completeStatus 语义一致：
  /// 0=未开工 1=待互检 2=待专检 3=已完成 4=异常 5=已放行 6=已开工
  Widget _buildStatusBadge(dynamic rawComplete) {
    final complete = rawComplete is bool
        ? (rawComplete ? '3' : '0')
        : rawComplete?.toString() ?? '';
    String text;
    Color bg;
    Color fg;
    switch (complete) {
      case '1':
        text = '待互检';
        bg = const Color(0xFFFFF4E5);
        fg = const Color(0xFFF59E0B);
        break;
      case '2':
        text = '待专检';
        bg = const Color(0xFFFFF4E5);
        fg = const Color(0xFFF59E0B);
        break;
      case '3':
        text = '已完成';
        bg = const Color(0xFFE8F8F0);
        fg = const Color(0xFF10B981);
        break;
      case '4':
        text = '异常';
        bg = const Color(0xFFFEE2E2);
        fg = const Color(0xFFEF4444);
        break;
      case '5':
        text = '已放行';
        bg = const Color(0xFFE8F8F0);
        fg = const Color(0xFF0EA47A);
        break;
      case '6':
        text = '已开工';
        bg = const Color(0xFFE8F1FE);
        fg = const Color(0xFF2563EB);
        break;
      default:
        text = '未开工';
        bg = const Color(0xFFF2F4F7);
        fg = const Color(0xFF94A3B8);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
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

  /// 项点人员信息行
  Widget _buildInfoLine(String label, dynamic value) {
    final raw = value?.toString().trim() ?? '';
    final text = (raw.isEmpty || raw == 'null') ? '--' : raw;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label ',
            style: const TextStyle(fontSize: 13, color: Color(0xFF8A94A6)),
          ),
          TextSpan(
            text: text,
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF374151),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// 互检卡片操作区：领取 / 开工 + 取消领取 / 继续作业 / 已被他人领取
  Widget _buildMutualActions(Map<String, dynamic> item) {
    final code = (item['code'] ?? '').toString();
    final busy = _isCodeBusy(code);
    final claimedId = item['mutualInspectionId'];
    final hasClaim = claimedId != null &&
        claimedId.toString().trim().isNotEmpty &&
        claimedId.toString().trim() != 'null';
    final mine = _isMeId(claimedId);
    final started = _hasTime(item['mutualInspectionStartTime']);

    if (hasClaim && !mine) {
      final rawName = (item['mutualInspectionName'] ?? '').toString().trim();
      final name =
          (rawName.isEmpty || rawName == 'null') ? '他人' : rawName;
      return SizedBox(
        width: 110,
        child: Text(
          '已被$name领取',
          textAlign: TextAlign.right,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, color: Colors.grey),
        ),
      );
    }
    if (!hasClaim) {
      if (!_containsUser(item['mutualInspectionPersonnel'])) {
        return const Text(
          '非互检候选人',
          style: TextStyle(fontSize: 13, color: Colors.grey),
        );
      }
      return ElevatedButton(
        onPressed: busy ? null : () => _claim(item),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFFE53935),
          foregroundColor: Colors.white,
          elevation: 0,
          visualDensity: VisualDensity.compact,
        ),
        child: busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Text('领取'),
      );
    }
    if (!started) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OutlinedButton(
            onPressed: busy ? null : () => _cancelClaim(item),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
            ),
            child: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('取消领取'),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: busy ? null : () => _start(item),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green,
              foregroundColor: Colors.white,
              elevation: 0,
              visualDensity: VisualDensity.compact,
            ),
            child: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('开工'),
          ),
        ],
      );
    }
    return ElevatedButton(
      onPressed: () => _openDeal(item),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFFE53935),
        foregroundColor: Colors.white,
        elevation: 0,
        visualDensity: VisualDensity.compact,
      ),
      child: const Text('继续作业'),
    );
  }

  Widget _buildBody() {
    return Container(
      width: MediaQuery.of(context).size.width,
      height: MediaQuery.of(context).size.height,
      decoration: const BoxDecoration(color: Color(0xFFF5F7FB)),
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
              // 添加分页信息显示和控制
              if (total > 0)
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('共 $total 条记录'),
                      Text('第 $pageNum / ${((total - 1) ~/ pageSize) + 1} 页'),
                    ],
                  ),
                ),
              //展示列表信息
              if (isLoading && mutualRepairList.isEmpty)
                const Center(child: CircularProgressIndicator())
              else if (mutualRepairList.isNotEmpty)
                Column(
                  children: [
                    ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: mutualRepairList.length,
                      itemBuilder: (context, index) {
                        if (index == mutualRepairList.length) {
                          // 显示加载指示器
                          return const Center(
                            child: Padding(
                              padding: EdgeInsets.all(8.0),
                              child: CircularProgressIndicator(),
                            ),
                          );
                        }

                        Map<String, dynamic> item = mutualRepairList[index];
                        final String riskLevel =
                            (item['riskLevel'] ?? '').toString().trim();
                        final bool hasRisk =
                            riskLevel.isNotEmpty && riskLevel != 'null';
                        return Container(
                          margin: const EdgeInsets.only(
                              left: 12, right: 12, top: 4, bottom: 10),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE8EDF5)),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.04),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // 项点名称 + 状态
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      item['name']?.toString() ?? '',
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF1F2937),
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  _buildStatusBadge(item['complete'] ??
                                      item['completeStatus']),
                                ],
                              ),
                              const SizedBox(height: 10),
                              // 风险等级
                              if (hasRisk) ...[
                                _buildRiskLevelBadge(riskLevel),
                                const SizedBox(height: 10),
                              ],
                              const Divider(
                                  height: 1, color: Color(0xFFF1F3F7)),
                              const SizedBox(height: 10),
                              _buildInfoLine('主修', item['executorName']),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Expanded(
                                    child: _buildInfoLine('专检',
                                        item['specialInspectionPersonnelName']),
                                  ),
                                  Expanded(
                                    child: _buildInfoLine('互检',
                                        item['mutualInspectionPersonnelName']),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [_buildMutualActions(item)],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    // 加载更多按钮
                    if (mutualRepairList.length < total)
                      Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: ElevatedButton(
                          onPressed: isLoading
                              ? null
                              : () {
                                  setState(() {
                                    pageNum++;
                                  });
                                  getMutualRepairInfo();
                                },
                          child: isLoading
                              ? const Text('正在加载...')
                              : const Text('加载更多'),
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
