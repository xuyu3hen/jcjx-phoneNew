import 'dart:developer';

import 'package:jcjx_phone/index.dart';
import 'package:jcjx_phone/zjc_common/widgets/zjc_empty_view.dart';
import 'package:jcjx_phone/zjc_common/widgets/zjc_top_tabbar.dart';

class VehImageViewer extends StatefulWidget{
  const VehImageViewer({super.key});

  @override
  State<VehImageViewer> createState() => _vehImageViewerState();
}

class _vehImageViewerState extends State<VehImageViewer>{

  JtMessage? jtMes;
  List<PhotoData> repairPictureList = [];

  void getByGroupId(val) async {
    try{
      var r = await JtApi().getByGroupId(
        queryParameters: {
          'groupId':val
        }
      );
      if(r.code == 'S_F_S000'&&r.data != null){
        setState(() {
          repairPictureList = r.data!;
        });
      }else{
        showToast('未能获取图片信息');
      }
    }catch(e){
      log('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    jtMes = ModalRoute.of(context)!.settings.arguments as JtMessage;
    return ZjcTopTabBar(
      title: '履历媒体一览',
      tabModelArr: [
        ZjcTopTabBarModel(title: '机统提报', widget: repiarImageViwer('repairPicture')),
        ZjcTopTabBarModel(title: '施修', widget: repiarImageViwer('repairEndPicture')),
        ZjcTopTabBarModel(title: '互检', widget: repiarImageViwer('mutualInspectionPicture')),
        ZjcTopTabBarModel(title: '专检', widget: repiarImageViwer('specialInspectionPicture')),
      ],
      // showCenterLine: true,
      isScrollable: false,
    );
  }

  Widget imageContent(){
    return Text('${jtMes?.reporter}');
  }

  Widget repiarImageViwer(str){
    var jtMesMap = jtMes?.toJson();
    if(jtMesMap?['$str'] == null){
      return const ZjcEmptyView(text:'暂未上传媒体');
    }else if(jtMesMap?['$str'] != null && repairPictureList.isEmpty){
      getByGroupId(jtMesMap?['$str']);
      return Container(
        padding: const EdgeInsets.all(16.0),
        alignment: Alignment.center,
        child: 
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            const SizedBox(
              width: 40.0,
              height: 40.0,
              child: CircularProgressIndicator(
                strokeWidth: 4.0,
              )),
            const SizedBox(
              height: 20.0,
            ),
            Text('正在获取媒体信息',
              style: TextStyle(color: Colors.blue[700]),
            ),
          ],
        )
      );
    }else{
      return _MediaGridView(pictureList: repairPictureList);
    }
  }
}

/// 媒体网格视图：图片显示缩略图，视频显示封面+播放图标，点击统一预览
class _MediaGridView extends StatelessWidget {
  final List<PhotoData> pictureList;
  const _MediaGridView({required this.pictureList});

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 6,
        mainAxisSpacing: 6,
        childAspectRatio: 1.0,
      ),
      itemCount: pictureList.length,
      itemBuilder: (ctx, index) {
        final item = pictureList[index];
        final fileName = item.fileName;
        final isVideo = ZjcCommonUtils.isVideoMedia(
          fileType: item.fileType,
          fileName: fileName,
          downloadUrl: item.downloadUrl,
        );
        final fullUrl = ZjcCommonUtils.buildFileServerUrl(item.downloadUrl);

        return GestureDetector(
          onTap: () {
            ZjcCommonUtils.previewNetworkMedia(
              context,
              item.downloadUrl ?? '',
              isVideo: isVideo,
              fileName: fileName,
            );
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 图片缩略图 / 视频占位
              isVideo
                  ? Container(
                      color: Colors.black87,
                      alignment: Alignment.center,
                      child: const Icon(Icons.videocam, color: Colors.white70, size: 36),
                    )
                  : Image.network(
                      fullUrl,
                      fit: BoxFit.cover,
                      headers: ZjcCommonUtils.authHeaders,
                      errorBuilder: (_, __, ___) => Container(
                        color: Colors.grey[300],
                        alignment: Alignment.center,
                        child: const Icon(Icons.broken_image, size: 32, color: Colors.grey),
                      ),
                    ),
              // 视频播放图标覆盖
              if (isVideo)
                const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 40)),
              // 类型标签
              Positioned(
                top: 4,
                left: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: isVideo ? Colors.redAccent : Colors.blueAccent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    isVideo ? '视频' : '图片',
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}