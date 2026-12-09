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

  bool _isChecked = false;

  // 加工方法列表
  // List<Map<String, dynamic>> _processMethodList = [];
  Map<String, dynamic> dynamicMethodSelected = {};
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
    _loadJt28Data();
    // getProcessMethod();
    // getFaultPart();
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
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle('基本信息'),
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
                  // 2. 故障现象 + 建议施修方案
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
                          label: '建议施修方案',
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
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildLabeledText(
                          label: '申请时间',
                          text: widget.trainInfo['repairCompletionDate'] ?? '',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _buildLabeledTextBlock(
                          label: '施修情况',
                          text: widget.trainInfo['repairStatus'] ?? '',
                          height: 60,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildLabeledTextBlock(
                          label: '故障零部件',
                          text: widget.trainInfo['jcNodeName'] ?? '',
                          height: 60,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // 修复视频及图片
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        // 使用新的可复用组件展示图片
                        PhotoPreviewDialog.show(
                            context,
                            widget.trainInfo['repairEndPicture'],
                            ProductApi().getFaultVideoAndImage);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green.shade600,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.photo_library, size: 18),
                      label: const Text('修复视频及图片'),
                    ),
                  ),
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
            //快奖申报勾选框
            Row(
              children: [
                Checkbox(
                  value: _isChecked,
                  onChanged: (bool? value) {
                    setState(() {
                      _isChecked = value!;
                    });
                  },
                ),
                const Text('快奖申报'),
              ],
            ),

            // 工时系数填写数字

            Row(
              children: [
                const Text('工时系数'),
                const SizedBox(width: 16),
                Expanded(
                  child: TextField(
                    controller: _processingMethodController,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    inputFormatters: [
                      TextInputFormatter.withFunction((oldValue, newValue) {
                        // 只允许数字和一个小数点
                        if (newValue.text.isEmpty ||
                            RegExp(r'^\d*\.?\d*$').hasMatch(newValue.text)) {
                          return newValue;
                        }
                        return oldValue;
                      }),
                    ],
                    decoration: const InputDecoration(
                      hintText: '请填写工时系数填写数字',
                    ),
                  ),
                ),
              ],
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

            // 7. 申请专互检 按钮
            SizedBox(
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
                  var submit;
                  List<Map<String, dynamic>> l = [];
                  try {
                    SmartDialog.showLoading();
                    Map<String, dynamic> queryParameters = {
                      'code': widget.code,
                      'awardApplication': dynamicMethodSelected['dictName'],
                      //工时系数
                      'workHourFactor': _processingMethodController.text,
                      'completeStatus': 4,
                      'status': widget.trainInfo['status'],
                      // 故障零部件（单选，提交 configCode）
                      'faultyComponent': _confirmedFaultParts.isNotEmpty
                          ? (_confirmedFaultParts.first['configCode'] ??
                                  _confirmedFaultParts.first['code'] ??
                                  '')
                              .toString()
                          : '',
                    };
                    logger.i(queryParameters);
                    if (faultPics.isNotEmpty) {
                      await JtApi().uploadMixJt(imagedata: faultPics).then(
                            (value) async => {
                              if (value['data'] != null && value['data'] != '')
                                {
                                  queryParameters['specialInspectionPicture'] =
                                      value['data'],
                                  l.insert(0, queryParameters),
                                  submit = await JtApi()
                                      .uploadJt28(queryParametrs: l),
                                  if (submit['data'] != null)
                                    {
                                      showToast("${submit['data']}"),
                                      // SmartDialog.dismiss(status: SmartStatus.loading)
                                    }
                                }
                              else
                                {
                                  showToast('图片上传失败，请检查网络连接'),
                                  // SmartDialog.dismiss(status: SmartStatus.loading)
                                }
                            },
                          );
                    } else {
                      logger.i('$queryParameters');
                      l.insert(0, queryParameters);
                      submit = await JtApi().uploadJt28(queryParametrs: l);
                      if (submit['code'] == 'S_T_S003') {
                        showToast("${submit['message']}");
                        // SmartDialog.dismiss(status: SmartStatus.loading);
                      } else {
                        showToast('机统28提报失败，请检查网络连接');
                        // SmartDialog.dismiss(status: SmartStatus.loading);
                      }
                    }
                  } on DioException catch (e) {
                    showToast('故障提报失败');
                    logger.i(e.toString());
                  } finally {
                    SmartDialog.dismiss(status: SmartStatus.loading);
                    if (submit['code'] == 'S_T_S003') {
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
          ],
        ),
      ),
    );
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
          child: Text(
            text.isEmpty ? '-' : text,
            style: const TextStyle(fontSize: 14, height: 1.4),
          ),
        ),
      ],
    );
  }

  // 封装"带标签的多行文本展示"
  Widget _buildLabeledTextBlock({
    required String label,
    required String text,
    required double height,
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
          child: SingleChildScrollView(
            child: Text(text.isEmpty ? '-' : text,
                style: const TextStyle(fontSize: 14, height: 1.4)),
          ),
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
