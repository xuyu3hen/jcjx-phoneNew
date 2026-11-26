
///  description:  公共工具类

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:dio/dio.dart' show Options, ResponseType;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:logger/logger.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart' as vt;
import 'package:wechat_camera_picker/wechat_camera_picker.dart';
import '../../../index.dart' hide AssetType;
import '../utils/zjc_device_utils.dart';
import '../utils/zjc_permission_utils.dart';
import '../widgets/zjc_progress_hud.dart';

final _logger = Logger();

class ZjcCommonUtils {
  /// 相机打开互斥标记：打开相机前要做权限检查、等 App 回到前台、等当前帧绘制，
  /// 并留出相机初始化缓冲，这段时间内重复点击会再次进入打开流程，最终叠出多个
  /// 相机页面；逐个返回时会连带把下层页面一起退掉（表现为反复自动退出）。
  static bool _cameraOpening = false;

  /// 占用相机打开名额；已有相机正在打开时返回 false
  static bool acquireCameraOpenSlot() {
    if (_cameraOpening) return false;
    _cameraOpening = true;
    return true;
  }

  /// 释放相机打开名额
  static void releaseCameraOpenSlot() {
    _cameraOpening = false;
  }

  /// 打开微信风格相机：默认短按拍照、长按录像
  /// [maxRecordDuration] 最长录像时长
  /// [resolutionPreset] 拍摄分辨率预设（3.8 版本拍照与录像共用该预设）
  /// [compressImageMaxSide] 非空时把拍照结果按最长边压缩后落盘，避免上传原图
  /// [compressImageQuality] 压缩质量 1-100
  /// [enableRecording] 是否允许录像，false 时只能拍照（不申请麦克风权限）
  /// 返回一个记录 ({file: XFile, isVideo: bool, size: int})，用户取消或失败返回 null
  static Future<Map<String, dynamic>?> openWechatCamera(
    BuildContext context, {
    Duration? maxRecordDuration,
    ResolutionPreset resolutionPreset = ResolutionPreset.max,
    int? compressImageMaxSide,
    int compressImageQuality = 85,
    bool enableRecording = true,
  }) async {
    if (!ZjcDeviceUtils.isMobile) {
      ZjcProgressHUD.showText('当前平台暂不支持');
      return null;
    }
    // 连点防护：相机打开前有较长等待，重复进入会叠出多个相机页面
    if (!acquireCameraOpenSlot()) return null;
    try {
      // 相机权限
      final okCamera = await ZjcPermissionUtils.camera();
      if (!okCamera) return null;
      // 麦克风权限（仅录像需要）
      if (enableRecording) {
        final okMic = await ZjcPermissionUtils.microphone();
        if (!okMic) return null;
      }

      // 打开前统一防护：等 App 回到前台、当前帧绘制完成，避开黑屏首帧
      await prepareCameraOpen();
      if (!context.mounted) return null;

      AssetEntity? entity;
      try {
        entity = await openCameraWithRetry(() => CameraPicker.pickFromCamera(
              context,
              pickerConfig: CameraPickerConfig(
                enableRecording: enableRecording,
                maximumRecordingDuration: maxRecordDuration,
                resolutionPreset: resolutionPreset,
              ),
            ));
      } catch (_) {
        ZjcProgressHUD.showText('无法打开相机，请检查权限设置');
        return null;
      }

      if (entity == null) return null;

      final File? file = await entity.file;
      if (file == null) {
        ZjcProgressHUD.showText('获取文件失败');
        return null;
      }

      final bool exists = await file.exists();
      final int size = exists ? await file.length() : -1;
      _logger.i('[openWechatCamera] path=${file.path}, exists=$exists, size=$size, type=${entity.type}');

      final bool isVideo = entity.type == AssetType.video;

      // 图片在采集端就压缩：上传体积可降到原图的 1/10 左右
      String mediaPath = file.path;
      int mediaSize = size;
      if (!isVideo && compressImageMaxSide != null) {
        // 压缩需要时间，期间给出明确反馈，避免用户误以为卡死而点返回
        ZjcProgressHUD.showLoadingText('正在处理照片...');
        try {
          final compressed = await _compressAssetImage(
            entity,
            maxSide: compressImageMaxSide,
            quality: compressImageQuality,
          );
          if (compressed != null) {
            final compressedSize = await File(compressed).length();
            if (size > 0 && compressedSize >= size) {
              // 压缩后没变小，保留原图
              try {
                await File(compressed).delete();
              } catch (_) {}
            } else {
              mediaPath = compressed;
              mediaSize = compressedSize;
              _logger.i('[openWechatCamera] 图片已压缩 size=$size -> $mediaSize');
            }
          }
        } finally {
          ZjcProgressHUD.hide();
        }
      }

      return {
        'file': XFile(mediaPath),
        'isVideo': isVideo,
        'size': mediaSize,
      };
    } finally {
      releaseCameraOpenSlot();
    }
  }

  /// 打开相机前的统一准备：等 App 回到前台、当前帧绘制完成，并留出相机初始化缓冲。
  /// 权限弹窗刚关闭或页面转场动画中创建原生预览，会出现黑屏首帧。
  static Future<void> prepareCameraOpen() async {
    await _waitForAppResumed();
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  /// 打开相机并自动重试一次：首次创建预览偶发失败（相机未完全释放 / Activity 刚恢复）。
  /// 用户主动取消返回 null；两次都失败时抛出异常，由调用方提示。
  static Future<T?> openCameraWithRetry<T>(Future<T?> Function() open) async {
    try {
      return await open();
    } catch (_) {
      _logger.w('[相机] 首次打开失败，500ms 后重试一次');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      return await open();
    }
  }

  /// 用系统缩略图能力把相册资源压成指定最长边/质量的 JPEG 并写入临时目录，
  /// 平台侧完成解码与缩放，避免在 Dart 主 isolate 里处理大图。
  /// 失败返回 null，调用方回退原图。
  static Future<String?> _compressAssetImage(
    AssetEntity entity, {
    required int maxSide,
    int quality = 85,
  }) async {
    try {
      final bytes = await entity.thumbnailDataWithSize(
        ThumbnailSize(maxSide, maxSide),
        quality: quality,
      );
      if (bytes == null || bytes.isEmpty) return null;
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/inspection_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(10000)}.jpg';
      final target = File(path);
      await target.writeAsBytes(bytes, flush: false);
      if (await target.length() <= 0) return null;
      return path;
    } catch (e) {
      _logger.w('[openWechatCamera] 图片压缩失败，回退原图: $e');
      return null;
    }
  }

  /// 等待 App 回到前台（权限弹窗关闭 / 页面转场后 Activity 需要时间恢复），最多等 3 秒
  static Future<void> _waitForAppResumed() async {
    final binding = WidgetsBinding.instance;
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (binding.lifecycleState != AppLifecycleState.resumed &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// 预览本地照片或视频（点击缩略图全屏预览）
  /// [file] 本地文件路径
  /// [isVideo] 是否为视频文件
  static Future<void> previewLocalMedia(
    BuildContext context,
    String file, {
    bool isVideo = false,
  }) async {
    // 预览前验证文件是否存在，避免打开空 Dialog
    final f = File(file);
    final exists = await f.exists();
    _logger.i('[previewLocalMedia] path=$file, exists=$exists, isVideo=$isVideo');
    if (!exists) {
      if (context.mounted) {
        ZjcProgressHUD.showText('文件不存在，无法预览');
      }
      return;
    }
    if (!context.mounted) return;
    return showDialog(
      context: context,
      builder: (ctx) => _LocalMediaPreviewDialog(
        file: file,
        isVideo: isVideo,
      ),
    );
  }
  /// 作业项点全部完成后的轻量反馈
  /// 自动消失、无需点击，只在最后一项完成时出现一次，避免打断现场作业
  /// [count] 本次完成的项点数量
  static Future<void> showAllPointsCompleted(
    BuildContext context, {
    required int count,
  }) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: '全部项点已完成',
      barrierColor: Colors.black.withOpacity(0.2),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => _AllPointsCompletedTip(count: count),
      transitionBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeIn,
        );
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.86, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  /// 获取随机整数（默认包含最大最小值）
  static int getRandomInt(int min, int max, {bool inclusiveMin = true, bool inclusiveMax = true}) {
    assert(min <= max, 'Min must be less than or equal to Max，Invalid arguments: min=$min, max=$max');
    int minVal = inclusiveMin ? min : min + 1;
    int maxVal = inclusiveMax ? max : max - 1;
    return minVal + Random.secure().nextInt(maxVal - minVal + 1);
  }

  /// 获取随机小数（默认包含最大最小值）
  static double getRandomDouble(double min, double max, {bool inclusiveMin = true, bool inclusiveMax = true}) {
    assert(min <= max, 'Min must be less than or equal to Max，Invalid arguments: min=$min, max=$max');
    double minVal = inclusiveMin ? min : min + 0.0000000001;
    double maxVal = inclusiveMax ? max : max - 0.0000000001;
    return minVal + Random.secure().nextDouble() * (maxVal - minVal);
  }

  /// 打开链接
  static Future<void> launchWebURL(String url) async {
    final Uri uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      ZjcProgressHUD.showText('打开链接失败！');
    }
  }

  /// 调起拨号页
  static Future<void> launchTelURL(String phone) async {
    final Uri uri = Uri.parse('tel:$phone');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      ZjcProgressHUD.showText('拨号失败！');
    }
  }

  /// 退出应用程序
  static void exitAndroidApp() async {
    // await SystemChannels.platform.invokeMethod('SystemNavigator.pop');
    await SystemNavigator.pop();
  }

  /// 退出应用程序
  static void exitApp() {
    exit(0);
  }

  static Timer? _debounceTimer;

  /// 防抖 (传入所要防抖的方法/回调与延迟时间)
  static void debounce(Function func, [int delay = 500]) {
    if (_debounceTimer != null) {
      _debounceTimer?.cancel();
    }
    _debounceTimer = Timer(Duration(milliseconds: delay), () {
      func.call();
      _debounceTimer = null;
    });
  }

  /// 防抖 (传入所要防抖的方法/回调与延迟时间)
  static debounce2(Function func, [int delay = 500]) {
    Timer? timer;
    return () {
      if (timer != null) {
        timer?.cancel();
      }
      timer = Timer(Duration(milliseconds: delay), () {
        func.call();
        timer = null;
      });
    };
  }

  /// 录入框防抖 (传入所要防抖的方法/回调与延迟时间)
  static debounceInput(Function(dynamic) func, [int delay = 500]) {
    Timer? timer;
    return (dynamic value) {
      if (timer != null) {
        timer?.cancel();
      }
      timer = Timer(Duration(milliseconds: delay), () {
        func.call(value);
        timer = null;
      });
    };
  }

  static Timer? _throttleTimer;
  static bool _throttleFlag = true;

  /// 节流 (传入所要节流的方法/回调与延迟时间)
  static void throttle(Function func, [int delay = 500]) {
    if (_throttleFlag) {
      func.call();
      _throttleFlag = false;
      return;
    }
    if (_throttleTimer != null) {
      return;
    }
    _throttleTimer = Timer(Duration(milliseconds: delay), () {
      func.call();
      _throttleTimer = null;
    });
  }

  /// 节流 (传入所要节流的方法/回调与延迟时间)
  static throttle2(Function func, [int delay = 500]) {
    Timer? timer;
    bool firstTime = true;
    return () {
      if (firstTime) {
        func.call();
        firstTime = false;
        return;
      }
      if (timer != null) {
        return;
      }
      timer = Timer(Duration(milliseconds: delay), () {
        func.call();
        timer = null;
      });
    };
  }

  /// 节流 (传入所要节流的方法/回调与延迟时间)
  static throttle3(Function func, [int delay = 500]) {
    Timer? timer;
    bool isExecuting = false;
    return () {
      if (isExecuting) return;
      isExecuting = true;
      timer?.cancel();
      timer = Timer(Duration(milliseconds: delay), () {
        func.call();
        isExecuting = false;
      });
    };
  }

  // ========================================================
  // 网络媒体（服务器 URL）工具
  // ========================================================

  /// 判断是否为视频类型（统一识别：type 字段、fileType 字段、文件名/URL 扩展名）
  static bool isVideoMedia({
    dynamic type,
    dynamic fileType,
    String? fileName,
    String? downloadUrl,
  }) {
    final t = '$type'.toLowerCase();
    final ft = '$fileType'.toLowerCase();
    if (t == 'video' || ft == 'video') return true;
    const videoExts = ['.mp4', '.mov', '.avi', '.mkv', '.webm', '.m4v', '.3gp', '.flv', '.wmv'];
    final nameOrUrl = (fileName ?? downloadUrl ?? '').toLowerCase();
    return videoExts.any((ext) => nameOrUrl.endsWith(ext));
  }

  /// 从后端返回的相对路径构造完整的文件服务器直链 URL
  /// 会自动处理已经是 http(s) 开头的完整 URL
  static String buildFileServerUrl(String? path) {
    if (path == null || path.trim().isEmpty) return '';
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    final base = (F.appBaseURL).replaceAll(RegExp(r'/+$'), '');
    // release 环境网关统一前缀（与 AppApi 请求拦截器保持一致），否则线上取文件会 404
    final prefix = F.apiPrefix;
    final encoded = Uri.encodeComponent(path);
    return '$base$prefix/fileserver/FileOperation/generalDownloadFile?url=$encoded';
  }

  /// 获取统一的鉴权请求头（图片/视频网络请求都需要）
  static Map<String, String> get authHeaders {
    final token = Global.profile.accessToken ?? '';
    final bearer = Global.profile.data?.accessToken ?? '';
    return {
      if (token.isNotEmpty) 'token': token,
      if (bearer.isNotEmpty) 'Authorization': bearer,
    };
  }

  /// 预览网络图片或视频（全屏）
  /// [context] 上下文
  /// [url] 完整的可访问 URL 或后端返回的相对 path（会自动构造）
  /// [isVideo] 是否为视频；为 null 时自动从 fileName/url 扩展名推断
  /// [fileName] 可选，用于视频类型自动推断
  static Future<void> previewNetworkMedia(
    BuildContext context,
    String url, {
    bool? isVideo,
    String? fileName,
  }) async {
    if (url.isEmpty) {
      ZjcProgressHUD.showText('文件 URL 为空');
      return;
    }
    final fullUrl = buildFileServerUrl(url);
    final detectedIsVideo = isVideo ??
        isVideoMedia(downloadUrl: fullUrl, fileName: fileName);
    _logger.i('[媒体预览] 原始地址=$url 完整地址=$fullUrl 是否视频=$detectedIsVideo');

    if (!context.mounted) return;
    return showDialog(
      context: context,
      builder: (ctx) => _NetworkMediaPreviewDialog(
        url: fullUrl,
        path: url,
        isVideo: detectedIsVideo,
        fileName: fileName,
      ),
    );
  }

  /// 预览多张网络图片（全屏、可左右滑动、可双指缩放）
  /// [paths] 后端返回的相对 path 列表；[initialIndex] 起始下标
  static Future<void> previewNetworkImages(
    BuildContext context,
    List<String> paths, {
    int initialIndex = 0,
  }) {
    final valid = paths.where((e) => e.isNotEmpty).toList();
    if (valid.isEmpty) {
      ZjcProgressHUD.showText('暂无可预览的照片');
      return Future.value();
    }
    final start = initialIndex.clamp(0, valid.length - 1);
    return showDialog(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => _NetworkImagesGallery(
        paths: valid,
        initialIndex: start,
      ),
    );
  }

  /// 通过 dio 拉取图片字节：复用 release 环境的自签 CA 与网关前缀，
  /// 避免 Image.network 在线上因证书/前缀问题加载不到图片
  static Future<Uint8List?> loadImageBytes(String path) async {
    try {
      final r = await AppApi.dio.get(
        '/fileserver/FileOperation/previewImage',
        queryParameters: {'url': path},
        options: Options(responseType: ResponseType.bytes),
      );
      final data = r.data;
      if (data is Uint8List) return data;
      if (data is List<int>) return Uint8List.fromList(data);
      _logger.w('[媒体预览] 图片字节为空 url=$path 返回类型=${data.runtimeType}');
    } catch (e) {
      _logger.e('[媒体预览] 图片下载失败 url=$path error=$e');
    }
    return null;
  }
}

/// 网络图片/视频预览对话框（复用本地版 UI，只是数据源换成 URL + auth headers）
class _NetworkMediaPreviewDialog extends StatefulWidget {
  final String url;
  /// 后端返回的原始地址，用于通过 dio 下载（带上环境证书与网关前缀）
  final String path;
  final bool isVideo;
  final String? fileName;
  const _NetworkMediaPreviewDialog({
    required this.url,
    required this.path,
    required this.isVideo,
    this.fileName,
  });

  @override
  State<_NetworkMediaPreviewDialog> createState() =>
      _NetworkMediaPreviewDialogState();
}

class _NetworkMediaPreviewDialogState extends State<_NetworkMediaPreviewDialog> {
  VideoPlayerController? _videoController;
  bool _videoInitialized = false;
  bool _videoHasError = false;
  Uint8List? _imageBytes;
  bool _imageLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.isVideo) {
      _initVideo();
    } else {
      _loadImage();
    }
  }

  /// 图片优先走 dio 下载字节（线上 https 自签证书 + 网关前缀都能正确处理），
  /// dio 失败时再退回 Image.network 直连完整地址
  Future<void> _loadImage() async {
    _imageLoading = true;
    final bytes = await ZjcCommonUtils.loadImageBytes(widget.path);
    if (!mounted) return;
    setState(() {
      _imageBytes = bytes;
      _imageLoading = false;
    });
  }

  void _onVideoChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _initVideo() async {
    try {
      _videoController = VideoPlayerController.networkUrl(
        Uri.parse(widget.url),
        httpHeaders: ZjcCommonUtils.authHeaders,
      );
      _videoController!.addListener(_onVideoChanged);
      await _videoController!.initialize();
      if (mounted) {
        setState(() => _videoInitialized = true);
        _videoController!.play();
      }
    } catch (e) {
      _logger.e('[NetworkPreview] 视频初始化失败: $e, url=${widget.url}');
      if (mounted) setState(() => _videoHasError = true);
    }
  }

  @override
  void dispose() {
    _videoController?.removeListener(_onVideoChanged);
    _videoController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.black,
      insetPadding: EdgeInsets.zero,
      child: Container(
        width: double.infinity,
        height: double.infinity,
        color: Colors.black,
        child: Stack(
          children: [
            Positioned.fill(child: _buildContent()),
            Positioned(
              top: 16,
              right: 16,
              child: SafeArea(
                child: CircleAvatar(
                  backgroundColor: Colors.black54,
                  child: IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
            ),
            if (widget.isVideo && _videoInitialized && _videoController != null)
              Positioned(
                bottom: 16,
                left: 16,
                right: 16,
                child: _buildVideoControls(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (widget.isVideo) {
      if (_videoHasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Icons.error_outline, size: 60, color: Colors.white54),
              SizedBox(height: 12),
              Text('视频加载失败', style: TextStyle(color: Colors.white70)),
            ],
          ),
        );
      }
      if (!_videoInitialized || _videoController == null) {
        return const Center(child: CircularProgressIndicator(color: Colors.white));
      }
      return Center(
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: _videoController!.value.size.width > 0
                ? _videoController!.value.size.width
                : 320,
            height: _videoController!.value.size.height > 0
                ? _videoController!.value.size.height
                : 240,
            child: VideoPlayer(_videoController!),
          ),
        ),
      );
    }
    if (_imageLoading) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    // dio 已拿到字节：直接展示，避免线上证书校验失败
    if (_imageBytes != null) {
      return Center(
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 4.0,
          child: Image.memory(_imageBytes!, fit: BoxFit.contain),
        ),
      );
    }
    return Center(
      child: InteractiveViewer(
        minScale: 0.5,
        maxScale: 4.0,
        child: Image.network(
          widget.url,
          fit: BoxFit.contain,
          headers: ZjcCommonUtils.authHeaders,
          errorBuilder: (context, error, stackTrace) {
            _logger.e('[NetworkPreview] 图片加载失败: url=${widget.url}, error=$error');
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Icon(Icons.broken_image, size: 60, color: Colors.white54),
                  SizedBox(height: 12),
                  Text('图片加载失败', style: TextStyle(color: Colors.white70)),
                ],
              ),
            );
          },
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return const Center(child: CircularProgressIndicator(color: Colors.white));
          },
        ),
      ),
    );
  }

  Widget _buildVideoControls() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          IconButton(
            icon: Icon(
              _videoController!.value.isPlaying ? Icons.pause : Icons.play_arrow,
              color: Colors.white,
            ),
            onPressed: () {
              setState(() {
                if (_videoController!.value.isPlaying) {
                  _videoController!.pause();
                } else {
                  _videoController!.play();
                }
              });
            },
          ),
          Expanded(
            child: VideoProgressIndicator(
              _videoController!,
              allowScrubbing: true,
              colors: const VideoProgressColors(
                playedColor: Colors.white,
                bufferedColor: Colors.white38,
                backgroundColor: Colors.white24,
              ),
            ),
          ),
          Text(
            '${_formatDuration(_videoController!.value.position)} / ${_formatDuration(_videoController!.value.duration)}',
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ],
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

/// 本地图片/视频预览对话框
class _LocalMediaPreviewDialog extends StatefulWidget {
  final String file;
  final bool isVideo;
  const _LocalMediaPreviewDialog({required this.file, required this.isVideo});

  @override
  State<_LocalMediaPreviewDialog> createState() =>
      _LocalMediaPreviewDialogState();
}

class _LocalMediaPreviewDialogState extends State<_LocalMediaPreviewDialog> {
  VideoPlayerController? _videoController;
  bool _videoInitialized = false;

  @override
  void initState() {
    super.initState();
    if (widget.isVideo) {
      _initVideo();
    }
  }

  void _onVideoChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _initVideo() async {
    _videoController = VideoPlayerController.file(File(widget.file));
    _videoController!.addListener(_onVideoChanged);
    await _videoController!.initialize();
    if (mounted) {
      setState(() => _videoInitialized = true);
      _videoController!.play();
    }
  }

  @override
  void dispose() {
    // 用同一个命名函数引用才能正确移除！
    _videoController?.removeListener(_onVideoChanged);
    _videoController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.black,
      insetPadding: EdgeInsets.zero,
      child: Container(
        width: double.infinity,
        height: double.infinity,
        color: Colors.black,
        child: Stack(
          children: [
            // 图片或视频
            Positioned.fill(child: _buildContent()),
            // 关闭按钮
            Positioned(
              top: 16,
              right: 16,
              child: SafeArea(
                child: CircleAvatar(
                  backgroundColor: Colors.black54,
                  child: IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
            ),
            // 视频播放控制
            if (widget.isVideo && _videoInitialized && _videoController != null)
              Positioned(
                bottom: 16,
                left: 16,
                right: 16,
                child: _buildVideoControls(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (widget.isVideo) {
      if (!_videoInitialized || _videoController == null) {
        return const Center(child: CircularProgressIndicator(color: Colors.white));
      }
      return Center(
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: _videoController!.value.size.width > 0
                ? _videoController!.value.size.width
                : 320,
            height: _videoController!.value.size.height > 0
                ? _videoController!.value.size.height
                : 240,
            child: VideoPlayer(_videoController!),
          ),
        ),
      );
    }
    // 图片：Center + InteractiveViewer + Image.file（标准全屏预览写法）
    return Center(
      child: InteractiveViewer(
        minScale: 0.5,
        maxScale: 4.0,
        child: Image.file(
          File(widget.file),
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) {
            _logger.e('图片加载失败: path=${widget.file}, error=$error');
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Icon(Icons.broken_image, size: 60, color: Colors.white54),
                  SizedBox(height: 12),
                  Text('图片加载失败', style: TextStyle(color: Colors.white70)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildVideoControls() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          IconButton(
            icon: Icon(
              _videoController!.value.isPlaying
                  ? Icons.pause
                  : Icons.play_arrow,
              color: Colors.white,
            ),
            onPressed: () {
              setState(() {
                if (_videoController!.value.isPlaying) {
                  _videoController!.pause();
                } else {
                  _videoController!.play();
                }
              });
            },
          ),
          Expanded(
            child: VideoProgressIndicator(
              _videoController!,
              allowScrubbing: true,
              colors: const VideoProgressColors(
                playedColor: Colors.white,
                bufferedColor: Colors.white38,
                backgroundColor: Colors.white24,
              ),
            ),
          ),
          Text(
            '${_formatDuration(_videoController!.value.position)} / ${_formatDuration(_videoController!.value.duration)}',
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ],
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

/// 视频封面缩略图组件（自动提取视频第一帧作为封面）
class VideoCoverWidget extends StatefulWidget {
  final String videoPath;
  final double width;
  final double height;
  const VideoCoverWidget({
    super.key,
    required this.videoPath,
    this.width = 80,
    this.height = 80,
  });

  @override
  State<VideoCoverWidget> createState() => _VideoCoverWidgetState();
}

class _VideoCoverWidgetState extends State<VideoCoverWidget> {
  late Future<Uint8List?> _coverFuture;

  @override
  void initState() {
    super.initState();
    _coverFuture = _extractCover();
  }

  Future<Uint8List?> _extractCover() async {
    // 检查源文件是否存在
    final file = File(widget.videoPath);
    if (!await file.exists()) {
      _logger.e('[VideoCover] 视频文件不存在: ${widget.videoPath}');
      return null;
    }
    _logger.i('[VideoCover] 开始提取封面: ${widget.videoPath}');
    try {
      final bytes = await vt.VideoThumbnail.thumbnailData(
        video: widget.videoPath,
        imageFormat: vt.ImageFormat.JPEG,
        maxHeight: 200,
        quality: 80,
      );
      if (bytes != null && bytes.isNotEmpty) {
        _logger.i('[VideoCover] 封面提取成功: ${bytes.length} bytes');
        return bytes;
      }
      _logger.w('[VideoCover] thumbnailData 返回空');
      return null;
    } catch (e, stack) {
      _logger.e('[VideoCover] 提取封面失败: $e\n$stack');
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _coverFuture,
      builder: (ctx, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return Container(
            width: widget.width,
            height: widget.height,
            color: Colors.black12,
            child: const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final bytes = snap.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(
            bytes,
            width: widget.width,
            height: widget.height,
            fit: BoxFit.cover,
            gaplessPlayback: true, // 避免 reload 闪烁
          );
        }
        // 提取失败，显示默认图标
        return Container(
          width: widget.width,
          height: widget.height,
          color: Colors.black12,
          child: const Icon(Icons.video_library, size: 30, color: Colors.blue),
        );
      },
    );
  }
}

/// 全部项点完成提示（自动关闭，无需用户操作）
class _AllPointsCompletedTip extends StatefulWidget {
  final int count;
  const _AllPointsCompletedTip({required this.count});

  @override
  State<_AllPointsCompletedTip> createState() => _AllPointsCompletedTipState();
}

class _AllPointsCompletedTipState extends State<_AllPointsCompletedTip> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // 1.8 秒后自动关闭，不打断后续返回列表的操作
    _timer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) {
        Navigator.of(context).pop();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = widget.count > 0
        ? '共完成 ${widget.count} 项，辛苦了！'
        : '作业包已完成，辛苦了！';
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 236,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.12),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: Color(0xFFE7F7F0),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_rounded,
                  color: Color(0xFF059669),
                  size: 40,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                '全部项点已完成',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF6B7280),
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 多张网络图片全屏预览（左右滑动 + 双指缩放 + 右上角关闭）
class _NetworkImagesGallery extends StatefulWidget {
  final List<String> paths;
  final int initialIndex;

  const _NetworkImagesGallery({
    required this.paths,
    required this.initialIndex,
  });

  @override
  State<_NetworkImagesGallery> createState() => _NetworkImagesGalleryState();
}

class _NetworkImagesGalleryState extends State<_NetworkImagesGallery> {
  late final PageController _controller =
      PageController(initialPage: widget.initialIndex);
  late int _current = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.zero,
      child: Stack(
        children: [
          PageView.builder(
            controller: _controller,
            itemCount: widget.paths.length,
            onPageChanged: (i) => setState(() => _current = i),
            itemBuilder: (context, index) => InteractiveViewer(
              minScale: 0.8,
              maxScale: 4,
              child: _GalleryImage(path: widget.paths[index]),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 12,
            right: 4,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${_current + 1}/${widget.paths.length}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GalleryImage extends StatefulWidget {
  final String path;

  const _GalleryImage({required this.path});

  @override
  State<_GalleryImage> createState() => _GalleryImageState();
}

class _GalleryImageState extends State<_GalleryImage> {
  late final Future<Uint8List?> _future =
      ZjcCommonUtils.loadImageBytes(widget.path);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null) {
          return Center(child: Image.memory(bytes, fit: BoxFit.contain));
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.white70),
          );
        }
        return const Center(
          child: Icon(
            Icons.broken_image_outlined,
            color: Colors.white38,
            size: 40,
          ),
        );
      },
    );
  }
}
