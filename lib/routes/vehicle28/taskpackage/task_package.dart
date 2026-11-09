
import '../../../index.dart';

class TaskPackage extends StatefulWidget{
  final String trainEntryCode;
  const TaskPackage(this.trainEntryCode,{Key? key}) : super(key: key);

  @override
  State<TaskPackage> createState() => _TaskPackageState();
}

class _TaskPackageState extends State<TaskPackage> {

  // 列表尽头
  // static const loadingTag = '##loading##';
  var _items = <IndividualTaskPackage>[];

  // 动力类型
  List<Map<String,dynamic>> dynamicList = [];
  String? dynamicCode;
  // 机型
  List<Map<String,dynamic>> jcTypeList = [];
  String? typeName;
  var logger = AppLogger.logger;

  // 个人作业包
  void getIndividualTaskPackage() async {
    SmartDialog.showLoading();
    _items = <IndividualTaskPackage>[];
    var r = await JtApi().getIndividualTaskPackage(
      queryParameters:{
        'trainEntryCode': widget.trainEntryCode,
      }
    );
    if(r.message == '操作成功'&&r.data != []){
      setState(() {
        // 作业包表数据获取
        _items.insertAll(_items.length, r.data!);
      });
    }
    SmartDialog.dismiss(status: SmartStatus.loading);
  }

  // 作业包回退
  Future cancelPersonalPackage(val) async {
    var r = await JtApi().cancelPersonalPackage(
      queryParameters: [val]
    );
    if(r.code == 'S_F_S000'){
      showToast('领活已回退');
      return true;
    }else{
      showToast('领活回退失败');
    }
  }

  // AB端切换
  Future<int> updateWorkInstructPackage(val) async {
    logger.i(json.decode(json.encode(val)));
    var list = <Map<String,dynamic>>[];
    list.insert(0, json.decode(json.encode(val)));
    var r = await JtApi().updateWorkInstructPackage(
      queryParameters:list
    );
    if(r['message'] == '操作成功'&&r['code']== 200){
      logger.i('切换AB端成功');
    }else{
      showToast('切换AB端出现错误');
    }
    return r['code'];
  }

  @override
  void initState() {
    super.initState();
    getIndividualTaskPackage();
  }

  @override
  Widget build(BuildContext context) {
    return _buildBody();
  }

  // 列表
  Widget _buildBody(){
      return Container(
        color: const Color(0xFFF1F5F9),
        child: Column(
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
                      Icons.folder_special_rounded,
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
                          '个人作业包',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '共 ${_items.length} 个作业包',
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
            // ========== 作业包列表 ==========
            Expanded(
              child: Container(
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: ListView.separated(
                  itemCount: _items.length,
                  itemBuilder: (context,index){
                    return _itemWidget(_items[index]);
                  }, 
                  separatorBuilder: (context,index) => const SizedBox(height: 10), 
                ),
              ),
            ),
          ],
        ),
      );
    }

  // 数据模板
  Widget _itemWidget(IndividualTaskPackage item) {
    final progressVal = item.progress == 0 ? 0.0 : (item.completeCount! / item.total!);
    final isFullPackage = item.wholePackage!;
    final progressColor = progressVal >= 1.0 ? const Color(0xFF10B981) : const Color(0xFF3B82F6);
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
          // ---------- 顶部渐变条 + 标题 + A/B 徽标 ----------
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1E40AF), Color(0xFF3B82F6)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${item.name}',
                        style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text('${item.station}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    ],
                  ),
                ),
                if (isFullPackage)
                  GestureDetector(
                    onTap: progressVal == 0 ? () => changeABDialog(item) : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        item.ends ?? 'A/B',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: item.ends == 'B' ? Colors.orange : Colors.red,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // ---------- 进度条 ----------
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Row(
              children: [
                const Icon(Icons.track_changes_rounded, size: 16, color: Color(0xFF6B7280)),
                const SizedBox(width: 6),
                const Text('作业进度', style: TextStyle(fontSize: 13, color: Color(0xFF374151), fontWeight: FontWeight.w600)),
                const SizedBox(width: 10),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      backgroundColor: const Color(0xFFE5E7EB),
                      minHeight: 6,
                      valueColor: AlwaysStoppedAnimation(progressColor),
                      value: progressVal.clamp(0.0, 1.0),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text('${item.completeCount}/${item.total}',
                    style: TextStyle(fontSize: 13, color: progressColor, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          // ---------- 底部按钮行 ----------
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 38,
                    child: ElevatedButton(
                      onPressed: () {
                        if(item.progress != 0){
                          showToast('已进行过作业，无法退回作业包');
                        }else{
                          cancelPersonalPackage(item.code).then((value) => {
                            if(value == true){
                              getIndividualTaskPackage()
                            }
                          });
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6B7280),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      child: const Text('取消领活', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 38,
                    child: ElevatedButton(
                      onPressed: () {
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1E40AF),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      child: const Text('继续作业', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return cell;
  }

  // 字体
  TextStyle tileText(val,{bold,col}){
    return TextStyle(
      fontSize: val,
      fontWeight: bold != null?FontWeight.bold : FontWeight.normal,
      color: col
    );
  }

  Future<void> changeABDialog(item) async {
    SmartDialog.show(clickMaskDismiss: false,
      builder: (con){
        return StatefulBuilder(builder: (context, setDialogState) {
          return Container(
            height: 120,
            width: 240,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    SizedBox(
                      width: 80,
                      child: RadioListTile<String>(
                        title: const Text('A'),
                        value: 'A', 
                        groupValue: item.ends, 
                        onChanged: (String? value){
                          setDialogState(() {
                            item.ends = value;
                          });
                        }
                      ),
                    ),
                    SizedBox(
                      width: 80,
                      child: RadioListTile<String>(
                        title: const Text('B'),
                        value: 'B', 
                        groupValue: item.ends, 
                        onChanged: (String? value){
                          setDialogState(() {
                            item.ends = value;
                          });
                        }
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    ElevatedButton.icon(
                      onPressed: (){
                        SmartDialog.dismiss();
                      },
                      label: const Text('取消'),
                      icon:const Icon(Icons.close),
                      style: ButtonStyle(backgroundColor: MaterialStateProperty.all(Colors.grey[200]))
                    ),
                    ElevatedButton.icon(
                      onPressed: (){
                        updateWorkInstructPackage(item).then((value){
                          SmartDialog.dismiss().then((e)=>getIndividualTaskPackage());
                        });
                      },
                      label: const Text('确定'),
                      icon:const Icon(Icons.system_security_update_good_sharp),
                    ),
                  ],
                )
              ],
            ),
          );
        },
      );
    });
  }
}
