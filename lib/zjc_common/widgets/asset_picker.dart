/// ZjcAssetPicker - 统一的拍照/录像选择组件
///
/// 功能：
/// - 短按 → 直接打开微信风格相机（短按拍照、长按录像）
/// - 长按 → 从相册选择（allowAlbum=true 时）
/// - 点击缩略图 → 全屏预览（统一用 previewLocalMedia，不依赖 MediaStore）
///
/// 使用示例：
/// ```dart
/// ZjcAssetPicker(
///   assetType: AssetType.imageAndVideo,
///   maxAssets: 9,
///   selectedAssets: _assets,
///   allowAlbum: false,
///   callBack: (list) => setState(() => _assets = list),
/// )
/// ```

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:logger/logger.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';
import 'package:wechat_camera_picker/wechat_camera_picker.dart';

import '../utils/common_utils.dart';
import '../utils/zjc_device_utils.dart';
import '../utils/zjc_permission_utils.dart';
import 'zjc_progress_hud.dart';
import '/config/colors.dart';

final _logger = Logger();

enum AssetType { image, video, imageAndVideo }

class ZjcAssetPicker extends StatefulWidget {
  const ZjcAssetPicker({
    super.key,
    this.assetType = AssetType.image,
    this.maxAssets = 9,
    this.lineCount = 3,
    this.itemSpace = 5.0,
    this.maximumRecordingDuration = const Duration(seconds: 15),
    this.bgColor = Colors.transparent,
    this.callBack,
    required this.selectedAssets,
    this.allowAlbum = true,
  });

  final AssetType assetType;
  final int maxAssets;
  final int lineCount;
  final double itemSpace;
  final Duration? maximumRecordingDuration;
  final Color bgColor;
  final List<AssetEntity> selectedAssets;
  final bool allowAlbum;
  final ValueChanged<List<AssetEntity>>? callBack;

  @override
  State<ZjcAssetPicker> createState() => _ZjcAssetPickerState();
}

class _ZjcAssetPickerState extends State<ZjcAssetPicker> {
  Color? _themeColor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 只初始化一次；didChangeDependencies 可能被多次调用
    _themeColor ??= KColors.dynamicColor(
        context, Theme.of(context).primaryColor, KColors.kThemeColor);
  }

  @override
  Widget build(BuildContext context) {
    final bool atMax = widget.selectedAssets.length >= widget.maxAssets;
    final int itemCount = atMax ? widget.selectedAssets.length : widget.selectedAssets.length + 1;

    return Container(
      color: widget.bgColor,
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.all(widget.itemSpace),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: widget.lineCount,
          crossAxisSpacing: widget.itemSpace,
          mainAxisSpacing: widget.itemSpace,
          childAspectRatio: 1.0,
        ),
        itemCount: itemCount,
        itemBuilder: (ctx, index) {
          if (!atMax && index == itemCount - 1) {
            return _AddBtn(
              onTap: _openCamera,
              onLongPress: widget.allowAlbum ? _openAlbum : null,
            );
          }
          return _AssetItem(
            asset: widget.selectedAssets[index],
            onTap: () => _previewAsset(index),
            onDelete: () => _deleteAsset(index),
          );
        },
      ),
    );
  }

  // ========================================================
  // 拍照 / 录像（统一入口：短按拍照、长按录像，微信风格）
  // ========================================================
  Future<void> _openCamera() async {
    if (!ZjcDeviceUtils.isMobile) {
      ZjcProgressHUD.showText('当前平台暂不支持');
      return;
    }
    // 连点防护：相机打开前有较长等待，重复进入会叠出多个相机页面
    if (!ZjcCommonUtils.acquireCameraOpenSlot()) return;
    try {
      if (!await ZjcPermissionUtils.camera()) return;
      // 视频场景才需要麦克风
      if (widget.assetType != AssetType.image && !await ZjcPermissionUtils.microphone()) return;

      // 打开前统一防护：等 App 回到前台、当前帧绘制完成，避开黑屏首帧
      await ZjcCommonUtils.prepareCameraOpen();
      if (!mounted) return;

      final AssetEntity? result = await ZjcCommonUtils.openCameraWithRetry(
        () => CameraPicker.pickFromCamera(
          context,
          pickerConfig: CameraPickerConfig(
            enableRecording: widget.assetType != AssetType.image,
            onlyEnableRecording: widget.assetType == AssetType.video,
            maximumRecordingDuration: widget.maximumRecordingDuration,
          ),
        ),
      );
      if (result != null && mounted) {
        setState(() {
          widget.selectedAssets.add(result);
          widget.callBack?.call(widget.selectedAssets);
        });
      }
    } catch (_) {
      ZjcProgressHUD.showText('无法打开相机，请检查权限设置');
    } finally {
      ZjcCommonUtils.releaseCameraOpenSlot();
    }
  }

  // ========================================================
  // 相册选择
  // ========================================================
  Future<void> _openAlbum() async {
    if (!ZjcDeviceUtils.isMobile) {
      ZjcProgressHUD.showText('当前平台暂不支持');
      return;
    }
    if (!await ZjcPermissionUtils.photos()) return;

    final requestType = widget.assetType == AssetType.image
        ? RequestType.image
        : widget.assetType == AssetType.video
            ? RequestType.video
            : RequestType.common;

    final List<AssetEntity>? result = await AssetPicker.pickAssets(
      context,
      pickerConfig: AssetPickerConfig(
        maxAssets: widget.maxAssets,
        requestType: requestType,
        selectedAssets: widget.selectedAssets,
        themeColor: _themeColor,
      ),
    );
    if (result != null && mounted) {
      setState(() {
        widget.selectedAssets
          ..clear()
          ..addAll(result);
        widget.callBack?.call(result);
      });
    }
  }

  // ========================================================
  // 删除
  // ========================================================
  void _deleteAsset(int index) {
    setState(() {
      widget.selectedAssets.removeAt(index);
      widget.callBack?.call(widget.selectedAssets);
    });
  }

  // ========================================================
  // 全屏预览（统一用 previewLocalMedia，不走 AssetPickerViewer）
  // ========================================================
  Future<void> _previewAsset(int index) async {
    final asset = widget.selectedAssets[index];
    final File? file = await asset.file;
    if (file == null) {
      _logger.e('[ZjcAssetPicker] 无法读取 asset.file, index=$index');
      if (mounted) ZjcProgressHUD.showText('无法读取文件');
      return;
    }
    if (!await file.exists()) {
      _logger.w('[ZjcAssetPicker] 文件不存在: ${file.path}');
      if (mounted) ZjcProgressHUD.showText('文件已失效');
      return;
    }
    if (!mounted) return;
    await ZjcCommonUtils.previewLocalMedia(
      context,
      file.path,
      isVideo: asset.type == AssetType.video,
    );
  }
}

// ============================================================
// 添加按钮（+）
// ============================================================
class _AddBtn extends StatelessWidget {
  const _AddBtn({required this.onTap, this.onLongPress});

  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.grey[100],
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.grey),
        ),
        child: const Icon(Icons.add_a_photo_outlined, size: 50),
      ),
    );
  }
}

// ============================================================
// 单个资源卡片（缩略图 + 右上角删除按钮）
// ============================================================
class _AssetItem extends StatelessWidget {
  const _AssetItem({
    required this.asset,
    required this.onTap,
    required this.onDelete,
  });

  final AssetEntity asset;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        children: [
          Positioned.fill(child: _AssetThumbnail(asset: asset)),
          Positioned(
            top: 0,
            right: 0,
            child: GestureDetector(
              onTap: onDelete,
              child: const Icon(Icons.delete, color: Colors.black54),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// 缩略图（图片优先读 file，视频用缩略数据）
// ============================================================
class _AssetThumbnail extends StatelessWidget {
  const _AssetThumbnail({required this.asset});

  final AssetEntity asset;

  @override
  Widget build(BuildContext context) {
    if (asset.type == AssetType.video) {
      return Stack(
        fit: StackFit.expand,
        children: [
          FutureBuilder<Uint8List?>(
            future: asset.thumbnailDataWithSize(const ThumbnailSize(300, 300)),
            builder: (ctx, snap) {
              final bytes = snap.data;
              if (bytes != null) return Image.memory(bytes, fit: BoxFit.cover);
              return Container(color: Colors.black87);
            },
          ),
          const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 40)),
        ],
      );
    }
    // 图片
    return FutureBuilder<File?>(
      future: asset.file,
      builder: (ctx, snap) {
        final file = snap.data;
        if (file != null) {
          return Image.file(file, fit: BoxFit.cover, cacheWidth: 300, gaplessPlayback: true);
        }
        // 回退到缩略数据
        return FutureBuilder<Uint8List?>(
          future: asset.thumbnailDataWithSize(const ThumbnailSize(300, 300)),
          builder: (ctx2, s2) {
            final bytes = s2.data;
            if (bytes != null) return Image.memory(bytes, fit: BoxFit.cover);
            return Container(color: Colors.grey[200]);
          },
        );
      },
    );
  }
}
