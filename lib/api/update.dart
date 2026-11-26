import '../index.dart';

class UpdateApi extends AppApi{
  
  var logger = AppLogger.logger;
  
  // 内网分发服务器地址（HTTPS）
  // 可根据环境配置不同的服务器地址
  static String get distributionServerUrl {
    switch (F.appFlavor) {
      case Flavor.env_dev:
        return 'https://10.102.12.211:8443';
      case Flavor.env_test:
        return 'https://10.102.12.211:8443';
      case Flavor.env_release:
        return 'https://10.102.12.211:8443';
      default:
        return 'https://10.102.12.211:8443';
    }
  }
  
  // 检查版本更新，获取下载链接
  Future<MyApkVersion> checkUpdate({
    Map<String,dynamic>? queryParametrs,// 查询参数
    })async{
      try {
        // 构建完整的下载URL（使用HTTPS）
        String url = '$distributionServerUrl/api/apk/version/last';
        
        // 添加环境参数
        Map<String, dynamic> params = Map.from(queryParametrs ?? {});
        if (!params.containsKey('env')) {
          // 根据当前环境设置env参数
          String env = 'release';
          switch (F.appFlavor) {
            case Flavor.env_dev:
              env = 'dev';
              break;
            case Flavor.env_test:
              env = 'test';
              break;
            case Flavor.env_release:
              env = 'release';
              break;
            default:
              env = 'release';
          }
          params['env'] = env;
        }
        
        logger.i('检查更新: $url, 参数: $params');
        
        var r = await AppApi.dio.get(
          url,
          queryParameters: params,
        );
        
        logger.i('最新版本信息：${r.data}');
        
        // 处理响应格式（适配新的API响应格式）
        Map<String, dynamic> responseData = r.data;
        if (responseData.containsKey('data')) {
          // 新API格式: {code: 200, message: "成功", data: {...}}
          return MyApkVersion.fromJson(responseData['data']);
        } else {
          // 兼容旧API格式: {data: {...}}
          return MyApkVersion.fromJson(responseData);
        }
      } catch (e) {
        logger.e('检查更新失败: $e');
        rethrow;
      }
  }

  /// 当前环境对应的 env 参数
  static String get _env {
    switch (F.appFlavor) {
      case Flavor.env_dev:
        return 'dev';
      case Flavor.env_test:
        return 'test';
      case Flavor.env_release:
        return 'release';
      default:
        return 'release';
    }
  }

  /// 手动检查更新：查询服务器最新版本并与当前版本比较。
  /// 有更新时返回服务器版本信息（用于调起 XUpdate 下载安装），已是最新版本返回 null。
  /// 接口异常或返回数据异常时抛出异常，由调用方提示。
  Future<Map<String, dynamic>?> getAvailableUpdate() async {
    var r = await ProductApi().getLatestOne(env: _env);
    logger.i('手动检查更新，服务器返回: $r');
    if (r is! Map) {
      throw Exception('未获取到服务器版本信息');
    }
    final apk = Map<String, dynamic>.from(r);
    final remoteVersion = (apk['version'] ?? apk['versionName'] ?? '').toString();
    final currentVersion = await F.getVersion();
    logger.i('当前版本: $currentVersion, 服务器版本: $remoteVersion');
    if (remoteVersion.isEmpty) {
      throw Exception('服务器版本信息不完整');
    }
    if (_compareVersion(remoteVersion, currentVersion) == -1) {
      return apk;
    }
    return null;
  }

  /// 语义化版本号比较
  /// 返回值: -1 表示 version1 更新, 1 表示 version2 更新, 0 表示相等
  int _compareVersion(String version1, String version2) {
    List<int> v1Parts =
        version1.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    List<int> v2Parts =
        version2.split('.').map((e) => int.tryParse(e) ?? 0).toList();

    // 补齐长度
    while (v1Parts.length < v2Parts.length) {
      v1Parts.add(0);
    }
    while (v2Parts.length < v1Parts.length) {
      v2Parts.add(0);
    }

    for (int i = 0; i < v1Parts.length; i++) {
      if (v1Parts[i] > v2Parts[i]) return -1; // version1 更新
      if (v1Parts[i] < v2Parts[i]) return 1; // version2 更新
    }
    return 0; // 相等
  }

  int? _parseApkSizeKb(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) {
      final v = raw.toInt();
      if (v <= 0) return null;
      return v >= 1024 * 1024 ? (v / 1024).ceil() : v;
    }
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    final asInt = int.tryParse(s);
    if (asInt != null) {
      if (asInt <= 0) return null;
      return asInt >= 1024 * 1024 ? (asInt / 1024).ceil() : asInt;
    }
    final normalized = s.toLowerCase().replaceAll(' ', '');
    final m = RegExp(r'^(\d+(\.\d+)?)(b|kb|mb|gb)?$').firstMatch(normalized);
    if (m == null) return null;
    final value = double.tryParse(m.group(1) ?? '');
    if (value == null) return null;
    final unit = (m.group(3) ?? 'b').toLowerCase();
    final bytes = switch (unit) {
      'gb' => value * 1024 * 1024 * 1024,
      'mb' => value * 1024 * 1024,
      'kb' => value * 1024,
      _ => value,
    };
    if (bytes <= 0) return null;
    return (bytes / 1024).ceil();
  }

  // 转义成UpdateEntity
  UpdateEntity toUpdateEntity(Map<dynamic, dynamic> apk) {
    String downloadUrl = (apk['downloadUrl'] ?? apk['url'] ?? '').toString();
    if (downloadUrl.isNotEmpty && !downloadUrl.startsWith('http')) {
      String baseUrl = F.baseURL;
      //如果是env_release环境将baseUrl转换为http开头的 原来是这样的https://10.102.124.50/jcjx-prod-api/
      if (baseUrl.startsWith('https')) {
        baseUrl = 'http://10.102.124.50/xc-prod-api';
      }

      final encoded = Uri.encodeComponent(downloadUrl);
      downloadUrl =
          '$baseUrl/fileserver/FileOperation/generalDownloadFile?url=$encoded';
    }
    logger.d('downloadUrl: $downloadUrl');

    final isForce = (apk['isForceUpdate'] == true) || (apk['force'] == true);
    final versionCodeRaw = apk['buildNumber'];
    final versionCode = versionCodeRaw is num
        ? versionCodeRaw.toInt()
        : int.tryParse(versionCodeRaw?.toString() ?? '') ?? 1;

    final versionName =
        (apk['version'] ?? apk['versionName'] ?? '未知版本').toString();
    final updateContent =
        (apk['dec'] ?? apk['description'] ?? apk['updateContent'] ?? '新版本更新')
            .toString();
    final apkSize = _parseApkSizeKb(apk['fileSize']);
    final apkMd5 = (apk['md5'] ?? '').toString().trim();

    return UpdateEntity(
      hasUpdate: true,
      isForce: isForce,
      isIgnorable: !isForce,
      versionCode: versionCode,
      versionName: versionName,
      updateContent: updateContent,
      downloadUrl: downloadUrl,
      apkSize: apkSize,
      apkMd5: apkMd5.isEmpty ? null : apkMd5,
    );
  }
}