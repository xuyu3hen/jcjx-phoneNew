import 'dart:math';

import 'package:path_provider/path_provider.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

import '../index.dart';
import '../models/duigui/dg_models.dart';

/// 对规本地暂存与离线补传
///
/// 复用售后登记已验证的模式：SharedPreferences 存草稿/队列，图片写入 App 沙盒，
/// 联网后由任务列表/计划详情/登录成功触发 [syncAllPending]。
class DuiguiLocalService {
  DuiguiLocalService._();

  static final DuiguiLocalService instance = DuiguiLocalService._();

  factory DuiguiLocalService() => instance;

  static const String _kDraftPrefix = 'duigui:draft:v1:';
  static const String _kPendingQueueKey = 'duigui:pending:v1';
  static const String _kImagesDir = 'duigui_images';

  static final Random _rnd = Random.secure();

  /// 生成客户端幂等键（时间戳 36 进制 + 随机串）
  String newClientUuid() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final now = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final sb = StringBuffer(now);
    for (var i = 0; i < 16; i++) {
      sb.write(chars[_rnd.nextInt(chars.length)]);
    }
    return sb.toString();
  }

  Future<String> _ensureImagesDir() async {
    final dir = await getApplicationDocumentsDirectory();
    final target = Directory('${dir.path}/$_kImagesDir');
    if (!await target.exists()) {
      await target.create(recursive: true);
    }
    return target.path;
  }

  /// 把 AssetEntity 写入沙盒，优先缩略图，失败回退原图
  Future<String?> copyAssetToSandbox(AssetEntity asset) async {
    final dir = await _ensureImagesDir();
    final ext = asset.title?.split('.').last ?? 'jpg';
    final dstPath = '$dir/${newClientUuid()}.$ext';
    try {
      final thumb = await asset.thumbnailDataWithSize(
        const ThumbnailSize(1920, 1920),
        quality: 85,
      );
      if (thumb != null && thumb.isNotEmpty) {
        await File(dstPath).writeAsBytes(thumb, flush: false);
        return dstPath;
      }
    } catch (e) {
      AppLogger.logger.w('[对规] 缩略图写入失败，回退原图: $e');
    }
    try {
      final File? file = await asset.file;
      if (file == null || !await file.exists()) return null;
      await file.copy(dstPath);
      return dstPath;
    } catch (e) {
      AppLogger.logger.e('[对规] 沙盒写入失败: $e');
      return null;
    }
  }

  Future<List<String>> copyAssetsToSandbox(List<AssetEntity> assets) async {
    if (assets.isEmpty) return const [];
    final results = await Future.wait(assets.map(copyAssetToSandbox));
    return results.whereType<String>().toList();
  }

  // ──────────────── 草稿 ────────────────

  Future<void> saveDraft(
    String planItemId,
    Map<String, dynamic> draft,
  ) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('$_kDraftPrefix$planItemId', jsonEncode(draft));
  }

  Future<Map<String, dynamic>?> loadDraft(String planItemId) async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('$_kDraftPrefix$planItemId');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  Future<void> clearDraft(String planItemId) async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove('$_kDraftPrefix$planItemId');
  }

  // ──────────────── 待补传队列 ────────────────

  Future<List<Map<String, dynamic>>> loadPendingQueue() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_kPendingQueueKey);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return <Map<String, dynamic>>[];
  }

  Future<void> _writePendingQueue(List<Map<String, dynamic>> list) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kPendingQueueKey, jsonEncode(list));
  }

  /// 入队；同一项点只保留最新一条
  Future<String> enqueuePending({
    required String planId,
    required String planItemId,
    required Map<String, dynamic> payload,
    required List<String> imagePaths,
    int? baseRevision,
  }) async {
    final list = await loadPendingQueue();
    list.removeWhere((e) => e['planItemId'] == planItemId);
    final id = newClientUuid();
    list.insert(0, <String, dynamic>{
      'id': id,
      'planId': planId,
      'planItemId': planItemId,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'status': 'pending',
      'retryCount': 0,
      'failReason': null,
      'baseRevision': baseRevision,
      'payload': payload,
      'imagePaths': imagePaths,
    });
    await _writePendingQueue(list);
    return id;
  }

  Future<void> removePending(String id) async {
    final list = await loadPendingQueue();
    list.removeWhere((e) => e['id'] == id);
    await _writePendingQueue(list);
  }

  /// 提交成功后清掉该项点可能残留的队列条目
  Future<void> removePendingByItem(String planItemId) async {
    final list = await loadPendingQueue();
    list.removeWhere((e) => e['planItemId'] == planItemId);
    await _writePendingQueue(list);
  }

  Future<void> markFailed(String id, String reason, int retryCount) async {
    final list = await loadPendingQueue();
    for (final item in list) {
      if (item['id'] == id) {
        item['status'] = 'failed';
        item['failReason'] = reason;
        item['retryCount'] = retryCount;
        break;
      }
    }
    await _writePendingQueue(list);
  }

  Future<int> pendingCount() async {
    final list = await loadPendingQueue();
    return list.where((e) => e['status'] != 'synced').length;
  }

  /// 上传图片拿 fileCode，失败直接抛出
  Future<List<String>> _uploadImages(Map<String, dynamic> item) async {
    final paths = (item['imagePaths'] as List? ?? []).cast<String>();
    if (paths.isEmpty) return const [];
    final files = <File>[];
    for (final p in paths) {
      final f = File(p);
      if (await f.exists()) files.add(f);
    }
    if (files.isEmpty) return const [];
    final uploaded = await DuiguiApi().uploadFiles(
      files: files,
      bizType: 'CHECK',
      bizCode: 'TEMP',
      planId: item['planId']?.toString(),
      itemId: item['planItemId']?.toString(),
    );
    return uploaded
        .map((e) => dgText(e, ['code']))
        .where((e) => e.isNotEmpty)
        .toList();
  }

  /// 联网后补传：先传图 → check/sync 批量提交 → 成功出队、失败保留原因
  Future<Map<String, int>> syncAllPending() async {
    final logger = AppLogger.logger;
    final list = await loadPendingQueue();
    final todo = list
        .where((e) => e['status'] == 'pending' || e['status'] == 'failed')
        .toList();
    if (todo.isEmpty) return <String, int>{'success': 0, 'failed': 0};

    final prepared = <Map<String, dynamic>>[];
    final preparedIds = <String, String>{}; // planItemId -> queue id
    for (final item in todo) {
      final queueId = item['id'].toString();
      final planItemId = item['planItemId'].toString();
      try {
        final fileCodes = await _uploadImages(item);
        final payload =
            Map<String, dynamic>.from(item['payload'] as Map? ?? {});
        payload['planItemId'] = planItemId;
        payload['clientUuid'] = queueId;
        if (item['planId'] != null) payload['planId'] = item['planId'];
        if (fileCodes.isNotEmpty) payload['fileCodes'] = fileCodes;
        final baseRevision = item['baseRevision'];
        if (baseRevision != null) payload['baseRevision'] = baseRevision;
        prepared.add(payload);
        preparedIds[planItemId] = queueId;
      } catch (e) {
        logger.e('[对规补传] 图片上传失败 planItemId=$planItemId: $e');
        await markFailed(
          queueId,
          '照片上传失败：$e',
          (item['retryCount'] as int? ?? 0) + 1,
        );
      }
    }

    int success = 0;
    int failed = 0;
    if (prepared.isNotEmpty) {
      try {
        final result = await DuiguiApi().checkSync(
          submit: true,
          items: prepared,
        );
        final errors = (result['errors'] as List? ?? [])
            .map((e) => e.toString())
            .toList();
        for (final payload in prepared) {
          final planItemId = payload['planItemId'].toString();
          final queueId = preparedIds[planItemId] ?? '';
          final error = errors.firstWhere(
            (e) => e.startsWith('$planItemId:') || e.contains(planItemId),
            orElse: () => '',
          );
          if (error.isNotEmpty) {
            failed++;
            final reason = error.contains(':')
                ? error.substring(error.indexOf(':') + 1)
                : error;
            if (queueId.isNotEmpty) {
              await markFailed(queueId, reason, 1);
            }
          } else {
            success++;
            if (queueId.isNotEmpty) await removePending(queueId);
          }
        }
        final reportedFailed = dgInt(result, ['failed']) ?? 0;
        if (reportedFailed > 0 && errors.isEmpty && failed == 0) {
          failed = prepared.length;
          success = 0;
          for (final queueId in preparedIds.values) {
            await markFailed(queueId, '同步失败', 1);
          }
        }
        logger.i('[对规补传] 成功 $success，失败 $failed');
      } catch (e) {
        logger.e('[对规补传] 批量同步失败: $e');
        failed = prepared.length;
        success = 0;
        for (final queueId in preparedIds.values) {
          await markFailed(queueId, '$e', 1);
        }
      }
    }

    try {
      await cleanupOrphanImages();
    } catch (_) {}
    return <String, int>{'success': success, 'failed': failed};
  }

  /// 清理未被队列引用的沙盒图片
  Future<void> cleanupOrphanImages() async {
    try {
      final list = await loadPendingQueue();
      final keep = <String>{};
      for (final item in list) {
        keep.addAll((item['imagePaths'] as List? ?? []).cast<String>());
      }
      final dir = Directory(await _ensureImagesDir());
      if (!await dir.exists()) return;
      final entities = await dir.list().toList();
      for (final e in entities) {
        if (e is File && !keep.contains(e.path)) {
          try {
            await e.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
}
