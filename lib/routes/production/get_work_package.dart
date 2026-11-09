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

  @override
  void initState() {
    super.initState();
    //初始化动力类型
    // getDynamicType();
    initData();
  }

  String getMainRepairText(WorkPackage package) {
    try {
      if (package.repairPersonnel != null &&
          package.repairPersonnel!
              .contains(permissions.user.userId.toString()) &&
          package.executorId == null) {
        return '成为主修';
      } else if (package.repairPersonnel != null &&
          package.repairPersonnel!
              .contains(permissions.user.userId.toString()) &&
          package.executorId == permissions.user.userId) {
        return '取消主修';
      } else if (package.repairPersonnel != null &&
          package.repairPersonnel!
              .contains(permissions.user.userId.toString()) &&
          package.executorId != permissions.user.userId &&
          package.executorId != null) {
        return '已经有其他主修可选人成为主修';
      } else {
        return '无法成为主修';
      }
    } catch (e, stackTrace) {
      logger.e('getMainRepairText 方法中发生异常: $e\n堆栈信息: $stackTrace');
      return '无法成为主修';
    }
  }

  String getAssistantText(WorkPackage package) {
    try {
      if (package.assistant != null &&
          package.assistant!.contains(permissions.user.userId.toString()) &&
          package.assistantId == null) {
        return '成为辅修';
      } else if (package.assistant != null &&
          package.assistant!.contains(permissions.user.userId.toString()) &&
          package.assistantId == permissions.user.userId) {
        return '取消辅修';
      } else if (package.assistant != null &&
          package.assistant!.contains(permissions.user.userId.toString()) &&
          package.assistantId != permissions.user.userId &&
          package.assistantId != null) {
        return '已经有其他辅修可选人辅修';
      } else {
        return '无法成为辅修';
      }
    } catch (e, stackTrace) {
      logger.e('getAssistantText 方法中发生异常: $e\n堆栈信息: $stackTrace');
      return '无法成为辅修';
    }
  }

Future<void> initData() async {
  try {
    // 获取动力类型列表
    var r = await ProductApi().getDynamicType();
    var permissionResponse = await LoginApi().getpermissions();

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

    // 构建查询作业包参数
    Map<String, dynamic> queryParameters2 = {
      'trainEntryCode': trainNumSelected['code'],
    };

    // 获取作业包
    var r3 = await ProductApi().getWorkPackage(queryParametrs: queryParameters2);
    workPackageList = r3;

    // 更新状态
    setState(() {
      dynamicTypeList = r.toMapList();
      dynamciTypeSelected = dynamicTypeList[0];
      jcTypeList = r1.toMapList();
      jcTypeListSelected = jcTypeList[0];
      permissions = permissionResponse;
    });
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

  // 成为主修
  Future<void> beMainRepair(String code) async {
    try {
      //用code组件一个List<String>
      List<String> queryParameters = [code];

      await ProductApi().beMainRepair(queryParameters);
      // 更新状态为已成为主修
      setState(() {
        getWorkPackage();
      });
    } catch (e, stackTrace) {
      logger.e('beMainRepair 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  // 取消主修
  Future<void> cancelMainRepair(String code) async {
    try {
      //构建取消主修参数
      List<String> queryParameters = [code];
      await ProductApi().cancelMainRepair(queryParameters);
      // 更新状态为已取消主修
      getWorkPackage();
    } catch (e, stackTrace) {
      logger.e('cancelMainRepair 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  //成为辅修
  Future<void> beAssistantRepair(String code) async {
    try {
      //构建成为辅修参数
      List<String> queryParameters = [code];
      await ProductApi().beAssistantRepair(queryParameters);
      getWorkPackage();
    } catch (e, stackTrace) {
      logger.e('beAssistantRepair 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  //取消辅修
  Future<void> cancelAssistantRepair(String code) async {
    try {
      //构建成为辅修参数
      List<String> queryParameters = [code];
      await ProductApi().cancelAssistantRepair(queryParameters);
      getWorkPackage();
    } catch (e, stackTrace) {
      logger.e('cancelAssistantRepair 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  //获取作业包
  Future<void> getWorkPackage() async {
    try {
      //构建查询作业包参数
      Map<String, dynamic> queryParameters = {
        'trainEntryCode': trainNumSelected['code'],
      };
      //获取作业包
      var r =
          await ProductApi().getWorkPackage(queryParametrs: queryParameters);

      setState(() {
        workPackageList = r;
        logger.i(workPackageList.toJson());
      });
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
          // ========== 作业包列表 ==========
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
                children: (workPackageList.data != null &&
                        workPackageList.data!.isNotEmpty)
                    ? workPackageList.data!
                        .map((package) {
                            // 判断主修状态（用于UI配色）
                            bool isExecutor = package.executorId == permissions.user.userId;
                            bool hasExecutor = package.executorId != null;
                            // 判断辅修状态（用于UI配色）
                            bool isAssistant = package.assistantId == permissions.user.userId;
                            bool hasAssistant = package.assistantId != null;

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
                                  // ---------- 按钮行 ----------
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                                    child: Row(
                                      children: [
                                        // ===== 主修按钮 =====
                                        Expanded(
                                          child: SizedBox(
                                            height: 38,
                                            child: ElevatedButton(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: isExecutor
                                                    ? const Color(0xFFEF4444) // 已成为主修 → 红色取消
                                                    : const Color(0xFFF59E0B), // 未领取 → 橙色领取
                                                foregroundColor: Colors.white,
                                                elevation: 0,
                                                shape: RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                              ),
                                              onPressed: () async {
                                                if (_isButtonProcessing) return;
                                                _isButtonProcessing = true;
                                                bool mainRepairStatus =
                                                    package.repairPersonnel != null &&
                                                        package.repairPersonnel!
                                                            .contains(permissions.user.userId.toString()) &&
                                                        package.executorId == null;
                                                bool cancelMainRepairStatus =
                                                    package.repairPersonnel != null &&
                                                        package.repairPersonnel!
                                                            .contains(permissions.user.userId.toString()) &&
                                                        package.executorId == permissions.user.userId;

                                                if (mainRepairStatus) {
                                                  beMainRepair(package.code ?? '');
                                                  setState(() { getWorkPackage(); });
                                                } else if (cancelMainRepairStatus) {
                                                  cancelMainRepair(package.code ?? '');
                                                  setState(() { getWorkPackage(); });
                                                }
                                                _isButtonProcessing = false;
                                              },
                                              child: Text(
                                                getMainRepairText(package),
                                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        // ===== 辅修按钮 =====
                                        Expanded(
                                          child: SizedBox(
                                            height: 38,
                                            child: ElevatedButton(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: isAssistant
                                                    ? const Color(0xFF6B7280) // 已成为辅修 → 灰色取消
                                                    : const Color(0xFF2563EB), // 未领取 → 蓝色领取
                                                foregroundColor: Colors.white,
                                                elevation: 0,
                                                shape: RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                              ),
                                              onPressed: () async {
                                                bool beAssistant =
                                                    package.assistant != null &&
                                                        package.assistant!.contains(
                                                            permissions.user.userId.toString()) &&
                                                        package.assistantId == null;
                                                bool cancelAssistant =
                                                    package.assistant != null &&
                                                        package.assistant!.contains(
                                                            permissions.user.userId.toString()) &&
                                                        package.assistantId == permissions.user.userId;
                                                if (beAssistant) {
                                                  beAssistantRepair(package.code ?? '');
                                                  setState(() { getWorkPackage(); });
                                                } else if (cancelAssistant) {
                                                  cancelAssistantRepair(package.code ?? '');
                                                  setState(() { getWorkPackage(); });
                                                }
                                              },
                                              child: Text(
                                                getAssistantText(package),
                                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList()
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
