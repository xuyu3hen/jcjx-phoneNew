

import 'package:flutter/services.dart';
import 'package:jcjx_phone/index.dart';
import 'package:jcjx_phone/zjc_common/zjc_form/zjc_text_field.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

import '../../../zjc_common/widgets/zjc_empty_view.dart';
import 'package:jcjx_phone/zjc_common/widgets/zjc_asset_picker.dart' as apc;

class CertainPackage extends StatefulWidget{
  const CertainPackage({super.key});

  @override
  State<CertainPackage> createState() => _CertainPackageState();
}

class _CertainPackageState extends State<CertainPackage>{
  IndividualTaskPackage? iTpackage;
  List<TaskCertainPackageList> tpackage = [];
  List<TaskCertainPackageList> selectDispath = [];

  List<MaterialColor> secondPackageColorList = [Colors.green,Colors.blue,Colors.red,Colors.purple];
  List<String> secondPCList = [];

  // 作业项图片
  List<AssetEntity> assestPics = [];
  List<File> taskPics = [];

  var logger = AppLogger.logger;

  // 完成作业项
  Future<int> completeTaskCertainPackage(List<TaskCertainPackageList> val) async {
    SmartDialog.showLoading();
    var list = <Map<String,dynamic>>[];
    // list转mapList
    list = val.map((e){
      return e.toJson();
      }).toList();
    // list.insert(0, json.decode(json.encode(val)));
    var r = await JtApi().completeTaskCertainPackage(
      queryParameters:list
    );
    if(r['message'] == '操作成功'&&r['code']== 200){
      logger.i('作业项完成正常');
    }else{
      showToast('作业项完成出现错误');
    }
    SmartDialog.dismiss(status: SmartStatus.loading);
    return r['code'];
  }

  // 刷新作业项
  Future<int> getTaskCertainPackage() async {
    // print(json.decode(json.encode(val)));
    var r = await JtApi().getTaskCertainPackage(
      queryParameters:{
        'packageCode':iTpackage?.code
      }
    );
    if(r['message'] == '操作成功'&&r['code']== 200){
      
    }else{
      showToast('获取作业项出现错误');
    }
    return r['code'];
  }

  @override
  Widget build(BuildContext context) {
    iTpackage = ModalRoute.of(context)!.settings.arguments as IndividualTaskPackage;
    if(iTpackage!.taskCertainPackageList != null&&tpackage.isEmpty){
      tpackage.insertAll(0, iTpackage!.taskCertainPackageList!) ;
      for (var element in tpackage) { 
        element.selected = false;
        element.expanded = false;
      }
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: Text(iTpackage?.name??'作业项'),
        backgroundColor: const Color(0xFF1E40AF),
        elevation: 0,
        centerTitle: true,
      ),
      body: _body(),
      bottomNavigationBar:_footer(),
    );
  }

  Widget _body(){
    if(tpackage.isEmpty){
      return const ZjcEmptyView(text: '无作业项',);
    }else{
      return Column(
        children: [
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
                    Icons.checklist_rtl_rounded,
                    color: Colors.white,
                    size: 32,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        iTpackage?.name ?? '作业项',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '共 ${tpackage.length} 项 · 完成 ${tpackage.where((e) => e.complete != '0').length}',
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
          // ========== 作业项列表 ==========
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: ListView.separated(
                itemCount: tpackage.length,
                itemBuilder: (context,index){
                  return _itemWidget(tpackage[index]);
                }, 
                separatorBuilder: (context,index) => const SizedBox(height: 8), 
              ),
            ),
          ),
        ],
      );
    }
  }

  // 数据模板
  Widget _itemWidget(TaskCertainPackageList item) {
    MaterialColor distinguish = Colors.green;
    if(item.secondPackageCode != null){
      distinguish = secPackageColor(item);
    }
    final isComplete = item.complete != '0';
    final completeColor = isComplete ? const Color(0xFF10B981) : const Color(0xFFF59E0B);
    final completeText = isComplete ? '已完成' : '未完成';
    var cell = Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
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
        children: <Widget>[
          // ---------- 顶部：勾选 + 标题 + 状态徽标 ----------
          Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            decoration: BoxDecoration(
              color: isComplete ? const Color(0xFFECFDF5) : const Color(0xFFF0F9FF),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Row(
              children: [
                Checkbox(
                  visualDensity: VisualDensity.compact,
                  onChanged: (bool? value) { 
                    setState(() {
                      if(item.secondPackageCode == null){
                        item.selected = value;
                      }else{
                        for(var e in tpackage){
                          if(e.secondPackageCode == item.secondPackageCode){
                            e.selected = value;
                          }
                        }
                      }
                    });
                  },
                  value: item.selected,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                  activeColor: const Color(0xFF1E40AF),
                ),
                Expanded(
                  child: Text(
                    '${item.packageSort}-${item.name}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: item.secondPackageCode == null ? Colors.black : distinguish,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: isComplete ? const Color(0xFFD1FAE5) : const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(isComplete ? Icons.check_circle : Icons.schedule, size: 12, color: completeColor),
                      const SizedBox(width: 2),
                      Text(completeText, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: completeColor)),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                SizedBox(
                  width: 32,
                  height: 32,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      elevation: 0,
                      backgroundColor: const Color(0xFFF1F5F9),
                      foregroundColor: const Color(0xFF1E40AF),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: (){},
                    child: const Icon(Icons.remove_red_eye_outlined, size: 18),
                  ),
                ),
              ],
            ),
          ),
          // ---------- 展开内容 ----------
          if(item.expanded!&&item.taskInstructContentList!.isNotEmpty)...[
            Container(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for(var e in item.taskInstructContentList!)...[
                    if(e.sort == 1)...[
                      ZjcTextField(
                        labelText: '作业内容',
                        text: e.name,
                        enabled: false,
                      )
                    ]else...[
                      ZjcTextField(
                        text: e.name,
                        enabled: false,
                      )
                    ]
                  ],
                ],
              ),
            ),
          ],
          // ---------- 底部展开按钮 ----------
          InkWell(
            onTap: () {
              setState(() {
                item.expanded = !(item.expanded!);
              });
            },
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFEEF2FF),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
              ),
              height: 28,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    item.expanded! ? '收起详情' : '展开详情',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF6366F1), fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    item.expanded! ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: const Color(0xFF6366F1),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return cell;
  }

  // 根据第二作业包改色
  secPackageColor(TaskCertainPackageList item){
    if(secondPCList != []&&secondPCList.indexWhere((e) => e == item.secondPackageCode) != -1 ){
      var i = (secondPCList.indexWhere((e) => e == item.secondPackageCode))%4;
      // print('i $i');
      return secondPackageColorList[i];
    }else{
      secondPCList.add(item.secondPackageCode!);
      var a = (secondPCList.length-1)%4;
      // print('a $a');
      return secondPackageColorList[a];
    }
  }

  // 底部按钮
  Widget _footer(){
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, -2))],
        ),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 44,
                child: ElevatedButton.icon(
                  onPressed: (){
                    selectDispath = <TaskCertainPackageList>[];
                    for (var e in tpackage) { 
                      if(e.selected!){
                        selectDispath.add(e);
                      }
                    }
                    SmartDialog.show(
                      clickMaskDismiss: false,
                      builder: (context){
                        return StatefulBuilder(
                          builder: (context,setDialogState){
                            return Container(
                              height: (MediaQuery.of(context).size.height)*0.6,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.start,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  const Text('作业项图片'),
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    margin: const EdgeInsets.all(10),
                                    decoration:BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: const BorderRadius.all(Radius.circular(20)),
                                      border: Border.all(color: Colors.brown)
                                    ),
                                    child: ZjcAssetPicker(
                                      assetType: apc.AssetType.image,
                                      maxAssets: 3,
                                      selectedAssets: assestPics,
                                      callBack: (assetEntityList) async {
                                        logger.i('assetEntityList-------------');
                                        logger.i(assetEntityList);
                                        assestPics = assetEntityList;
                                        if (assetEntityList.isNotEmpty) {
                                          for (var e in assetEntityList) { 
                                            var pic = await e.file;
                                            taskPics.insert(0, pic!);
                                          }
                                        } else {
                                          taskPics = [];
                                        }
                                        logger.i('assetEntityList-------------');
                                      },
                                    ),
                                  ),
                                  SizedBox(
                                    height: (MediaQuery.of(context).size.height-590),
                                    child: SingleChildScrollView(
                                      child: Column(
                                        children: [
                                          for(var e in selectDispath)...[
                                            if(e.taskInstructContentList!.isNotEmpty)...[
                                              for(var item in e.taskInstructContentList!)...[
                                                if(item.taskContentItemList != null)...[
                                                  for(var tc in item.taskContentItemList!)...[
                                                    ZjcFormInputCell(
                                                      title: tc.name??'',
                                                      keyboardType: TextInputType.number,
                                                      showRedStar: true,
                                                      text: '${tc.realValue}',
                                                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.]')), LengthLimitingTextInputFormatter(8)],
                                                      inputCallBack:(value) {
                                                        tc.realValue = double.parse(value);
                                                      },
                                                    )
                                                  ]
                                                ]
                                              ]
                                            ]
                                          ]
                                        ],
                                      ),
                                    ) 
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                                    children: [
                                      ConstrainedBox(
                                        constraints: const BoxConstraints.expand(height: 36,width: 100),
                                        child: ElevatedButton.icon(
                                          onPressed: (){
                                            SmartDialog.dismiss();
                                          },
                                          label: const Text('取消'),
                                          icon:const Icon(Icons.close, size: 16),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.grey[200],
                                            foregroundColor: Colors.black87,
                                          ),
                                        ),
                                      ),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints.expand(height: 36,width: 100),
                                        child: ElevatedButton.icon(
                                          onPressed: (){},
                                          label: const Text('确定'),
                                          icon:const Icon(Icons.check, size: 16),
                                        ),
                                      ),
                                    ],
                                  )
                                ],
                              ),
                            );
                          }
                        );
                      }
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF59E0B),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ), 
                  icon: const Icon(Icons.add_a_photo_rounded, size: 18),
                  label: const Text('上传图片', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 44,
                child: ElevatedButton.icon(
                  onPressed: (){
                    selectDispath = <TaskCertainPackageList>[];
                    for (var e in tpackage) { 
                      if(e.selected!){
                        selectDispath.add(e);
                      }
                    }
                    var loadingFlag = false;
                    SmartDialog.show(
                      clickMaskDismiss: false,
                      builder: (context){
                        return StatefulBuilder(
                          builder: (con,setDialogState){
                            if(loadingFlag == false){
                              return Container(
                                height: 150,
                                width: 280,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Text('是否完成勾选共${selectDispath.length}项',style: const TextStyle(fontSize: 16.0),),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                                      children: [
                                        ConstrainedBox(
                                          constraints: const BoxConstraints.expand(height: 30,width: 100),
                                          child: ElevatedButton.icon(
                                            onPressed: (){
                                              SmartDialog.dismiss();
                                            },
                                            label: const Text('取消'),
                                            icon:const Icon(Icons.close),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: Colors.grey[200],
                                              foregroundColor: Colors.black87,
                                            ),
                                          ),
                                        ),
                                        ConstrainedBox(
                                          constraints: const BoxConstraints.expand(height: 30,width: 100),
                                          child: ElevatedButton.icon(
                                            onPressed: (){
                                              completeTaskCertainPackage(selectDispath).then((value) => {
                                                setDialogState(() {
                                                  loadingFlag = true;
                                                },)
                                              });
                                            },
                                            label: const Text('确定'),
                                            icon:const Icon(Icons.check),
                                          ),
                                        ),
                                      ],
                                    )
                                  ]
                                ),
                              );
                            }else{
                              return Container(
                                height: 150,
                                width: 280,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    const Text('作业项完成！',style: TextStyle(fontSize: 16.0),),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints.expand(height: 30,width: 100),
                                      child: ElevatedButton.icon(
                                        onPressed: (){
                                          SmartDialog.dismiss();
                                          getTaskCertainPackage();
                                        },
                                        label: const Text('确定'),
                                        icon:const Icon(Icons.check),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }
                          });
                      }
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ), 
                  icon: const Icon(Icons.task_alt_rounded, size: 18),
                  label: const Text('完成作业项', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}