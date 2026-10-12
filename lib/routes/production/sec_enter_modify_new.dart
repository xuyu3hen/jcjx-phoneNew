import 'dart:async';

import '../../index.dart';
import 'package:jcjx_phone/zjc_common/widgets/zjc_asset_picker.dart' as APC;
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

class SecEnterModifyNew extends StatefulWidget {
  const SecEnterModifyNew({Key? key}) : super(key: key);

  @override
  State createState() => _SecEnterModifyStateNew();
}

class _SecEnterModifyStateNew extends State<SecEnterModifyNew> {
  // 创建 Logger 实例
  var logger = AppLogger.logger;
  // 动力类型列表
  late List<Map<String, dynamic>> dynamicTypeList = [];
  // 筛选的动力类型信息
  late Map<dynamic, dynamic> dynamicTypeSelected = {};
  // 机型列表
  late List<Map<String, dynamic>> jcTypeList = [];
  // 筛选的机型列表
  late Map<String, dynamic> jcTypeListSelected = {};
  // 修制列表
  late List<Map<String, dynamic>> repairSysList = [];
  //筛选的修制
  late Map<String, dynamic> repairSysSelected = {};
  // 修程列表
  late List<Map<String, dynamic>> repairList = [];
  // 筛选的修程
  late Map<String, dynamic> repairSelected = {};
  // 修次列表
  late List<Map<String, dynamic>> repairTImesList = [];
  // 筛选修次
  late Map<String, dynamic> repairTimesSelected = {};
  //科室车间列表
  late List<dynamic> deptList = [];
  // 筛选科室车间
  late Map<String, dynamic> deptSelected = {};
  // 班组列表
  late List<dynamic> groupList = [];
  // 筛选班组
  late Map<String, dynamic> groupSelected = {};
  // 工序节点列表
  late List<Map<String, dynamic>> procNodeList = [];
  // 工序节点筛选信息
  late Map<String, dynamic> procNodeSelected = {'name': '', 'code': ''};

  //   // 车号筛选信息
  // late Map<dynamic, dynamic> trainNumSelected = {};

  // 将作业包进行展示
  late List<PackageUserDTOList>? packageUserDTOList = [];

  // 获取用户信息
  late Permissions permissions;

  late PackageUserDTOList? selectedPackage;

  // 检修地点
  late List<Map<String, dynamic>> stopLocationList = [];
  // 存储选择的检修地点信息
  late Map<dynamic, dynamic> stopLocationSelected = {};

  // 车号列表
  late List<Map<String, dynamic>> trainNumCodeList = [];
  // 筛选的车号信息
  late Map<dynamic, dynamic> trainNumSelected = {};

  //配属段列表
  late List<Map<String, dynamic>> assignSegmentList = [];
  //配属段选择
  late Map<dynamic, dynamic> assignSegmentSelected = {};

  late String trainNum = '';

  late List<Map<String, dynamic>> directionList = [
    {'name': '南'},
    {'name': '北'}
  ];

  Map<String, dynamic> directionSelected = {'name': '南'};

  // 图片传输相关变量定义
  List<AssetEntity> assestPics = [];
  List<File> faultPics = [];

  // 提报状态，true 表示正在提报
  bool isSubmitting = false;

  @override
  void initState() {
    super.initState();
    // 页面加载时取消所有焦点，防止键盘自动弹出
    WidgetsBinding.instance.addPostFrameCallback((_) {
      FocusScope.of(context).unfocus();
    });
    getDynamicType();
    getStopLocation();
    getAssignSegment();
  }

  //获取配属段
  void getAssignSegment() async {
    try {
      var r = await ProductApi().getAssociatedSegment();
      logger.i('getAssociatedSegment response: $r');
      if (r != null && r['rows'] != null && r['rows'].isNotEmpty) {
        if (mounted) {
          setState(() {
            //将获取的信息列表
            assignSegmentList = List<Map<String, dynamic>>.from(r['rows']);
          });
        }
      } else if (r != null && r is List) {
        if (mounted) {
          setState(() {
            assignSegmentList = List<Map<String, dynamic>>.from(r);
          });
        }
      }
    } catch (e, stackTrace) {
      logger.e('getAssignSegment 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  // 获取动态类型
  void getDynamicType() async {
    try {
      //获取动力类型
      var r = await ProductApi().getDynamicType();
      //获取用户信息
      var permissionResponse = await LoginApi().getpermissions();
      if (mounted) {
        setState(() {
          dynamicTypeList = r.toMapList();
          permissions = permissionResponse;
          logger.i(permissions.toJson());
          dynamicTypeSelected['code'] = r.toMapList()[0]['code'];
          dynamicTypeSelected['name'] = r.toMapList()[0]['name'];
          getJcType();
        });
      }
    } catch (e, stackTrace) {
      logger.e('getDynamicType 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  // 获取机型
  void getJcType() async {
    try {
      Map<String, dynamic> queryParameters = {
        'dynamicCode': dynamicTypeSelected['code'],
        'pageNum': 0,
        'pageSize': 0
      };
      var r = await ProductApi().getJcType(queryParametrs: queryParameters);
      logger.i(r.toJson());
      if (mounted) {
        setState(() {
          jcTypeList = r.toMapList();
          jcTypeListSelected['code'] = r.toMapList()[0]['code'];
          jcTypeListSelected['name'] = r.toMapList()[0]['name'];
          getRepairProc();
        });
      }
    } catch (e, stackTrace) {
      logger.e('getJcType 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  // 获取修制信息
  Future<void> getRepairSys() async {
    try {
      logger.i(dynamicTypeSelected['code']);
      Map<String, dynamic> queryParameters = {
        'dynamicCode': dynamicTypeSelected['code'],
        'pageNum': 0,
        'pageSize': 0
      };
      var r =
          await ProductApi().selectRepairSys(queryParametrs: queryParameters);
      setState(() {
        logger.i(r.rows!.length);
        repairSysList = r.toMapList();
      });
    } catch (e, stackTrace) {
      logger.e('getRepairSys 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  // 修程信息
  void getRepairProc() async {
    try {
      Map<String, dynamic> queryParameters = {
        // 'repairSysCode': repairSysSelected["code"],
        'pageNum': 0,
        'pageSize': 0
      };
      var r = await ProductApi().getRepairProc(queryParametrs: queryParameters);
      if (r.rows != []) {
        if (mounted) {
          setState(() {
            //将获取的信息列表
            repairList = r.toMapList();
          });
        }
      }
    } catch (e, stackTrace) {
      logger.e('getRepairProc 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  //修次查询
  void getRepairTimes() async {
    try {
      Map<String, dynamic> queryParameters = {
        'repairProcCode': repairSelected['code'],
        'pageNum': 0,
        'pageSize': 0
      };
      var r =
          await ProductApi().getRepairTimes(queryParametrs: queryParameters);
      if (r.rows != []) {
        if (mounted) {
          setState(() {
            //将获取的信息列表
            repairTImesList = r.toMapList();
          });
        }
      }
    } catch (e, stackTrace) {
      logger.e('getRepairTimes 方法中发生异常: $e\n堆栈信息: $stackTrace');
    }
  }

  // 获取检修地点
  void getStopLocation() async {
    try {
      var r = await ProductApi().getstopLocation({
        'pageNum': 0,
        'pageSize': 0,
      });
      List<Map<String, dynamic>> processedStopLocations = [];
      if (r.rows != null && r.rows!.isNotEmpty) {
        for (var item in r.rows!) {
          if (item.areaName != null &&
              item.deptName != null &&
              item.trackNum != null) {
            processedStopLocations.add({
              'code': item.code,
              'deptName': item.deptName,
              'realLocation':
                  '${item.deptName}-${item.trackNum}-${item.areaName}',
              'areaName': item.areaName,
              'trackNum': item.trackNum,
            });
          }
        }
      }
      setState(() {
        stopLocationList = processedStopLocations;
        logger.i(stopLocationList);
      });
    } catch (e, stackTrace) {
      logger.e('initSelectInfo 方法中发生异常: $e\n堆栈信息: $stackTrace');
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
      logger.i(queryParameters);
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

  void getRepairPlanByTrainNum() async {
    try {
      Map<String, dynamic> queryParameters = {
        'trainNum': trainNumSelected['trainNum'],
        'typeCode': jcTypeListSelected['code']
      };
      var r = await ProductApi()
          .getTrainInfoByPlan(queryParametrs: queryParameters);

      // 检查返回数据是否为null
      if (r == null) {
        if (mounted) {
          SmartDialog.showToast('该车号无检修计划，请手动填写相关信息');
        }
        return;
      }

      // 检查是否已入段（新接口可能不返回 isEntry 字段，安全降级）
      if (r['isEntry'] == true) {
        if (mounted) {
          SmartDialog.showToast('该车已经入段，请不要重复入段');
        }
        return;
      }

      // 如果数据存在但缺少必要字段，给出提示但继续填充可用数据
      if (mounted) {
        setState(() {
          // 车号（直接命中）
          trainNumSelected['trainNum'] =
              r['trainNum'] ?? trainNumSelected['trainNum'];
          // 车号编码：trainNumCode 命中
          trainNumSelected['code'] = r['trainNumCode'] ??
              r['locoCode'] ??
              r['locomotiveCode'] ??
              trainNumSelected['code'];
          // 检修计划编码：新接口暂无，保留原值
          trainNumSelected['repairPlanCode'] = r['repairPlanCode'] ??
              r['planCode'] ??
              trainNumSelected['repairPlanCode'];
          // 机型信息：新接口 typeCode/typeName；旧接口 trainTypeCode/trainType
          final trainTypeCode = r['trainTypeCode'] ?? r['typeCode'];
          final trainTypeName = r['trainType'] ?? r['typeName'];
          if (trainTypeName != null) {
            jcTypeListSelected['name'] = trainTypeName;
          }
          if (trainTypeCode != null) {
            jcTypeListSelected['code'] = trainTypeCode;
          }
          // 修程信息：新接口 repairProcCode / repairProcName
          final repairProcName = r['repairProcName'] ?? r['repairProc'];
          final repairProcCode = r['repairProcCode'];
          if (repairProcName != null) {
            repairSelected['name'] = repairProcName;
          }
          if (repairProcCode != null) {
            repairSelected['code'] = repairProcCode;
          }
          // 修次信息：新接口 repairTimes 有，repairTimesCode 暂无
          if (r['repairTimes'] != null) {
            repairTimesSelected['name'] = r['repairTimes'];
          }
          if (r['repairTimesCode'] != null) {
            repairTimesSelected['code'] = r['repairTimesCode'];
          }
          // 配属段信息：新接口 assignSegmentCode / assignSegmentName
          // 旧接口字段名 attachDept / attachSegmentCode
          final segName = r['assignSegmentName'] ?? r['attachDept'];
          final segCode = r['assignSegmentCode'] ?? r['attachSegmentCode'];
          if (segName != null) {
            assignSegmentSelected['assignSegment'] = segName;
          }
          if (segCode != null) {
            assignSegmentSelected['code'] = segCode;
          }
          // 修制：新接口没给（旧接口的修制字段）
          // 动力类型：新接口 dynamicCode / dynamicName
          if (r['dynamicName'] != null) {
            dynamicTypeSelected['name'] = r['dynamicName'];
          }
          if (r['dynamicCode'] != null) {
            dynamicTypeSelected['code'] = r['dynamicCode'];
          }
          // 备注/其他字段暂不回填
        });

        // 查询到数据就提示
        SmartDialog.showToast('已自动补全相关信息');
      }
    } catch (e, stackTrace) {
      logger.e('getRepairPlanByTrainNum 方法中发生异常: $e\n堆栈信息: $stackTrace');
      if (mounted) {
        SmartDialog.showToast('查询车号信息失败，请检查网络连接或手动填写');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('机车入段'),
        backgroundColor: Colors.white,
      ),
      body: _buildBody(),
      bottomNavigationBar: _footer(),
    );
  }

  Future<dynamic> uploadSlip(val) async {
    if (faultPics.isNotEmpty) {
      try {
        var r = await ProductApi().upSlipImg(
            queryParametrs: {'trainEntryCode': val}, imagedataList: faultPics);
        if (r == 200) {
          SmartDialog.dismiss();
          // 上传成功后才清除图片
          faultPics.clear();
          assestPics.clear();
        } else {
          // 如果上传失败，抛出异常供上层捕获
          throw Exception('图片上传失败，服务器返回状态码: $r');
        }
      } catch (e, stackTrace) {
        logger.e('uploadSlip 方法中发生异常: $e\n堆栈信息: $stackTrace');
        rethrow; // 重新抛出异常
      }
    }
  }

  Future<String> newEntry() async {
    try {
      if (isSubmitting) {
        return ''; // 如果正在提报，直接返回空字符串
      }
      setState(() {
        isSubmitting = true; // 开始提报，设置状态为正在提报
      });
      SmartDialog.showLoading(msg: '正在提交入段');
      Map<String, dynamic> queryParameter = {
        'dynamicCode': dynamicTypeSelected['code'],
        'dynamicName': dynamicTypeSelected['name'],
        'typeCode': jcTypeListSelected['code'],
        'typeName': jcTypeListSelected['name'],
        'trainNum': trainNumSelected['trainNum'],
        'trainNumCode': trainNumSelected['code'],
        'repairPlanCode': trainNumSelected['repairPlanCode'],
        'repairTimes': repairTimesSelected['name'],
        'repairProcName': repairSelected['name'],
        'repairProcCode': repairSelected['code'],
        'repairLocation': stopLocationSelected['code'],
        'trackNum': stopLocationSelected['trackNum'],
        'stoppingPlace': stopLocationSelected['areaName'],
        'trackNumB': stopLocationSelected['trackNum'],
        'stoppingPlaceB': stopLocationSelected['areaName'],
        'attachSegmentCode': assignSegmentSelected['code'],
        'attachDept': assignSegmentSelected['assignSegment'],
        'repairLocationB': stopLocationSelected['code']
      };
      logger.i(queryParameter);
      try {
        final raw = await ProductApi()
            .trainEntrySave(queryParameter)
            .timeout(const Duration(seconds: 25));
        final r = Map<String, dynamic>.from(raw);
        final topCode = r['code']?.toString();
        final data = r['data'];
        if (topCode != 'S_F_S000') {
          showToast((r['message'] ?? '入段失败').toString());
          return '';
        }
        bool isBusinessError = false;
        String? msg;
        dynamic entryCode;
        if (data is Map) {
          final dataCode = data['code'];
          isBusinessError = dataCode == 500 || dataCode?.toString() == '500';
          msg = (data['msg'] ?? '').toString();
          if (!isBusinessError) {
            entryCode = data['code'];
          }
        } else if (data is List) {
          Map? first;
          for (final e in data) {
            if (e is Map) {
              first = e;
              break;
            }
          }
          entryCode = first?['code'];
        } else {
          showToast((r['message'] ?? '入段失败').toString());
          return '';
        }

        if (!isBusinessError) {
          final entryCodeStr = entryCode?.toString().trim() ?? '';
          logger.i('trainEntrySave success: $entryCodeStr');

          if (entryCodeStr.isEmpty) {
            logger.e('trainEntrySave data.code is null/empty');
            showToast('基础信息保存成功，但缺少必要数据无法上传图片');
            return '';
          }

          if (faultPics.isEmpty) {
            logger.w('没有选择图片，跳过上传');
            // showToast("基础信息保存成功，但未选择图片");
            return r['code'];
          }

          try {
            await uploadSlip(entryCodeStr).timeout(const Duration(seconds: 60));
            return topCode ?? '';
          } catch (e, stackTrace) {
            logger.e('uploadSlip 发生异常: $e\n堆栈信息: $stackTrace');
            showToast('基础信息已保存，图片上传失败');
            return '';
          }
        } else {
          final m = (msg ?? '').trim();
          if (m.isNotEmpty && m != 'null') {
            _showMessageDialog(m);
          } else {
            showToast((r['message'] ?? '入段失败').toString());
          }
          return '';
        }
      } finally {
        SmartDialog.dismiss();
        if (mounted) {
          setState(() {
            isSubmitting = false; // 提报结束，设置状态为未提报
          });
        }
      }
    } on TimeoutException catch (e, stackTrace) {
      logger.e('newEntry 超时: $e\n堆栈信息: $stackTrace');
      showToast('网络超时，请检查信号后重试');
      return '';
    } catch (e, stackTrace) {
      logger.e('newEntry 方法中发生异常: $e\n堆栈信息: $stackTrace');
      if (e is TypeError) {
        showToast('入段失败：返回数据异常');
      } else {
        showToast('入段失败');
      }
      return '';
    }
  }

  void _showMessageDialog(String message) {
    if (!mounted) return;
    SmartDialog.show(
      clickMaskDismiss: true,
      builder: (con) {
        return Container(
          padding: const EdgeInsets.all(16),
          margin: const EdgeInsets.symmetric(horizontal: 24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '提示',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Text(
                message,
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              ConstrainedBox(
                constraints:
                    const BoxConstraints.expand(height: 36, width: 160),
                child: ElevatedButton(
                  onPressed: () {
                    SmartDialog.dismiss();
                  },
                  child: const Text('确定'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBody() {
    return GestureDetector(
      // 点击空白区域时收起键盘
      onTap: () {
        FocusScope.of(context).unfocus();
      },
      behavior: HitTestBehavior.opaque,
      child: Stack(children: [
        ListView(children: [
          Column(mainAxisAlignment: MainAxisAlignment.start, children: [
            ZjcFormSelectCell(
              title: '动力类型',
              text: dynamicTypeSelected['name'] ?? '',
              hintText: '请选择',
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
                      if (mounted) {
                        setState(() {
                          dynamicTypeSelected['code'] = selectItem['code'];
                          dynamicTypeSelected['name'] = selectItem['name'];
                          getJcType();
                        });
                      }
                    },
                  );
                }
              },
            ),
            Row(
              children: [
                Flexible(
                  flex: 1,
                  child: SizedBox(
                    height: 60, // 设置统一高度
                    child: ZjcFormSelectCell(
                      text: jcTypeListSelected['name'] ?? '',
                      hintText: '请选择机型',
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
                              if (mounted) {
                                setState(() {
                                  logger.i(selectArr);
                                  jcTypeListSelected['name'] =
                                      selectItem['name'];
                                  jcTypeListSelected['code'] =
                                      selectItem['code'];
                                  // getTrainNumCodeList();
                                  // 在这里添加获取车号等后续逻辑，如果有的话
                                });
                              }
                            },
                          );
                        }
                      },
                    ),
                  ),
                ),
// ... existing code ...
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 60, // 设置统一高度
                    child: ZjcFormInputCell(
                      title: '车号',
                      hintText: '车号',
                      rightWidget: IconButton(
                        icon: const Icon(Icons.search),
                        onPressed: () {
                          FocusScope.of(context).unfocus();
                          if (trainNumSelected['trainNum'] != null &&
                              trainNumSelected['trainNum']
                                  .toString()
                                  .isNotEmpty) {
                            getRepairPlanByTrainNum();
                          } else {
                            SmartDialog.showToast('请输入车号');
                          }
                        },
                      ),
                      inputCompletionCallBack: (value, isSubmitted) {
                        if (isSubmitted && value.isNotEmpty) {
                          getRepairPlanByTrainNum();
                        }
                      },
                      inputCallBack: (value) {
                        setState(() {
                          trainNumSelected['trainNum'] = value;
                          // 手工修改车号后，清空上一次查到的计划标识，避免串数据
                          trainNumSelected['code'] = null;
                          trainNumSelected['repairPlanCode'] = null;
                        });
                      },
                    ),
                  ),
                ),
              ],
            ),
            ZjcFormSelectCell(
              title: '配属段',
              text: assignSegmentSelected['assignSegment'] ?? '',
              hintText: '请选择',
              clickCallBack: () {
                if (assignSegmentList.isEmpty) {
                  showToast('无配属段可选择');
                } else {
                  ZjcCascadeTreePicker.show(
                    context,
                    data: assignSegmentList,
                    labelKey: 'assignSegment',
                    valueKey: 'code',
                    childrenKey: 'children',
                    title: '选择配属段',
                    clickCallBack: (selectItem, selectArr) {
                      logger.i(selectArr);
                      if (mounted) {
                        setState(() {
                          assignSegmentSelected['code'] = selectItem['code'];
                          assignSegmentSelected['assignSegment'] =
                              selectItem['assignSegment'];
                        });
                      }
                    },
                  );
                }
              },
            ),
            Row(
              children: [
                Expanded(
                  flex: 1,
                  child: ZjcFormSelectCell(
                    title: '修程',
                    text: repairSelected['name'] ?? '',
                    hintText: '请选择',
                    clickCallBack: () {
                      if (repairList.isEmpty) {
                        showToast('无修程信息');
                      } else {
                        ZjcCascadeTreePicker.show(
                          context,
                          data: repairList,
                          labelKey: 'name',
                          valueKey: 'code',
                          childrenKey: 'children',
                          title: '选择修程',
                          clickCallBack: (selectItem, selectArr) {
                            if (mounted) {
                              setState(() {
                                logger.i(selectArr);
                                repairSelected['name'] = selectItem['name'];
                                //将主键进行选取
                                repairSelected['code'] = selectItem['code'];
                                getRepairTimes();
                                // getRepairMainNode();
                              });
                            }
                          },
                        );
                      }
                    },
                  ),
                ),
                Expanded(
                  flex: 1,
                  child: ZjcFormSelectCell(
                    title: '修次',
                    text: repairTimesSelected['name'] ?? '',
                    hintText: '请选择',
                    clickCallBack: () {
                      if (repairTImesList.isEmpty) {
                        showToast('无修次信息');
                      } else {
                        ZjcCascadeTreePicker.show(
                          context,
                          data: repairTImesList,
                          labelKey: 'name',
                          valueKey: 'code',
                          childrenKey: 'children',
                          title: '选择修次',
                          clickCallBack: (selectItem, selectArr) {
                            if (mounted) {
                              setState(() {
                                logger.i(selectArr);
                                repairTimesSelected['name'] =
                                    selectItem['name'];
                                //将主键进行选取
                                repairTimesSelected['code'] =
                                    selectItem['code'];
                              });
                            }
                          },
                        );
                      }
                    },
                  ),
                ),
              ],
            ),
            ZjcFormSelectCell(
              title: '检修地点',
              text: stopLocationSelected['realLocation'],
              hintText: '请选择',
              clickCallBack: () {
                if (stopLocationList.isEmpty) {
                  showToast('无检修地点可选择');
                } else {
                  ZjcCascadeTreePicker.show(
                    context,
                    data: stopLocationList,
                    labelKey: 'realLocation',
                    valueKey: 'code',
                    childrenKey: 'children',
                    title: '选择检修地点',
                    clickCallBack: (selectItem, selectArr) {
                      setState(() {
                        logger.i(selectArr);
                        stopLocationSelected['code'] = selectItem['code'];
                        stopLocationSelected['realLocation'] =
                            selectItem['realLocation'];
                        stopLocationSelected['areaName'] =
                            selectItem['areaName'];
                        stopLocationSelected['trackNum'] =
                            selectItem['trackNum'];
                      });
                    },
                  );
                }
              },
            ),
            //增加朝向
            ZjcFormSelectCell(
                title: '朝向',
                text: directionSelected['name'] ?? '',
                hintText: '请选择',
                clickCallBack: () {
                  if (directionList.isEmpty) {
                    showToast('无朝向可选择');
                  } else {
                    ZjcCascadeTreePicker.show(
                      context,
                      data: directionList,
                      labelKey: 'name',
                      valueKey: 'name',
                      childrenKey: 'children',
                      title: '选择朝向',
                      clickCallBack: (selectItem, selectArr) {
                        setState(() {
                          logger.i(selectArr);
                          directionSelected['name'] = selectItem['name'];
                        });
                      },
                    );
                  }
                }),
            Container(
              padding: const EdgeInsets.all(10),
              margin: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.all(Radius.circular(20)),
                  border: Border.all(color: Colors.brown)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('车号及防溜情况确认',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ZjcAssetPicker(
                    assetType: APC.AssetType.image,
                    maxAssets: 4,
                    selectedAssets: assestPics,
                    lineCount: 4,
                    callBack: (assetEntityList) async {
                      logger.i('assetEntityList-------------');
                      logger.i(assetEntityList);
                      // 更新 assestPics 用于界面显示
                      setState(() {
                        assestPics = assetEntityList;
                      });
                      // 不要清空 faultPics，而是重新赋值
                      faultPics = [];
                      for (var asset in assetEntityList) {
                        try {
                          var pic = await asset.file;
                          logger.i('File path: ${pic?.path}');
                          if (pic != null) {
                            faultPics.add(pic);
                          } else {
                            logger.e('Failed to get file for asset: $asset');
                            // 可以在这里显示一个提示给用户
                            SmartDialog.showToast('部分图片获取失败，请重新选择');
                          }
                        } catch (e) {
                          logger.e('Error getting asset file: $e');
                          SmartDialog.showToast('图片获取出错，请重新选择');
                        }
                      }
                      logger.i('assetEntityList-------------');
                    },
                  ),
                ],
              ),
            ),
          ])
        ])
      ]),
    );
  }

  Widget _footer() {
    return SafeArea(
      child: InkWell(
        onTap: () async {
          if (isSubmitting) return;
          if (!_validateForm()) {
            return;
          } // 如果正在提报，不处理点击事件
          final code = await newEntry();
          if (!mounted) return;
          if (code.isNotEmpty) {
            exitDialog();
          }
        },
        child: Container(
          alignment: Alignment.center,
          color: Colors.lightBlue[200],
          height: 50,
          child: isSubmitting
              ? const CircularProgressIndicator() // 显示加载指示器
              : const Text('新 增 入 段',
                  style: TextStyle(color: Colors.black, fontSize: 18)),
        ),
      ),
    );
  }

  bool _validateForm() {
    if (trainNumSelected['trainNum'] == null ||
        trainNumSelected['trainNum'].toString().isEmpty) {
      SmartDialog.showToast('请填写车号');
      return false;
    }

    if (assignSegmentSelected['assignSegment'] == null ||
        assignSegmentSelected['assignSegment'].toString().isEmpty) {
      SmartDialog.showToast('请填写配属段');
      return false;
    }

    if (repairSelected['name'] == null ||
        repairSelected['name'].toString().isEmpty) {
      SmartDialog.showToast('请填写修程');
      return false;
    }

    if (repairTimesSelected['name'] == null ||
        repairTimesSelected['name'].toString().isEmpty) {
      SmartDialog.showToast('请填写修次');
      return false;
    }

    if (stopLocationSelected['realLocation'] == null ||
        stopLocationSelected['realLocation'].toString().isEmpty) {
      SmartDialog.showToast('请填写检修地点');
      return false;
    }

    if (directionSelected['name'] == null ||
        directionSelected['name'].toString().isEmpty) {
      SmartDialog.showToast('请填写朝向');
      return false;
    }

    // // 验证是否有选择图片
    if (faultPics.isEmpty) {
      SmartDialog.showToast('请填写检修图片');
      return false;
    }

    return true;
  }

  void exitDialog() {
    SmartDialog.show(
      clickMaskDismiss: false,
      builder: (con) {
        return Container(
          height: 150,
          width: 200,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              const Text(
                '入段成功',
                style: TextStyle(fontSize: 18),
              ),
              ConstrainedBox(
                constraints:
                    const BoxConstraints.expand(height: 30, width: 160),
                child: ElevatedButton.icon(
                  onPressed: () {
                    SmartDialog.dismiss()
                        .then((value) => Navigator.of(context).pop(true));
                  },
                  label: const Text('确定'),
                  icon: const Icon(Icons.system_security_update_good_sharp),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
