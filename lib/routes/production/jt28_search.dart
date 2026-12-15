import '../../index.dart';

/// 状态展示优先取 dispatchStatus（机统28派工状态 10-95）
int? _dispatchStatusValue(Map<String, dynamic> item) =>
    jt28ResolveStatus(item);

/// 解析机统28行的状态：优先 dispatchStatus(10-95)，
/// 历史数据没有该字段时回退到旧 completeStatus / status(0-6)，避免显示“未知状态”。
int? jt28ResolveStatus(Map<String, dynamic> item) {
  final ds = item['dispatchStatus'];
  final dispatch = ds is num ? ds.toInt() : int.tryParse(ds?.toString() ?? '');
  if (dispatch != null) return dispatch;
  final cs = item['completeStatus'];
  if (cs != null) {
    final complete = cs is num ? cs.toInt() : int.tryParse(cs.toString());
    if (complete != null) return complete;
  }
  final st = item['status'];
  return st is num ? st.toInt() : int.tryParse(st?.toString() ?? '');
}

/// 机统28派工状态（10-95）文案
const Map<int, String> kJt28DispatchStatusText = {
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

/// 机统28派工类别（提报时选择的派工方式 dispatchMode）
const Map<int, String> kJt28DispatchModeText = {
  1: '安指派工',
  2: '自检自修',
  3: '车间派工',
};

/// 解析机统28行的派工类别：优先 dispatchMode，缺失时按 dispatchModeName 文案反查
int? jt28ResolveDispatchMode(Map<String, dynamic> item) {
  final dm = item['dispatchMode'];
  final v = dm is num ? dm.toInt() : int.tryParse(dm?.toString() ?? '');
  if (v != null) return v;
  final name = item['dispatchModeName']?.toString() ?? '';
  if (name.isEmpty) return null;
  for (final e in kJt28DispatchModeText.entries) {
    if (name.contains(e.value)) return e.key;
  }
  return null;
}

/// 机统28派工状态（10-95）颜色
const Map<int, Color> kJt28DispatchStatusColor = {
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

/// 旧 completeStatus(0-6) 文案，仅用于没有 dispatchStatus 的历史数据兜底
const Map<int, String> kJt28LegacyStatusText = {
  0: '待施修',
  1: '待派工',
  2: '待互检',
  3: '待专检',
  4: '已完成',
  5: '已放行',
  6: '已开工',
};

const Map<int, Color> kJt28LegacyStatusColor = {
  0: Colors.orangeAccent,
  1: Colors.blueAccent,
  2: Colors.purpleAccent,
  3: Colors.indigoAccent,
  4: Colors.green,
  5: Colors.teal,
  6: Colors.lightBlue,
};

/// 机统28派工状态徽标（供机统28列表、检修进度状态块共用）
class Jt28DispatchStatusBadge extends StatelessWidget {
  final int? statusCode;
  final EdgeInsets padding;

  const Jt28DispatchStatusBadge({
    Key? key,
    required this.statusCode,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final statusText = kJt28DispatchStatusText[statusCode] ??
        kJt28LegacyStatusText[statusCode] ??
        '未知状态';
    final bgColor = kJt28DispatchStatusColor[statusCode] ??
        kJt28LegacyStatusColor[statusCode] ??
        Colors.grey;

    return Container(
      padding: padding,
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
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class JtSearch extends StatefulWidget {
  final String trainNum;
  final String trainNumCode;
  final String typeName;
  final String typeCode;
  final String trainEntryCode;
  /// 从消息中心跳转时指定的机统28编号，用于高亮定位
  final String initialCode;
  const JtSearch(
      {Key? key,
      required this.trainNum,
      required this.trainNumCode,
      required this.typeName,
      required this.typeCode,
      required this.trainEntryCode,
      this.initialCode = ''})
      : super(key: key);
  @override
  State<JtSearch> createState() => _JtShowPageState();
}

class _JtShowPageState extends State<JtSearch> {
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

  // 单条派工用的 dept/team 缓存
  final List<Map<String, dynamic>> _deptList = [];
  final Map<int, List<Map<String, dynamic>>> _teamsByDeptId = {};
  bool _loadingDept = false;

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

  // ... existing code ...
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

    // Query String 参数（只有分页）
    Map<String, dynamic> queryParameters = {
      'pageNum': pageNum,
      'pageSize': pageSize,
    };

    // POST Body 参数（对齐 Web 截图 + 部门过滤）
    // 注意：dept.deptId=班组，dept.parentId=部门/车间
    final userDeptId = Global.profile.permissions?.user.dept?.parentId;
    final userDeptName = Global.profile.permissions?.user.dept?.parentName;
    final machineModel = jcTypeListSelected['code']?.toString() ?? widget.typeCode;
    final trainType = jcTypeListSelected['name']?.toString() ?? widget.typeName;
    Map<String, dynamic> bodyData = {
      'code': null,
      'trainType': trainType,
      'machineModel': machineModel,
      'faultyComponent': '',
      'queryConfigCodeList': [],
      'queryRoleId': null,
      'queryStartTime': null,
      'queryEndTime': null,
      'repairPerson': null,
      'trainEntryCode': widget.trainEntryCode,
      'deptId': userDeptId,
      'deptName': userDeptName,
    };

    logger.i('[JT28查询] ===== 请求开始 =====');
    logger.i('[JT28查询] Query String: $queryParameters');
    logger.i('[JT28查询] Body: $bodyData');
    logger.i('[JT28查询] deptId=$userDeptId, deptName=$userDeptName');
    logger.i('[JT28查询] trainEntryCode=${widget.trainEntryCode}');
    logger.i('[JT28查询] trainType=$trainType, machineModel=$machineModel');
    try {
      var r = await ProductApi().selectRepairSys28ByConfigCodeList(
        queryParametrs: queryParameters,
        data: bodyData,
      );
      logger.i('[JT28查询] ===== 返回原始 =====');
      logger.i('[JT28查询] $r');
      // 兼容新旧两种返回结构
      Map? data;
      if (r is Map) {
        final inner = r['data'];
        if (inner is Map) {
          final inner2 = inner['data'];
          if (inner2 is Map) {
            data = inner2;
          } else {
            data = inner;
          }
        } else {
          data = r;
        }
      }
      setState(() {
        sys28List = data?['rows'] ?? [];
        total = data?['total'] ?? 0;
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

  // ===== 单条班组派工 =====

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

  Future<void> _assignSingleItem(Map<String, dynamic> item) async {
    final code = item['code']?.toString() ?? '';
    if (code.isEmpty) {
      SmartDialog.showToast('机统28编号为空');
      return;
    }

    // 1. 拉车间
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

    // 5. 提交派工
    final teamIdNum = int.tryParse(team['deptId']?.toString() ?? '') ?? 0;
    final teamName = team['deptName']?.toString() ?? '';
    SmartDialog.showLoading(msg: '派工中');
    final submitParams = {
      'code': code,
      'team': teamIdNum,
    };
    logger.i('[JT28派工] ===== 请求开始 =====');
    logger.i('[JT28派工] 机统28 code: $code');
    logger.i('[JT28派工] 班组 teamId: $teamIdNum');
    logger.i('[JT28派工] 班组 teamName: $teamName');
    logger.i('[JT28派工] 完整参数: $submitParams');
    try {
      final submit = await ProductApi().updateUserId(submitParams);
      logger.i('[JT28派工] ===== 返回原始 =====');
      logger.i('[JT28派工] $submit');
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
        SmartDialog.showToast('已派工给 $teamName');
        getInfo(); // 刷新列表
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
    // ✅ 初始化施修情况控制器
    repairDetailsController = TextEditingController();

    // 初始化分页相关变量
    pageNum = 1;
    pageSize = 10;
    total = 0;
    isLoading = false;

    // 先拉机型列表，完成后自动选中，再查机统28
    getDynamicType();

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
        // 自动匹配当前机车的机型
        for (final jc in jcTypeList) {
          if (jc['name']?.toString() == widget.typeName ||
              jc['code']?.toString() == widget.typeCode) {
            jcTypeListSelected = Map<String, dynamic>.from(jc);
            logger.i('[JT28查询] 自动匹配机型: code=${jc['code']}, name=${jc['name']}');
            break;
          }
        }
        // 没匹配上就默认第一个
        if (jcTypeListSelected.isEmpty && jcTypeList.isNotEmpty) {
          jcTypeListSelected = Map<String, dynamic>.from(jcTypeList.first);
          logger.i('[JT28查询] 未匹配到机型，用默认第一个: code=${jcTypeListSelected['code']}');
        }
      });
      // 机型确定后再查机统28列表
      getInfo();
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
        title: const Text('机统28班组派工'),
      ),
      body: _buildBody(),
    );
  }

  /// 获取图片/视频列表
  /// 返回Future以便在组件中处理加载状态和错误
  Future<List<Map<String, dynamic>>> getPhotoList(String groupId) async {
    try {
      if (groupId.isEmpty) {
        return [];
      }
      
      Map<String, dynamic> queryParameters = {
        'groupId': groupId,
      };
      var r = await ProductApi()
          .getFaultVideoAndImage(queryParametrs: queryParameters);
      
      //将List<dynamic>转换为List<Map<String, dynamic>>
      final photoList =
          (r as List).map((item) => item as Map<String, dynamic>).toList();
      logger.i(photoList);
      return photoList;
    } catch (e) {
      logger.e('获取图片列表失败: $e');
      rethrow;
    }
  }

  late Image image;
  Future<Image?> getPreviewImage(Map<String, dynamic> photo) async {
    Map<String, dynamic> queryParameters = {'url': photo['downloadUrl']};
    logger.i(queryParameters);
    var r = await ProductApi().previewImage(queryParametrs: queryParameters);
    return r;
  }

  /// 显示图片预览对话框
  /// 使用新的ImagePreviewDialog组件
  void _previewImage(Map<String, dynamic> photo) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (BuildContext context) => ImagePreviewDialog(media: photo),
    );
  }

  /// 构建美化状态卡片
  Widget _buildStatusBadge(int? statusCode) {
    return Jt28DispatchStatusBadge(statusCode: statusCode);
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
              Row(
                children: [
                  Expanded(
                    child: ZjcFormSelectCell(
                      title: '机型',
                      text: widget.typeName,
                      hintText: '请选择',
                      showRedStar: true,
                      clickCallBack: null,
                    ),
                  ),
                  Expanded(
                    child: ZjcFormSelectCell(
                      title: '车号',
                      text: widget.trainNum,
                      hintText: '请选择',
                      showRedStar: true,
                      clickCallBack: null,
                    ),
                  ),
                ],
              ),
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
              if (isLoading)
                const Center(child: CircularProgressIndicator())
              else if (sys28List.isNotEmpty)
                Column(
                  children: [
                    ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: sys28List.length,
                      itemBuilder: (context, index) {
                        Map<String, dynamic> item = sys28List[index];
                        return Jt28ListItem(
                          item: item,
                          statusMap: status,
                          buildStatusBadge: _buildStatusBadge,
                          highlightCode: widget.initialCode,
                          onViewMedia: item['repairPicture'] != null &&
                                  item['repairPicture'].toString().isNotEmpty
                              ? () {
                                  showDialog(
                                    context: context,
                                    builder: (BuildContext context) {
                                      return FaultMediaListDialog(
                                        groupId: item['repairPicture'].toString(),
                                        onLoadMedia: getPhotoList,
                                      );
                                    },
                                  );
                                }
                              : null,
                          onAssign: () => _assignSingleItem(item),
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
// ... existing code ...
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

/// 机统28开工列表项组件
/// 基于Jt28ListItem，添加开工按钮
class Jt28StartWorkListItem extends StatelessWidget {
  final Map<String, dynamic> item;
  final Map<int, String> statusMap;
  final Widget Function(int?) buildStatusBadge;
  final VoidCallback? onViewMedia;
  final VoidCallback? onStartWork;
  final String startWorkButtonText;
  final int? allowedStatusCode;
  final List<int>? allowedStatusCodes;
  /// 领活入口（为空时不展示）
  final VoidCallback? onClaim;
  /// 取消领活入口（为空时不展示）
  final VoidCallback? onCancelClaim;
  final String claimButtonText;
  /// 开工按钮不可用时的文案（如“已被张三领取”），非空且无 onStartWork 时展示置灰按钮
  final String? disabledActionText;
  /// 直接指定是否显示操作按钮（优先级高于状态判断）
  final bool? showAction;
  /// 需要高亮定位的机统28编号（消息中心跳转）
  final String highlightCode;

  const Jt28StartWorkListItem({
    Key? key,
    required this.item,
    required this.statusMap,
    required this.buildStatusBadge,
    this.onViewMedia,
    this.onStartWork,
    this.startWorkButtonText = '开工',
    this.allowedStatusCode = 0,
    this.allowedStatusCodes,
    this.onClaim,
    this.onCancelClaim,
    this.claimButtonText = '领活',
    this.disabledActionText,
    this.showAction,
    this.highlightCode = '',
  }) : super(key: key);

  int? _getStatusCode() {
    final cs = item['completeStatus'];
    if (cs is int) return cs;
    final st = item['status'];
    if (st is int) return st;
    return null;
  }

  String _getSafeText(String key, {String defaultValue = ''}) {
    final value = item[key];
    if (value == null) return defaultValue;
    return value.toString().isEmpty ? defaultValue : value.toString();
  }

  /// 排程节点名称：兼容不同接口返回的字段名及嵌套对象
  String _scheduleNodeText() {
    for (final key in const [
      'scheduleNodeName',
      'schedleNodeName',
      'mainNodeScheduleNodeName',
      'mainNodeSchedleNodeName',
    ]) {
      final v = _getSafeText(key);
      if (v.isNotEmpty) return v;
    }
    final obj = item['scheduleNode'];
    if (obj is Map) {
      for (final key in const ['scheduleNodeName', 'name', 'nodeName']) {
        final v = obj[key]?.toString().trim() ?? '';
        if (v.isNotEmpty) return v;
      }
    }
    return '';
  }

  bool _canStartWork() {    if (showAction != null) return showAction!;
    final statusCode = _getStatusCode();
    if (allowedStatusCodes != null) {
      return statusCode != null && allowedStatusCodes!.contains(statusCode);
    }
    return allowedStatusCode == null || statusCode == allowedStatusCode;
  }

  @override
  Widget build(BuildContext context) {
    // 展示状态：优先 dispatchStatus(10-95)，历史数据回退 completeStatus/status
    final displayCode = jt28ResolveStatus(item);

    final trainType = _getSafeText('trainType');
    final trainNum = _getSafeText('trainNum');
    final ends = _getSafeText('ends');
    final faultDesc = _getSafeText('faultDescription');
    final maintenanceNotice =
        _getSafeText('maintenanceNotice', defaultValue: _getSafeText('repairScheme'));
    final processMainNode = _getSafeText('processMainNode',
        defaultValue: _getSafeText('processMainNodeName',
            defaultValue: _getSafeText('repairMainNodeName')));
    final scheduleNodeName = _scheduleNodeText();
    final deptName = _getSafeText('deptName');
    final teamName = _getSafeText('teamName');
    final riskLevel = _getSafeText('riskLevel');
    final dispatchMode = _getSafeText('dispatchMode');
    final candidateNames = _getSafeText('candidateUserNameList');
    final mutualName = _getSafeText('mutualName');
    final specialName = _getSafeText('specialName');
    // 派工后的施修人 / 协助人
    final repairNames = _getSafeText('repairName',
        defaultValue: _getSafeText('repairUserName'));
    final assistantNames = _getSafeText('assistantName',
        defaultValue: _getSafeText('assistName'));
    final reportTime = _getSafeText('reportDate',
        defaultValue: _getSafeText('reportShowDate',
            defaultValue: _getSafeText('createdTime')));
    // 消息中心指定记录：橙色边框高亮
    final isHighlighted = highlightCode.isNotEmpty &&
        item['code']?.toString() == highlightCode;

    return Container(
      decoration: BoxDecoration(
        border: Border.all(
          color: isHighlighted ? Colors.orange : Colors.blue.shade300,
          width: isHighlighted ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(8.0),
        color: isHighlighted ? Colors.orange.shade50 : Colors.white,
      ),
      margin: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
      padding: const EdgeInsets.all(12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 标题：机型 车号 + 状态（对齐机统28实际派工界面）
          Row(
            children: [
              Expanded(
                child: Text(
                  '$trainType $trainNum${ends.isNotEmpty ? ends : ''}'.trim(),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              buildStatusBadge(displayCode),
            ],
          ),
          const SizedBox(height: 8),
          if (faultDesc.isNotEmpty) ...[
            _buildInfoItem('故障现象', faultDesc),
            const SizedBox(height: 6),
          ],
          if (maintenanceNotice.isNotEmpty) ...[
            _buildInfoItem('施修方案', maintenanceNotice),
            const SizedBox(height: 6),
          ],
          // 提报时间单独一行
          if (reportTime.isNotEmpty) ...[
            _buildInfoItem('提报时间', reportTime),
            const SizedBox(height: 6),
          ],
          // 标签信息
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (processMainNode.isNotEmpty)
                _tag('完成工序节点', processMainNode),
              if (scheduleNodeName.isNotEmpty)
                _tag('排程节点', scheduleNodeName),
              if (deptName.isNotEmpty) _tag('责任车间', deptName),
              if (teamName.isNotEmpty) _tag('班组', teamName),
              if (dispatchMode.isNotEmpty)
                _tag('派工方式', _dispatchModeLabel(dispatchMode)),
              if (riskLevel.isNotEmpty) _tag('风险等级', riskLevel),
              if (candidateNames.isNotEmpty) _tag('施修人参考', candidateNames),
              if (mutualName.isNotEmpty) _tag('互检', mutualName),
              if (specialName.isNotEmpty) _tag('专检', specialName),
              if (repairNames.isNotEmpty) _tag('施修人', repairNames),
              if (assistantNames.isNotEmpty) _tag('协助人', assistantNames),
            ],
          ),
          if (onViewMedia != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: onViewMedia,
                icon: const Icon(Icons.photo_library, size: 18),
                label: const Text('查看故障视频及图片'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ],
          if (onClaim != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 40,
              child: ElevatedButton.icon(
                onPressed: onClaim,
                icon: const Icon(Icons.pan_tool_alt, size: 18),
                label: Text(
                  claimButtonText,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue.shade600,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
          ],
          if (onStartWork != null || (disabledActionText ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 40,
              child: ElevatedButton(
                onPressed: onStartWork != null && _canStartWork()
                    ? onStartWork
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                ),
                child: Text(
                  onStartWork != null ? startWorkButtonText : disabledActionText!,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
          if (onCancelClaim != null) ...[
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              height: 36,
              child: OutlinedButton(
                onPressed: onCancelClaim,
                child: const Text(
                  '取消领活',
                  style: TextStyle(fontSize: 14),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _dispatchModeLabel(String v) {
    switch (v) {
      case '0':
        return '车间派工';
      case '1':
        return '安指派工';
      case '2':
        return '自检自修';
      case '3':
        return '车间派工';
      default:
        return v;
    }
  }

  Widget _tag(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.blue.shade50,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.blue.shade100),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(fontSize: 12, color: Colors.blue.shade800),
      ),
    );
  }

  Widget _buildInfoRow(List<Widget> children) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children
          .map((child) => Expanded(child: child))
          .toList(),
    );
  }

  Widget _buildInfoItem(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(right: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label:',
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// 车间模型
class Chejian {
  String name; // 班组名（如“北折一组”）
  late List<Team> members; // 成员列表
  Chejian(this.name, this.members);
}

/// 班组模型
class Team {
  final String name; // 姓名（如“曹阳”）
  final int id; // 工号（如“3368”）
  Team(this.name, this.id);
}

/// 检修项模型
class InspectionItem {
  final String name; // 项名称（如“车底”）
  bool isChecked; // 是否勾选
  InspectionItem(this.name, this.isChecked);
}

class JtAssignTeam extends StatefulWidget {
  final String jtCode;
  const JtAssignTeam({super.key, required this.jtCode});

  @override
  State<JtAssignTeam> createState() => _JtAssignTeamState();
}

// ... existing code ...
class _JtAssignTeamState extends State<JtAssignTeam> {
  String? deptName = Global.profile.permissions?.user.dept?.deptName;

  // 班组数据（模拟）
  late Chejian _team;

  // 当前选中的成员（默认选第一个）
  late Team _selectedMember;

  // 机型选项（模拟下拉）
  // final List<String> _modelOptions = ['HXD3CA', 'HXD3C', 'HXD1D'];
  // final String _selectedModel = 'HXD3CA';

  // 检修项列表（模拟状态）
  final List<InspectionItem> _inspectionItems = [
    InspectionItem('派工', false),
  ];

  // 添加搜索控制器和过滤后的成员列表
  final TextEditingController _searchController = TextEditingController();
  List<Team> _filteredMembers = [];

  var logger = AppLogger.logger;

  void getTeamList() async {
    Map<String, dynamic> params = {
      'parentId': Global.profile.permissions?.user.dept?.parentId,
    };

    try {
      var response =
          await ProductApi().getDeptByParentIdList(queryParametrs: params);
      if (response is List) {
        // 将List<dynamic>转换为List<Map<String, dynamic>>
        List<Map<String, dynamic>> teamList = response
            .map((item) => item is Map<String, dynamic>
                ? item
                : Map<String, dynamic>.from(item as Map))
            .toList();
        print(teamList);
        // 根据获取的用户列表更新_team.members
        if (teamList.isNotEmpty) {
          List<Team> members = teamList.map((user) {
            return Team(
              user['deptName'] ?? '未知用户',
              user['deptId'] ?? '未知ID',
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
    _team = Chejian(deptName ?? '默认班组', []);
    // 监听搜索框输入
    _searchController.addListener(() {
      _filterMembers(_searchController.text);
    });
    getTeamList();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void setRepairInfo() async {
    try {
      // 构建参数
      Map<String, dynamic> params = {
        'code': widget.jtCode,
      };
      // 设置主修人员
      params['team'] = _selectedMember.id;
      params['teamName'] = _selectedMember.name;
      logger.i(params);
      // 调用API更新用户信息
      var response = await ProductApi().updateUserId(params);
      if (response['code'] == 'S_T_S003') {
        showToast('分配成功');
      }
    } catch (e) {
      print('分配人员失败: $e');
      showToast('分配失败，请重试');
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
        title: const Text('班组派工'),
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

/// 故障图片/视频列表对话框组件
/// 处理各种极端情况：空数据、加载中、错误、大量数据等
class FaultMediaListDialog extends StatefulWidget {
  final String groupId;
  final Future<List<Map<String, dynamic>>> Function(String) onLoadMedia;

  const FaultMediaListDialog({
    Key? key,
    required this.groupId,
    required this.onLoadMedia,
  }) : super(key: key);

  @override
  State<FaultMediaListDialog> createState() => _FaultMediaListDialogState();
}

class _FaultMediaListDialogState extends State<FaultMediaListDialog> {
  List<Map<String, dynamic>> _mediaList = [];
  bool _isLoading = true;
  String? _errorMessage;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _loadMediaList();
  }

  Future<void> _loadMediaList() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
      _errorMessage = null;
    });

    try {
      final mediaList = await widget.onLoadMedia(widget.groupId);
      if (!mounted) return;
      
      setState(() {
        _mediaList = mediaList;
        _isLoading = false;
        _hasError = false;
      });
    } catch (e) {
      if (!mounted) return;
      
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = e.toString();
      });
    }
  }

  void _handlePreviewMedia(Map<String, dynamic> media, int index) {
    final downloadUrl = media['downloadUrl']?.toString() ??
        media['dowanloadUrl']?.toString() ??
        '';
    final fileName = media['fileName']?.toString();
    final isVideo = ZjcCommonUtils.isVideoMedia(
      type: media['type'],
      fileType: media['fileType'],
      fileName: fileName,
      downloadUrl: downloadUrl,
    );
    Navigator.of(context).pop(); // 先关闭列表对话框
    ZjcCommonUtils.previewNetworkMedia(
      context,
      downloadUrl,
      isVideo: isVideo,
      fileName: fileName,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('故障视频及图片'),
      content: SizedBox(
        width: double.maxFinite,
        child: _buildContent(),
      ),
      actions: [
        if (_hasError)
          TextButton(
            onPressed: _loadMediaList,
            child: const Text('重试'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const SizedBox(
        height: 200,
        child: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_hasError) {
      return SizedBox(
        height: 200,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 16),
              Text(
                '加载失败',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    _errorMessage!,
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (_mediaList.isEmpty) {
      return const SizedBox(
        height: 200,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.image_not_supported, size: 48, color: Colors.grey),
              SizedBox(height: 16),
              Text('暂无图片或视频'),
            ],
          ),
        ),
      );
    }

    // 使用ListView.builder优化大量数据的情况
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 400),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: _mediaList.length,
        itemBuilder: (context, index) {
          final media = _mediaList[index];
          final fileName = media['fileName']?.toString();
          final downloadUrl = media['downloadUrl']?.toString() ??
              media['dowanloadUrl']?.toString();
          final isVideo = ZjcCommonUtils.isVideoMedia(
            type: media['type'],
            fileType: media['fileType'],
            fileName: fileName,
            downloadUrl: downloadUrl,
          );
          
          return ListTile(
            leading: Icon(
              isVideo ? Icons.videocam : Icons.image,
              color: isVideo ? Colors.red : Colors.blue,
            ),
            title: Text(
              '${isVideo ? "视频" : "图片"} ${index + 1}',
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            subtitle: Text(
              media['fileName']?.toString() ?? '点击查看',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _handlePreviewMedia(media, index),
          );
        },
      ),
    );
  }
}

/// 图片预览对话框组件
/// 优化加载状态、错误处理和展示方式
class ImagePreviewDialog extends StatefulWidget {
  final Map<String, dynamic> media;

  const ImagePreviewDialog({
    Key? key,
    required this.media,
  }) : super(key: key);

  @override
  State<ImagePreviewDialog> createState() => _ImagePreviewDialogState();
}

class _ImagePreviewDialogState extends State<ImagePreviewDialog> {
  Image? _previewImage;
  bool _isLoading = true;
  bool _hasError = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadPreviewImage();
  }

  Future<void> _loadPreviewImage() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final downloadUrl = widget.media['downloadUrl']?.toString() ?? 
                         widget.media['dowanloadUrl']?.toString();
      
      if (downloadUrl == null || downloadUrl.isEmpty) {
        throw Exception('图片URL为空');
      }

      // 尝试通过API获取图片
      Map<String, dynamic> queryParameters = {'url': downloadUrl};
      final image = await ProductApi().previewImage(queryParametrs: queryParameters);
      
      if (!mounted) return;
      
      setState(() {
        _previewImage = image;
        _isLoading = false;
        _hasError = false;
      });
    } catch (e) {
      if (!mounted) return;
      
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.media['fileName']?.toString() ?? '图片预览'),
      content: SizedBox(
        width: double.maxFinite,
        child: _buildImageContent(),
      ),
      actions: [
        if (_hasError)
          TextButton(
            onPressed: _loadPreviewImage,
            child: const Text('重试'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  Widget _buildImageContent() {
    if (_isLoading) {
      return const SizedBox(
        height: 300,
        child: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_hasError) {
      final downloadUrl = widget.media['downloadUrl']?.toString() ?? 
                         widget.media['dowanloadUrl']?.toString();
      
      // 如果API失败，尝试直接使用URL加载
      if (downloadUrl != null && downloadUrl.isNotEmpty) {
        return _buildNetworkImage(downloadUrl);
      }

      return SizedBox(
        height: 300,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.broken_image, size: 64, color: Colors.grey),
              const SizedBox(height: 16),
              const Text('图片加载失败'),
              if (_errorMessage != null) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    _errorMessage!,
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (_previewImage != null) {
      return SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 500),
          child: _previewImage!,
        ),
      );
    }

    final downloadUrl = widget.media['downloadUrl']?.toString() ?? 
                       widget.media['dowanloadUrl']?.toString();
    
    if (downloadUrl != null && downloadUrl.isNotEmpty) {
      return _buildNetworkImage(downloadUrl);
    }

    return const SizedBox(
      height: 300,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.image_not_supported, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text('无图片可显示'),
          ],
        ),
      ),
    );
  }

  Widget _buildNetworkImage(String url) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 500),
      child: Image.network(
        url,
        fit: BoxFit.contain,
        loadingBuilder: (BuildContext context, Widget child,
            ImageChunkEvent? loadingProgress) {
          if (loadingProgress == null) return child;
          return Center(
            child: CircularProgressIndicator(
              value: loadingProgress.expectedTotalBytes != null
                  ? loadingProgress.cumulativeBytesLoaded /
                      loadingProgress.expectedTotalBytes!
                  : null,
            ),
          );
        },
        errorBuilder: (context, error, stackTrace) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.broken_image, size: 64, color: Colors.grey),
                SizedBox(height: 16),
                Text('图片加载失败'),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 机统28列表项组件
/// 优化展示方式，处理空值、长文本等情况
class Jt28ListItem extends StatelessWidget {
  final Map<String, dynamic> item;
  final Map<int, String> statusMap;
  final Widget Function(int?) buildStatusBadge;
  final VoidCallback? onViewMedia;
  final VoidCallback? onAssign; // 新增：派工按钮回调
  /// 需要高亮定位的机统28编号（消息中心跳转）
  final String highlightCode;

  const Jt28ListItem({
    Key? key,
    required this.item,
    required this.statusMap,
    required this.buildStatusBadge,
    this.onViewMedia,
    this.onAssign,
    this.highlightCode = '',
  }) : super(key: key);

  String _getSafeText(String key, {String defaultValue = ''}) {
    final value = item[key];
    if (value == null) return defaultValue;
    return value.toString().isEmpty ? defaultValue : value.toString();
  }

  @override
  Widget build(BuildContext context) {
    // completeStatus != 0（工长派工）才需要右侧派工按钮
    final needAssignBtn = onAssign != null && item['completeStatus'] != 0;
    // 消息中心指定记录：橙色边框高亮
    final isHighlighted = highlightCode.isNotEmpty &&
        item['code']?.toString() == highlightCode;

    return Container(
      decoration: BoxDecoration(
        border: Border.all(
          color: isHighlighted ? Colors.orange : Colors.blue.shade300,
          width: isHighlighted ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(8.0),
        color: isHighlighted ? Colors.orange.shade50 : Colors.white,
      ),
      margin: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          // 左侧内容
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 故障现象 + 建议施修方案 + 施修方案
                  _buildInfoRow(
                    [
                      _buildInfoItem('故障现象', _getSafeText('faultDescription')),
                      _buildInfoItem(
                        '建议施修方案',
                        _getSafeText('repairScheme'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _buildInfoRow(
                    [
                      _buildInfoItem(
                        '施修方案',
                        _getSafeText('maintenanceNotice'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // 查看媒体按钮
                  if (onViewMedia != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8.0),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: onViewMedia,
                          icon: const Icon(Icons.photo_library, size: 18),
                          label: const Text('查看故障视频及图片'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ),
                  // 提报信息
                  _buildInfoRow(
                    [
                      _buildInfoItem('提报人', _getSafeText('reporterName')),
                      _buildInfoItem('提报时间', _getSafeText('reportDate')),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // 车间 / 班组 完整展示
                  _buildInfoRow(
                    [
                      _buildInfoItem('车间', _getSafeText('deptName')),
                      _buildInfoItem('班组', _getSafeText('teamName')),
                      _buildInfoItem('主修', _getSafeText('repairName')),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // 辅修、专检、互检、状态
                  Row(
                    children: [
                      Expanded(
                        child: _buildInfoItem('辅修', _getSafeText('assistantName')),
                      ),
                      Expanded(
                        child: _buildInfoItem('专检', _getSafeText('specialName')),
                      ),
                      Expanded(
                        child: _buildInfoItem('互检', _getSafeText('mutualName')),
                      ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: buildStatusBadge(_dispatchStatusValue(item)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // 右侧派工按钮（高度撑满卡片，文字竖排）
          if (needAssignBtn)
            GestureDetector(
              onTap: onAssign,
              child: Container(
                width: 44,
                decoration: BoxDecoration(
                  color: Colors.redAccent.shade700,
                  borderRadius: const BorderRadius.only(
                    topRight: Radius.circular(8.0),
                    bottomRight: Radius.circular(8.0),
                  ),
                ),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('班', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
                    Text('组', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
                    Text('派', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
                    Text('工', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
        ],
      ),
      ),
    );
  }

  Widget _buildInfoRow(List<Widget> children) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children
          .map((child) => Expanded(child: child))
          .toList(),
    );
  }

  Widget _buildInfoItem(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(right: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label:',
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// 机统28派工列表项组件
/// 基于Jt28ListItem，添加派工按钮
class Jt28AssignListItem extends StatelessWidget {
  final Map<String, dynamic> item;
  final Map<int, String> statusMap;
  final Widget Function(int?) buildStatusBadge;
  final VoidCallback? onViewMedia;
  final VoidCallback? onAssign;
  final String assignButtonText;

  const Jt28AssignListItem({
    Key? key,
    required this.item,
    required this.statusMap,
    required this.buildStatusBadge,
    this.onViewMedia,
    this.onAssign,
    this.assignButtonText = '派工',
  }) : super(key: key);

  int? _getStatusCode() => jt28ResolveStatus(item);

  String _getSafeText(String key, {String defaultValue = ''}) {
    final value = item[key];
    if (value == null) return defaultValue;
    return value.toString().isEmpty ? defaultValue : value.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Colors.blue.shade300),
        borderRadius: BorderRadius.circular(8.0),
        color: Colors.white,
      ),
      margin: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
      padding: const EdgeInsets.all(12.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 故障现象 + 建议施修方案 + 施修方案
                _buildInfoRow(
                  [
                    _buildInfoItem('故障现象', _getSafeText('faultDescription')),
                    _buildInfoItem(
                      '建议施修方案',
                      _getSafeText('repairScheme'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _buildInfoRow(
                  [
                    _buildInfoItem(
                      '施修方案',
                      _getSafeText('maintenanceNotice'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // 查看媒体按钮
                if (onViewMedia != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8.0),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: onViewMedia,
                        icon: const Icon(Icons.photo_library, size: 18),
                        label: const Text('查看故障视频及图片'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ),
                // 提报信息
                _buildInfoRow(
                  [
                    _buildInfoItem('提报人', _getSafeText('reporterName')),
                    _buildInfoItem('提报时间', _getSafeText('reportDate')),
                    _buildInfoItem('部门', _getSafeText('deptName')),
                  ],
                ),
                const SizedBox(height: 8),
                // 班组信息
                _buildInfoRow(
                  [
                    _buildInfoItem('班组', _getSafeText('teamName')),
                    _buildInfoItem('主修', _getSafeText('repairName')),
                    _buildInfoItem('辅修', _getSafeText('assistantName')),
                  ],
                ),
                const SizedBox(height: 8),
                // 专检、互检和状态
                Row(
                  children: [
                    Expanded(
                      child: _buildInfoItem('专检', _getSafeText('specialName')),
                    ),
                    Expanded(
                      child: _buildInfoItem('互检', _getSafeText('mutualName')),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: buildStatusBadge(_getStatusCode()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // 派工按钮
          if (onAssign != null)
            Padding(
              padding: const EdgeInsets.only(left: 8.0),
              child: SizedBox(
                width: 80,
                height: 120,
                child: ElevatedButton(
                  onPressed: onAssign,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                  ),
                  child: Text(assignButtonText),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(List<Widget> children) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children
          .map((child) => Expanded(child: child))
          .toList(),
    );
  }

  Widget _buildInfoItem(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(right: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label:',
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
