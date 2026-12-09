import '../../index.dart';

/// 可复用的故障图片/视频预览对话框组件（已统一支持图片和视频）
class PhotoPreviewDialog {
  /// 显示故障媒体预览对话框（通过 groupId + API 动态加载）
  /// [context] 上下文
  /// [groupId] 媒体组ID
  /// [api] 获取媒体列表的API函数
  static void show(
    BuildContext context,
    String groupId,
    Future<dynamic> Function({Map<String, dynamic>? queryParametrs}) api,
  ) async {
    // 无媒体组ID时直接提示，避免打开空白弹窗
    if (groupId.trim().isEmpty) {
      SmartDialog.showToast('该记录暂无故障图片或视频');
      return;
    }
    final nav = Navigator.of(context);
    SmartDialog.showLoading(msg: '加载中...');
    try {
      Map<String, dynamic> queryParameters = {
        'groupId': groupId,
      };

      var response = await api(queryParametrs: queryParameters);

      // 将List<dynamic>转换为List<Map<String, dynamic>>
      List<Map<String, dynamic>> mediaList = (response as List)
          .map((item) => item as Map<String, dynamic>)
          .toList();

      if (!nav.mounted) {
        SmartDialog.dismiss();
        return;
      }
      SmartDialog.dismiss();

      showDialog(
        context: nav.context,
        builder: (BuildContext context) {
          return _MediaListDialog(mediaList: mediaList);
        },
      );
    } catch (e) {
      SmartDialog.dismiss();
      SmartDialog.showToast('加载失败，请检查网络连接');
    }
  }

  /// 显示故障媒体预览对话框（直接传入已加载的列表）
  static void show2(
    BuildContext context,
    List<dynamic> repairList, {
    String title = '故障视频及图片',
  }) async {
    final nav = Navigator.of(context);
    // 将List<dynamic>转换为List<Map<String, dynamic>>
    List<Map<String, dynamic>> mediaList =
        repairList.map((item) => item as Map<String, dynamic>).toList();

    if (!nav.mounted) return;

    showDialog(
      context: nav.context,
      builder: (BuildContext context) {
        return _MediaListDialog(mediaList: mediaList, title: title);
      },
    );
  }
}

/// 内部通用的媒体列表对话框（区分图片/视频图标 + 调用统一预览）
class _MediaListDialog extends StatelessWidget {
  final List<Map<String, dynamic>> mediaList;
  final String title;
  const _MediaListDialog({required this.mediaList, this.title = '故障视频及图片'});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        height: MediaQuery.of(context).size.height * 0.6,
        width: double.maxFinite,
        child: mediaList.isNotEmpty
            ? ListView.builder(
                itemCount: mediaList.length,
                itemBuilder: (ctx, i) {
                  final media = mediaList[i];
                  final fileName = media['fileName']?.toString() ??
                      media['remark']?.toString();
                  final downloadUrl = media['downloadUrl']?.toString() ??
                      media['dowanloadUrl']?.toString() ??
                      media['url']?.toString() ??
                      '';
                  if (downloadUrl.isEmpty) {
                    AppLogger.logger.w('[媒体预览] 文件缺少下载地址: ${media.toString()}');
                  }
                  final isVideo = ZjcCommonUtils.isVideoMedia(
                    type: media['type'],
                    fileType: media['fileType'],
                    fileName: fileName,
                    downloadUrl: downloadUrl,
                  );
                  return Card(
                    margin: const EdgeInsets.symmetric(
                        vertical: 4, horizontal: 8),
                    elevation: 2,
                    child: ListTile(
                      leading: Icon(
                        isVideo ? Icons.videocam : Icons.image,
                        color: isVideo ? Colors.red : Colors.blue,
                      ),
                      title: Text(
                        '${isVideo ? "视频" : "图片"}${i + 1} 点击查看',
                      ),
                      subtitle: fileName != null && fileName.isNotEmpty
                          ? Text(fileName, maxLines: 1, overflow: TextOverflow.ellipsis)
                          : null,
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                      onTap: () {
                        Navigator.of(context).pop();
                        ZjcCommonUtils.previewNetworkMedia(
                          context,
                          downloadUrl,
                          isVideo: isVideo,
                          fileName: fileName,
                        );
                      },
                      tileColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  );
                },
              )
            : const Center(child: Text('暂无媒体文件')),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
