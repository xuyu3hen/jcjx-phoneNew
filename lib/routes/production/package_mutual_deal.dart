
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

import '../../index.dart';

class MutualDisposalPackagePage extends StatefulWidget {
  final String trainNum;
  final String trainNumCode;
  final String typeName;
  final String typeCode;
  final String trainEntryCode;
  final String repairScheme;
  final String faultDescription;
  final String code;
  final Map<String, dynamic> trainInfo;
  final List<dynamic> repairPictures;

  const MutualDisposalPackagePage(
      {super.key,
      required this.trainNum,
      required this.typeName,
      required this.trainEntryCode,
      required this.repairScheme,
      required this.faultDescription,
      required this.trainNumCode,
      required this.typeCode,
      required this.code,
      required this.trainInfo,
      required this.repairPictures});

  @override
  State<MutualDisposalPackagePage> createState() =>
      _MutualDisposalPackagePageState();
}

class _MutualDisposalPackagePageState extends State<MutualDisposalPackagePage> {
  // 数据变量
  // String _model = '';
  // String _trainNum = '';
  // String _faultPhenomenon = '';
  // String _repairPlan = '';

  // 故障图片
  List<AssetEntity> assestPics = [];
  List<File> faultPics = [];

  // 输入控制器（管理各输入框内容）
  final TextEditingController _processingMethodController =
      TextEditingController();
  final TextEditingController _repairSituationController =
      TextEditingController();

  bool _isLoading = true;

  /// 处置页开工闸门：未领取/非本人领取/未开工时禁止提交
  String _gateMessage = '';

  // final bool _isChecked = false;

  // 加工方法列表
  // List<Map<String, dynamic>> _processMethodList = [];
  Map<String, dynamic> dynamicMethodSelected = {};
  Map<String, dynamic> faultPartListInfo = {};
  // Map<String, dynamic>? _selectedFaultPart;

  // 添加用于零部件搜索的控制器
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _filteredFaultPartList = [];
  // bool _isSearching = false;

  var logger = AppLogger.logger;

  List<Map<String, dynamic>> pictureList = [];

   final List<String> _photos = ['photo_1']; // 示例：存储照片标识
  //展示照片文件
  final List<XFile> _files = [];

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

  // 筛选故障零部件列表
  void _filterParts(String query) {
    if (query.isEmpty) {
      // 如果查询为空，清空列表
      setState(() {
        _filteredFaultPartList = [];
        // _isSearching = false;
      });
    } else {
      // 根据查询关键词筛选零部件
      setState(() {
        _filteredFaultPartList = Global.faultPartList.where((part) {
          // 确保part是Map类型并且name字段存在
          final partName = part['nodeName']?.toString() ?? '';
          return partName.toLowerCase().contains(query.toLowerCase());
          // return false;
        }).toList();
        logger.i(_filteredFaultPartList);
        // _isSearching = true;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _gateMessage = _buildGateMessage();
    if (_gateMessage.isNotEmpty) {
      logger.i('[互检处置] 开工闸门拦截：$_gateMessage');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) SmartDialog.showToast(_gateMessage);
      });
    }
    _loadJt28Data();
    // 初始化筛选列表为空
    _filteredFaultPartList = [];
    // 添加搜索监听器
    _searchController.addListener(() {
      _filterParts(_searchController.text);
    });
    logger.i(Global.faultPartList.length);
  }

  /// 开工闸门：必须由本人领取且已开工
  String _buildGateMessage() {
    final info = widget.trainInfo;
    final uid = (Global.profile.permissions?.user.userId ?? '').toString();
    final claimedId = (info['mutualInspectionId'] ?? '').toString().trim();
    final startTime =
        (info['mutualInspectionStartTime'] ?? '').toString().trim();
    final hasStart = startTime.isNotEmpty && startTime != 'null';
    if (uid.isEmpty) return '未获取到当前登录人，无法提交互检';
    if (claimedId.isEmpty || claimedId == 'null') {
      return '请先在互检列表领取任务后再作业';
    }
    if (claimedId != uid) return '该互检任务已被他人领取，无法提交';
    if (!hasStart) return '请先在互检列表开工后再作业';
    return '';
  }

  void _loadJt28Data() async {
    try {
      Map<String, dynamic> params = {
        'trainEntryCode': widget.trainEntryCode,
      };

      var response =
          await ProductApi().selectRepairSys28(queryParametrs: params);

      if (response != null && response is List && response.isNotEmpty) {
        // 获取第一条记录
        // var data = response[0];

        setState(() {
          // 设置机型
          // _model = data['trainType'] ?? widget.typeName;

          // 设置机车号
          // _trainNum = data['trainNum'] ?? widget.trainNum;

          // 设置故障现象
          // _faultPhenomenon = data['faultPhenomenon'] ??
          //     data['faultDesc'] ??
          //     widget.faultDescription;

          // _repairPlan = data['maintenanceNotice'] ??
          //     data['repairScheme'] ??
          //     data['repairProgram'] ??
          //     widget.repairScheme;

          _isLoading = false;
        });
      } else {
        // 如果没有获取到数据，使用传入的参数
        setState(() {
          // _model = widget.typeName;
          // _trainNum = widget.trainNum;
          // _faultPhenomenon = widget.faultDescription;
          // _repairPlan = widget.repairScheme;
          _isLoading = false;
        });
      }
    } catch (e) {
      print('获取机统28数据失败: $e');
      // 出错时使用传入的参数
      setState(() {
        // _model = widget.typeName;
        // _trainNum = widget.trainNum;
        // _faultPhenomenon = widget.faultDescription;
        // _repairPlan = widget.repairScheme;
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    // 页面销毁时释放控制器资源
    _processingMethodController.dispose();
    _repairSituationController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
          appBar: AppBar(
            title: const Text('互检作业-处置'),
          ),
          body: const Center(
            child: CircularProgressIndicator(),
          ));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('互检作业-范围作业处置'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. 机型 + 机车号 行
            // Row(
            //   children: [
            //     Expanded(
            //       child: _buildLabeledText(
            //         label: '机型',
            //         text: _model,
            //       ),
            //     ),
            //     const SizedBox(width: 16),
            //     Expanded(
            //       child: _buildLabeledText(
            //         label: '机车号',
            //         text: _trainNum,
            //       ),
            //     ),
            //   ],
            // ),
            // const SizedBox(height: 16),

            // 2. 故障现象 文本域
            // Row(
            //   crossAxisAlignment: CrossAxisAlignment.start,
            //   children: [
            //     Expanded(
            //       child: _buildLabeledTextBlock(
            //         label: '故障现象',
            //         text: _faultPhenomenon,
            //         height: 60,
            //       ),
            //     ),
            //     const SizedBox(width: 16),
            //     Expanded(
            //       child: _buildLabeledTextBlock(
            //         label: '施修方案',
            //         text: _repairPlan,
            //         height: 60,
            //       ),
            //     ),
            //   ],
            // ),
            // const SizedBox(height: 16),

            // //  展示 加工方法 trainInfo['processMethondName'] 施修人  trainInfo['repairName'] 申请时间 trainInfo['repairCompletionDate']

            // const SizedBox(height: 16),
            // Row(
            //   children: [
            //     Expanded(
            //       child: _buildLabeledText(
            //         label: '加工方法',
            //         text: widget.trainInfo['processMethodName'] ?? '',
            //       ),
            //     ),
            //     const SizedBox(width: 16),
            //     Expanded(
            //       child: _buildLabeledText(
            //         label: '施修人',
            //         text: widget.trainInfo['repairName'] ?? '',
            //       ),
            //     ),
            //     const SizedBox(width: 16),
            //     Expanded(
            //       child: _buildLabeledText(
            //         label: '申请时间',
            //         text: widget.trainInfo['repairCompletionDate'] ?? '',
            //       ),
            //     ),
            //   ],
            // ),

            // const SizedBox(height: 16),

            // // 展示施修情况trainInfo['repairStatus']
            // _buildLabeledTextBlock(
            //   label: '施修情况',
            //   text: widget.trainInfo['repairStatus'] ?? '',
            //   height: 60,
            // ),
            // // 展示修复视频及图片（占位区域）
            // const SizedBox(height: 16),

            // 6. 修复视频及图片（占位区域）
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      PhotoPreviewDialog.show2(
                        context,
                        widget.repairPictures,
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                    ),
                    child: const Text('修复视频及图片'),
                  ),
                ),
              ],
            ),
            //故障零部件构型确认在faultPartListInfo1中进行筛选
            const SizedBox(height: 16),
            // 采集提示：照片总数上限 5 张
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(
                '照片视频最多5张',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ),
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
                      const Text(
                        '必须采集',
                        style: TextStyle(
                          color: Colors.red,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Spacer(),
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

                  // 照片列表（模拟展示）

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
            // taskContentItemList.isEmpty
            //     ? const Center(
            //         child: Text(''),
            //       )
            //     : ListView.builder(
            //         shrinkWrap: true,
            //         physics: const NeverScrollableScrollPhysics(),
            //         itemCount: taskContentItemList.length,
            //         itemBuilder: (context, index) {
            //           return ListTile(
            //             title: Text.rich(
            //               TextSpan(
            //                 children: [
            //                   TextSpan(text: '数据名称:'),
            //                   TextSpan(
            //                     text:
            //                         '${taskContentItemList[index]['name'] ?? ''}',
            //                     style: const TextStyle(color: Colors.blue),
            //                   ),
            //                   TextSpan(text: '最小值可等于:'),
            //                   TextSpan(
            //                     text:
            //                         '${taskContentItemList[index]['limitMin'] ?? ''}',
            //                     style: const TextStyle(color: Colors.blue),
            //                   ),
            //                   TextSpan(text: '最大值可等于:'),
            //                   TextSpan(
            //                     text:
            //                         '${taskContentItemList[index]['limitMax'] ?? ''}',
            //                     style: const TextStyle(color: Colors.blue),
            //                   ),
            //                   TextSpan(text: '单位'),
            //                   TextSpan(
            //                     text:
            //                         '${taskContentItemList[index]['limitUnit'] ?? ''}',
            //                     style: const TextStyle(color: Colors.blue),
            //                   ),
            //                 ],
            //               ),
            //             ),
            //             subtitle: TextField(
            //               decoration: const InputDecoration(
            //                 hintText: '请输入实际数值',
            //                 border: OutlineInputBorder(),
            //               ),
            //               keyboardType: TextInputType.number,
            //               onChanged: (value) {
            //                 // 在这里处理输入值的变化
            //                 // 你可以将值保存到 taskContentItemList[index] 的某个字段中
            //                 taskContentItemList[index]['realValue'] = value;
            //               },
            //             ),
            //           );
            //         }),
            const SizedBox(height: 20),
            // 合格按钮已移至屏幕底部固定栏，必须采集中有图片后才可点击
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  /// 当前人是否同时是专检候选人：互检完成后后端会自动完成专检
  bool get _autoCompleteSpecial {
    final info = widget.trainInfo;
    final rawNeed = info['needSpecialInspection'];
    bool needSpecial;
    if (rawNeed == null) {
      needSpecial = true;
    } else if (rawNeed is bool) {
      needSpecial = rawNeed;
    } else {
      final s = rawNeed.toString().trim().toLowerCase();
      needSpecial = !(s == 'false' || s == '0' || s == '否' || s == '免检');
    }
    if (!needSpecial) return false;
    // 专检已完成时不再提示自动完成
    final done = (info['specialInspectionTime'] ?? '').toString().trim();
    if (done.isNotEmpty && done != 'null') return false;

    final uid = (Global.profile.permissions?.user.userId ?? '').toString();
    final raw = (info['specialInspectionPersonnel'] ?? '').toString();
    if (uid.isEmpty || raw.trim().isEmpty) return false;
    return raw
        .split(RegExp(r'[,，、;；\s]+'))
        .where((e) => e.trim().isNotEmpty)
        .any((e) => e.trim() == uid);
  }

  /// 底部固定合格按钮：必须采集照片区中有图片才可点击，否则置灰（与专检一致）
  Widget _buildBottomBar() {
    final hasImage = _files.any((f) => !_videos.contains(f));
    return SafeArea(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Colors.grey.shade300)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_gateMessage.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  _gateMessage,
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFFEF4444)),
                ),
              ),
            if (_autoCompleteSpecial)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text(
                  '您同时是专检候选人，完成后将自动完成专检',
                  style: TextStyle(fontSize: 12, color: Color(0xFFF59E0B)),
                ),
              ),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed:
                    hasImage && _gateMessage.isEmpty ? _submitQualified : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.grey.shade300,
                  disabledForegroundColor: Colors.grey.shade500,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text(
                  '合格',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            if (!hasImage)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  '必须采集：请先拍照上传图片后再点击合格',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 互检合格提报（必须采集图片校验在按钮处已拦截）
  Future<void> _submitQualified() async {
    if (_gateMessage.isNotEmpty) {
      SmartDialog.showToast(_gateMessage);
      return;
    }
    try {
      SmartDialog.showLoading();
      // 人员与时间均由服务端取当前登录人/服务端时间，客户端不再上送
      final result = await ProductApi().wholePackageMutualInspection({
        'code': widget.code,
      });
      if (!mounted) return;
      if (!result.ok) {
        SmartDialog.dismiss();
        SmartDialog.showToast(result.toastText);
        return;
      }
      await upLoadFileList();
      SmartDialog.dismiss();
      SmartDialog.show(clickMaskDismiss: false, builder: (con) {
        return Container(
          height: 170,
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
                '互检提报成功',
                style: TextStyle(fontSize: 18),
              ),
              if (_autoCompleteSpecial)
                const Text(
                  '专检已自动完成',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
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
      });
    } on DioException catch (e) {
      SmartDialog.dismiss();
      showToast('互检提报失败');
      logger.e('互检提报失败: ${e.toString()}');
    } catch (e) {
      SmartDialog.dismiss();
      showToast('发生未知错误');
      logger.e('互检提报发生未知错误: ${e.toString()}');
    }
  }

  Future<void> upLoadFileList() async {
    try {
      List<File> files = _files.map((xFile) => File(xFile.path)).toList();
      // var r = await ProductApi().uploadCertainPackageImg(queryParametrs: {
      await ProductApi().uploadCertainPackageImg(queryParametrs: {
        'certainPackageCodeList': widget.code,
        'inspectionType': 2
      }, imagedatas: files);
    } catch (e) {
      logger.e(e);
    }
  }
  // 修改删除方法以处理视频
  void _deleteMedia(XFile media) {
    setState(() {
      _files.remove(media);
      _photos.remove(media.path);
      _videos.remove(media);
    });
  }

  final List<XFile> _videos = []; // 存储视频文件

  void _pickMedia() async {
    // 直接打开微信风格相机：短按拍照、长按录像
    // 拍照在采集端压缩：最长边 1280、质量 75，避免上传原图
    final result = await ZjcCommonUtils.openWechatCamera(
      context,
      maxRecordDuration: const Duration(minutes: 1),
      compressImageMaxSide: 1280,
      compressImageQuality: 75,
    );
    if (result == null || !mounted) return;
    final XFile file = result['file'];
    final bool isVideo = result['isVideo'];
    // 照片+视频合计最多 5 个，超出直接提示并丢弃本次拍摄
    if (_files.length >= 5) {
      showToast('照片视频最多上传 5 张');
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

  Widget _buildLabeledText({
    required String label,
    required String text,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Text(text),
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
        Text(label),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(8),
          height: height,
          child: SingleChildScrollView(
            child: Text(text),
          ),
        ),
      ],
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
