import 'package:flutter/services.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

import '../../index.dart';
import 'package:jcjx_phone/zjc_common/widgets/asset_picker.dart' as APC;

class SpecialDisposalPage extends StatefulWidget {
  final String trainNum;
  final String trainNumCode;
  final String typeName;
  final String typeCode;
  final String trainEntryCode;
  final String repairScheme;
  final String faultDescription;
  final String code;
  final Map<String, dynamic> trainInfo;

  const SpecialDisposalPage(
      {super.key,
      required this.trainNum,
      required this.typeName,
      required this.trainEntryCode,
      required this.repairScheme,
      required this.faultDescription,
      required this.trainNumCode,
      required this.typeCode,
      required this.code,
      required this.trainInfo});

  @override
  State<SpecialDisposalPage> createState() => _SpecialDisposalPageState();
}

class _SpecialDisposalPageState extends State<SpecialDisposalPage> {
  // 数据变量
  String _model = '';
  String _trainNum = '';
  String _faultPhenomenon = '';
  String _repairPlan = '';
  String _processMethod = '';

  // 故障图片
  List<AssetEntity> assestPics = [];
  List<File> faultPics = [];

  // 输入控制器（管理各输入框内容）
  final TextEditingController _processingMethodController =
      TextEditingController();
  final TextEditingController _repairSituationController =
      TextEditingController();

  bool _isLoading = true;
  bool _basicInfoExpanded = true; // 基本信息区域是否展开

  bool _isChecked = false;

  // 加工方法列表
  // List<Map<String, dynamic>> _processMethodList = [];
  Map<String, dynamic> faultPartListInfo = {};
  // bool _faultPartConfirmed = false;

  // 已确认的故障零部件（确认后展示在列表最前面）
  final List<Map<String, dynamic>> _confirmedFaultParts = [];


  var logger = AppLogger.logger;

  // 获取加工方法
  void getProcessMethod() async {
    try {
      Map<String, dynamic> params = {'pageNum': 0, 'pageSize': 0};

      var response = await ProductApi().getProcessMethod(params);
      logger.i(response);

      if (response != null && response is List && response.isNotEmpty) {
        //将List<dynamic>转换为List<Map<String,dynamic>>
        // _processMethodList = response
        //     .map((item) => {
        //           'code': item['code'],
        //           'dictName': item['dictName'],
        //         })
        //     .toList();
      }
    } catch (e) {
      print('获取机统28数据失败: $e');
    }
  }

  // 打开故障零部件选择弹层（支持搜索、多选、随时更换）
  Future<void> _openFaultPartPicker() async {
    final result = await showModalBottomSheet<List<Map<String, dynamic>>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (_) => _FaultPartPickerSheet(
        allParts: Global.faultPartList,
        initialSelected: _confirmedFaultParts,
      ),
    );
    if (result != null) {
      setState(() {
        _confirmedFaultParts
          ..clear()
          ..addAll(result);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    // 快奖申报、工时系数：有值则回显，无值保持空
    _isChecked = _parseAward(widget.trainInfo['awardApplication']);
    _processingMethodController.text =
        widget.trainInfo['workHourFactor']?.toString() ?? '';
    // 回显之前互检已确认的故障零部件
    _initConfirmedFaultPart();
    _loadJt28Data();
    // getProcessMethod();
    // getFaultPart();
  }

  /// 回显之前互检已确认的故障零部件（按 faultyComponent 编码匹配）
  void _initConfirmedFaultPart() {
    final raw = (widget.trainInfo['faultyComponent'] ??
            widget.trainInfo['configCode'] ??
            '')
        .toString();
    final code = raw.split(',').first.trim();
    if (code.isEmpty) return;
    final match = Global.faultPartList.firstWhere(
      (p) => (p['configCode'] ?? p['code'] ?? p['id'] ?? '').toString() == code,
      orElse: () => <String, dynamic>{},
    );
    if (match.isNotEmpty && _confirmedFaultParts.isEmpty) {
      _confirmedFaultParts.add(match);
    }
  }

  /// 基本信息故障零部件：把 faultyComponent 编码还原为全部名称
  String _faultPartNames() {
    final raw = (widget.trainInfo['faultyComponent'] ?? '').toString();
    final codes = raw
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (codes.isEmpty) {
      return widget.trainInfo['jcNodeName']?.toString() ?? '';
    }
    // 统一按零部件树的完整路径（nodeName）展示，格式与选择弹层一致
    final names = codes.map((code) {
      final match = Global.faultPartList.firstWhere(
        (p) =>
            (p['configCode'] ?? p['code'] ?? p['id'] ?? '').toString() == code,
        orElse: () => <String, dynamic>{},
      );
      final name = (match['nodeName'] ?? match['name'] ?? '').toString();
      if (name.isNotEmpty) return name;
      // 匹配不到时：单个回退完整节点名，多个回退编码
      final jcName = widget.trainInfo['jcNodeName']?.toString() ?? '';
      return jcName.isNotEmpty && codes.length == 1 ? jcName : code;
    }).toList();
    return names.join('、');
  }

  /// 兼容 bool / int / String 的快奖申报值
  bool _parseAward(dynamic value) {
    if (value == null) return false;
    if (value is bool) return value;
    final s = value.toString().trim().toLowerCase();
    return s == '1' || s == 'true' || s == '是' || s == 'yes';
  }

  // 加工方法
  void _loadJt28Data() async {
    try {
      Map<String, dynamic> params = {
        'trainEntryCode': widget.trainEntryCode,
      };

      var response =
          await ProductApi().selectRepairSys28(queryParametrs: params);

      if (response != null && response is List && response.isNotEmpty) {
        // 获取第一条记录
        var data = response[0];

        setState(() {
          // 设置机型
          _model = data['trainType'] ?? widget.typeName;

          // 设置机车号
          _trainNum = data['trainNum'] ?? widget.trainNum;

          // 设置故障现象
          _faultPhenomenon = data['faultPhenomenon'] ??
              data['faultDesc'] ??
              widget.faultDescription;

          _repairPlan = data['maintenanceNotice'] ??
              data['repairScheme'] ??
              data['repairProgram'] ??
              widget.repairScheme;

          // 加工方法：兼容 processMethod / processMethodName
          _processMethod =
              data['processMethodName'] ?? data['processMethod'] ?? '';

          _isLoading = false;
        });
      } else {
        // 如果没有获取到数据，使用传入的参数
        setState(() {
          _model = widget.typeName;
          _trainNum = widget.trainNum;
          _faultPhenomenon = widget.faultDescription;
          _repairPlan = widget.repairScheme;
          _processMethod =
              widget.trainInfo['processMethodName']?.toString() ??
                  widget.trainInfo['processMethod']?.toString() ??
                  '';
          _isLoading = false;
        });
      }
    } catch (e) {
      print('获取机统28数据失败: $e');
      // 出错时使用传入的参数
      setState(() {
        _model = widget.typeName;
        _trainNum = widget.trainNum;
        _faultPhenomenon = widget.faultDescription;
        _repairPlan = widget.repairScheme;
        _processMethod = widget.trainInfo['processMethodName']?.toString() ??
            widget.trainInfo['processMethod']?.toString() ??
            '';
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    // 页面销毁时释放控制器资源
    _processingMethodController.dispose();
    _repairSituationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
          appBar: AppBar(
            title: const Text('专检作业-处置'),
          ),
          body: const Center(
            child: CircularProgressIndicator(),
          ));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('专检作业-处置'),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
            // 基本信息（点击标题可收起/展开）
            InkWell(
              onTap: () => setState(
                  () => _basicInfoExpanded = !_basicInfoExpanded),
              child: Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: Row(
                  children: [
                    Container(
                      width: 3,
                      height: 16,
                      decoration: BoxDecoration(
                        color: Colors.blue.shade600,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text('基本信息',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    const Spacer(),
                    Icon(
                      _basicInfoExpanded
                          ? Icons.expand_less
                          : Icons.expand_more,
                      color: Colors.grey.shade600,
                    ),
                  ],
                ),
              ),
            ),
            if (_basicInfoExpanded)
              Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.shade200),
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
                  // 1. 机型 + 机车号 行
                  Row(
                    children: [
                      Expanded(
                        child: _buildLabeledText(
                          label: '机型',
                          text: _model,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildLabeledText(
                          label: '机车号',
                          text: _trainNum,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // 2. 故障现象 + 施修方案
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _buildLabeledTextBlock(
                          label: '故障现象',
                          text: _faultPhenomenon,
                          height: 60,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildLabeledTextBlock(
                          label: '施修方案',
                          text: _repairPlan,
                          height: 60,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _buildLabeledText(
                          label: '加工方法',
                          text: widget.trainInfo['processMethodName']
                                  ?.toString() ??
                              widget.trainInfo['processMethod']?.toString() ??
                              _processMethod,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildLabeledText(
                          label: '施修人',
                          text: widget.trainInfo['repairName'] ?? '',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // 申请时间单独一行展示
                  _buildLabeledText(
                    label: '申请时间',
                    text: widget.trainInfo['repairCompletionDate'] ?? '',
                  ),
                  const SizedBox(height: 12),
                  _buildLabeledTextBlock(
                    label: '施修情况',
                    text: widget.trainInfo['repairStatus'] ?? '',
                  ),
                  const SizedBox(height: 12),
                  _buildLabeledTextBlock(
                    label: '故障零部件',
                    text: _faultPartNames(),
                  ),
                  const SizedBox(height: 12),
                  // 快奖申报 / 工时系数（展示数据，有值才展示）
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _buildLabeledText(
                          label: '快奖申报',
                          text:
                              _parseAward(widget.trainInfo['awardApplication'])
                                  ? '是'
                                  : '',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildLabeledText(
                          label: '工时系数',
                          text: widget.trainInfo['workHourFactor']?.toString() ??
                              '',
                        ),
                      ),
                    ],
                  ),
                  // 分阶段展示视频及图片（提报 / 施修 / 互检 / 专检，有才展示）
                  ..._buildMediaButtons(context),
                ],
              ),
            ),
            //故障零部件构型确认在faultPartListInfo1中进行筛选
            _sectionTitle('故障零部件构型确认'),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade200),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 已确认零部件：全部展示在最前面并打勾（名称完整换行展示）
                      if (_confirmedFaultParts.isNotEmpty) ...[
                        Column(
                          children: _confirmedFaultParts.map((part) {
                            final partName =
                                part['nodeName']?.toString() ??
                                    part['name']?.toString() ??
                                    '';
                            return Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.green.shade50,
                                borderRadius: BorderRadius.circular(6),
                                border:
                                    Border.all(color: Colors.green.shade200),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Padding(
                                    padding: EdgeInsets.only(top: 2),
                                    child: Icon(Icons.check,
                                        size: 16, color: Colors.green),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      partName,
                                      style: const TextStyle(
                                          fontSize: 13, height: 1.35),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () {
                                      setState(() {
                                        _confirmedFaultParts.remove(part);
                                      });
                                    },
                                    child: const Padding(
                                      padding: EdgeInsets.only(top: 2, left: 4),
                                      child: Icon(Icons.close,
                                          size: 16, color: Colors.grey),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                      ],
                      // 打开零部件选择弹层（可搜索、可勾选、可随时更换）
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: OutlinedButton.icon(
                          onPressed: _openFaultPartPicker,
                          icon: const Icon(Icons.add_circle_outline, size: 18),
                          label: Text(_confirmedFaultParts.isEmpty
                              ? '选择故障零部件'
                              : '修改故障零部件（已选${_confirmedFaultParts.length}项）'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            // 提报内容：快奖申报 / 工时系数
            _sectionTitle('提报内容'),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 32,
                        height: 32,
                        child: Checkbox(
                          value: _isChecked,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onChanged: (bool? value) {
                            setState(() {
                              _isChecked = value ?? false;
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Text('快奖申报', style: TextStyle(fontSize: 14)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const SizedBox(
                        width: 64,
                        child: Text('工时系数', style: TextStyle(fontSize: 14)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _processingMethodController,
                          keyboardType:
                              const TextInputType.numberWithOptions(
                                  decimal: true),
                          inputFormatters: [
                            TextInputFormatter.withFunction(
                                (oldValue, newValue) {
                              // 只允许数字和一个小数点
                              if (newValue.text.isEmpty ||
                                  RegExp(r'^\d*\.?\d*$')
                                      .hasMatch(newValue.text)) {
                                return newValue;
                              }
                              return oldValue;
                            }),
                          ],
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: '请输入工时系数',
                            filled: true,
                            fillColor: Color(0xFFF7F8FA),
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 10, vertical: 11),
                            border: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.all(Radius.circular(6)),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            // 6. 专检作业视频及图片
            _sectionTitle('专检作业视频及图片'),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.all(Radius.circular(10)),
                  border: Border.all(color: Colors.grey.shade200)),
              child: ZjcAssetPicker(
                    assetType: APC.AssetType.imageAndVideo,
                    maxAssets: 9,
                    selectedAssets: assestPics,
                    // bgColor: Colors.grey,
                    callBack: (assetEntityList) async {
                      logger.i('assetEntityList-------------');
                      logger.i(assetEntityList);
                      if (assetEntityList.isNotEmpty) {
                        // 清空之前的文件列表
                        List<File> files = [];

                        // 处理所有选定的资源（图片和视频）
                        for (var asset in assetEntityList) {
                          var file = await asset.file;
                          if (file != null) {
                            files.add(file);
                          }
                        }

                        setState(() {
                          assestPics = assetEntityList;
                          faultPics = files;
                        });
                      } else {
                        setState(() {
                          faultPics = [];
                          assestPics = [];
                        });
                      }
                      logger.i('assetEntityList-------------');
                    },
                  ),
            ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
          // 7. 专检确认按钮（固定在页面底部）
          SafeArea(
            top: false,
            child: Container(
              width: double.infinity,
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue.shade600,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () async {
                  final c = await showDialog<bool>(
                    context: context,
                    barrierDismissible: false,
                    builder: (ctx) {
                      return AlertDialog(
                        title: const Text('确认'),
                        content: const Text('是否提交专检确认？'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('取消'),
                          ),
                          ElevatedButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('确认'),
                          ),
                        ],
                      );
                    },
                  );
                  if (c != true) return;
                  // 提报前校验，避免提交空值
                  if (_confirmedFaultParts.isEmpty) {
                    showToast('请选择故障零部件');
                    return;
                  }
                  final faultPartCodes = _confirmedFaultParts
                      .map((e) =>
                          (e['configCode'] ?? e['code'] ?? '').toString())
                      .where((e) => e.isNotEmpty)
                      .toList();
                  if (faultPartCodes.isEmpty) {
                    showToast('故障零部件编码缺失，请重新选择');
                    return;
                  }
                  final workHourFactor =
                      _processingMethodController.text.trim();
                  if (workHourFactor.isEmpty) {
                    showToast('请输入工时系数');
                    return;
                  }
                  var submit;
                  List<Map<String, dynamic>> l = [];
                  try {
                    SmartDialog.showLoading();
                    Map<String, dynamic> queryParameters = {
                      'code': widget.code,
                      // 快奖申报：勾选=1，未勾选=0
                      'awardApplication': _isChecked ? 1 : 0,
                      //工时系数
                      'workHourFactor': workHourFactor,
                      'completeStatus': 4,
                      'status': widget.trainInfo['status'],
                      // 故障零部件（多选，提交 configCode，逗号分隔）
                      'faultyComponent': faultPartCodes.join(','),
                    };
                    logger.i(
                        '[专检确认] 上传接口: POST /tasks/locomotiveMaintenanceLogDO/saveOrUpdate');
                    logger.i('[专检确认] 上传参数: $queryParameters');
                    if (faultPics.isNotEmpty) {
                      logger.i(
                          '[专检确认] 图片上传接口: POST /fileserver/jt28File/uploadFile 文件数=${faultPics.length}');
                      final upload =
                          await JtApi().uploadMixJt(imagedata: faultPics);
                      final pictureGroupId =
                          upload is Map ? upload['data'] : null;
                      if (pictureGroupId == null ||
                          pictureGroupId.toString().isEmpty) {
                        showToast('图片上传失败，请检查网络连接');
                        return;
                      }
                      queryParameters['specialInspectionPicture'] =
                          pictureGroupId;
                      logger.i('[专检确认] 图片上传返回: $pictureGroupId');
                    }
                    l.insert(0, queryParameters);
                    logger.i('[专检确认] 最终提交body: $l');
                    submit = await JtApi().uploadJt28(queryParametrs: l);
                    if (submit is Map && submit['code'] == 'S_T_S003') {
                      final msg = submit['message'] ?? submit['data'];
                      if (msg != null && msg.toString().isNotEmpty) {
                        showToast('$msg');
                      }
                    } else {
                      showToast('机统28提报失败，请检查网络连接');
                    }
                  } on DioException catch (e) {
                    showToast('故障提报失败');
                    logger.i(e.toString());
                  } finally {
                    SmartDialog.dismiss(status: SmartStatus.loading);
                    if (submit is Map && submit['code'] == 'S_T_S003') {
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
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceAround,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: <Widget>[
                                  const Text(
                                    '机统28提报成功',
                                    style: TextStyle(fontSize: 18),
                                  ),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints.expand(
                                        height: 30, width: 160),
                                    child: ElevatedButton.icon(
                                      onPressed: () {
                                        SmartDialog.dismiss().then((value) =>
                                            Navigator.of(context).pop());
                                      },
                                      label: const Text('确定'),
                                      icon: const Icon(Icons
                                          .system_security_update_good_sharp),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          });
                    }
                  }
                },
                child: const Text('专检确认',
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
            ),
          ),
        ],
      ),
    );
  }

  /// 分阶段展示视频及图片（提报 / 施修 / 互检 / 专检），有附件才展示
  List<Widget> _buildMediaButtons(BuildContext context) {
    final stages = <MapEntry<String, String>>[
      MapEntry(
          '提报视频及图片', widget.trainInfo['repairPicture']?.toString() ?? ''),
      MapEntry('施修视频及图片',
          widget.trainInfo['repairEndPicture']?.toString() ?? ''),
      MapEntry('互检视频及图片',
          widget.trainInfo['mutualInspectionPicture']?.toString() ?? ''),
      MapEntry('专检视频及图片',
          widget.trainInfo['specialInspectionPicture']?.toString() ?? ''),
    ];
    final widgets = <Widget>[];
    for (final stage in stages) {
      if (stage.value.trim().isEmpty) continue;
      widgets.add(const SizedBox(height: 8));
      widgets.add(
        SizedBox(
          width: double.infinity,
          height: 44,
          child: ElevatedButton.icon(
            onPressed: () {
              PhotoPreviewDialog.show(
                  context, stage.value, ProductApi().getFaultVideoAndImage);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green.shade600,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            icon: const Icon(Icons.photo_library, size: 18),
            label: Text(stage.key),
          ),
        ),
      );
    }
    return widgets;
  }

  Widget _buildLabeledText({
    required String label,
    required String text,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.grey.shade50,
            borderRadius: BorderRadius.circular(6),
          ),
          // 单行展示，空间不足时自动等比缩小，避免换行
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              text.isEmpty ? '-' : text,
              maxLines: 1,
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
          ),
        ),
      ],
    );
  }

  // 封装"带标签的多行文本展示"
  Widget _buildLabeledTextBlock({
    required String label,
    required String text,
    double? height,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          height: height,
          decoration: BoxDecoration(
            color: Colors.grey.shade50,
            borderRadius: BorderRadius.circular(6),
          ),
          child: height != null
              ? SingleChildScrollView(
                  child: Text(text.isEmpty ? '-' : text,
                      style: const TextStyle(fontSize: 14, height: 1.4)))
              : Text(text.isEmpty ? '-' : text,
                  style: const TextStyle(fontSize: 14, height: 1.4)),
        ),
      ],
    );
  }


  /// 分区标题：左侧竖条 + 标题
  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 16,
            decoration: BoxDecoration(
              color: Colors.blue.shade600,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(title,
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
// ... existing code ...

  // 封装"带标签的单行输入框"
  Widget _buildLabeledInput({
    required String label,
    required TextEditingController controller,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        const SizedBox(height: 4),
        TextField(
          controller: controller,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          ),
        ),
      ],
    );
  }
}

/// 故障零部件选择弹层：支持搜索、单选（可更换），名称完整换行展示
class _FaultPartPickerSheet extends StatefulWidget {
  final List<Map<String, dynamic>> allParts;
  final List<Map<String, dynamic>> initialSelected;

  const _FaultPartPickerSheet({
    required this.allParts,
    required this.initialSelected,
  });

  @override
  State<_FaultPartPickerSheet> createState() => _FaultPartPickerSheetState();
}

class _FaultPartPickerSheetState extends State<_FaultPartPickerSheet> {
  late final TextEditingController _controller;
  Map<String, dynamic>? _selected;
  String _keyword = '';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    // 默认选中之前互检已确认的零部件
    _selected =
        widget.initialSelected.isNotEmpty ? widget.initialSelected.first : null;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 零部件唯一标识：接口节点使用 configCode，兼容 code
  String _partKey(Map<String, dynamic> part) =>
      (part['configCode'] ?? part['code'] ?? part['id'] ?? '').toString();

  bool _isSelected(Map<String, dynamic> part) =>
      _selected != null && _partKey(_selected!) == _partKey(part);

  List<Map<String, dynamic>> get _filtered {
    if (_keyword.trim().isEmpty) return widget.allParts;
    final q = _keyword.trim().toLowerCase();
    return widget.allParts.where((part) {
      final name = part['nodeName']?.toString() ??
          part['name']?.toString() ??
          '';
      return name.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.8,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('选择故障零部件',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                  Text('已选 ${_selected == null ? 0 : 1}',
                      style: TextStyle(
                          fontSize: 13, color: Colors.grey.shade600)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _controller,
                onChanged: (v) => setState(() => _keyword = v),
                decoration: const InputDecoration(
                  hintText: '输入零部件名称搜索',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: Text('未找到匹配项'))
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (context, index) {
                        final part = list[index];
                        final name = part['nodeName']?.toString() ??
                            part['name']?.toString() ??
                            '未知部件';
                        final checked = _isSelected(part);
                        return CheckboxListTile(
                          dense: true,
                          value: checked,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(name,
                              style: const TextStyle(fontSize: 13)),
                          onChanged: (v) {
                            setState(() {
                              // 单选：选中当前项即替换之前的选择，再次点击可取消
                              if (v == true) {
                                _selected = part;
                              } else if (checked) {
                                _selected = null;
                              }
                            });
                          },
                        );
                      },
                    ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('取消'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blue.shade600,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => Navigator.pop(
                              context,
                              _selected == null
                                  ? <Map<String, dynamic>>[]
                                  : <Map<String, dynamic>>[_selected!]),
                          child: const Text('确定'),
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
    );
  }
}
