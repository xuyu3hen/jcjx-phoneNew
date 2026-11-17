
///  description:  公共工具类

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:logger/logger.dart';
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
  /// 打开微信风格相机：短按拍照、长按录像
  /// 返回一个记录 ({file: XFile, isVideo: bool})，用户取消或失败返回 null
  static Future<Map<String, dynamic>?> openWechatCamera(
    BuildContext context, {
    Duration? maxRecordDuration,
  }) async {
    if (!ZjcDeviceUtils.isMobile) {
      ZjcProgressHUD.showText('当前平台暂不支持');
      return null;
    }
    // 相机权限
    final okCamera = await ZjcPermissionUtils.camera();
    if (!okCamera) return null;
    // 麦克风权限（录像用）
    final okMic = await ZjcPermissionUtils.microphone();
    if (!okMic) return null;

    AssetEntity? entity;
    try {
      entity = await CameraPicker.pickFromCamera(
        context,
        pickerConfig: CameraPickerConfig(
          enableRecording: true, // 始终开启录像能力 → 短按拍照/长按录像
          maximumRecordingDuration: maxRecordDuration,
        ),
      );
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
    return {
      'file': XFile(file.path),
      'isVideo': isVideo,
    };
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
    final encoded = Uri.encodeComponent(path);
    return '$base/fileserver/FileOperation/generalDownloadFile?url=$encoded';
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

    if (!context.mounted) return;
    return showDialog(
      context: context,
      builder: (ctx) => _NetworkMediaPreviewDialog(
        url: fullUrl,
        isVideo: detectedIsVideo,
        fileName: fileName,
      ),
    );
  }
}

/// 网络图片/视频预览对话框（复用本地版 UI，只是数据源换成 URL + auth headers）
class _NetworkMediaPreviewDialog extends StatefulWidget {
  final String url;
  final bool isVideo;
  final String? fileName;
  const _NetworkMediaPreviewDialog({
    required this.url,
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

  @override
  void initState() {
    super.initState();
    if (widget.isVideo) _initVideo();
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
