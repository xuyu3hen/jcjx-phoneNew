import 'package:dart_sm/dart_sm.dart';
import 'package:dio/dio.dart';

import '../index.dart';
import '../services/after_sale_local_service.dart';
import 'offline_mode_page.dart';

// toast 统一使用 showToast 包装

class LoginRoute extends StatefulWidget {
  const LoginRoute({super.key});

  @override
  State createState() => _LoginRouteState();
}

class _LoginRouteState extends State<LoginRoute> {
  var logger = AppLogger.logger;

  final TextEditingController _unameController = TextEditingController();
  final TextEditingController _pwdController = TextEditingController();
  final bool _nameAutoFouce = true;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  bool pwdShow = false;
  bool rememberPassword = false; // 记住密码选项
  bool _isLoggingIn = false; // 防重复点击
  final String _credentialsKey = 'credentials';
  String publicKey =
      '049d14df9951e1d14dd0e411419f111cb6f42da259ab9af5beea52276ed651e74c70eabe623f56e7f2716c3211e5bae9ec041dcda194840bca87290593e0b06640';
  @override
  void initState() {
    super.initState();
    initXUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      getLastUpdate();
      _loadPendingCount();
    });
  }

  int? _pendingCount;
  Future<void> _loadPendingCount() async {
    try {
      final n = await AfterSaleLocalService.instance.pendingCount();
      if (!mounted) return;
      setState(() => _pendingCount = n);
    } catch (_) {}
  }

  // 更新组件初始化
  void initXUpdate() {
    if (Platform.isAndroid) {
      FlutterXUpdate.init(
        ///是否输出日志
        debug: true,

        ///是否使用post请求
        isPost: true,

        ///post请求是否是上传json
        isPostJson: false,

        ///请求响应超时时间
        timeout: 25000,

        ///是否开启自动模式
        isWifiOnly: false,

        ///是否开启自动模式
        isAutoMode: false,

        ///需要设置的公共参数
        supportSilentInstall: false,

        ///在下载过程中，如果点击了取消的话，是否弹出切换下载方式的重试提示弹窗
        enableRetry: false,
      ).then((value) {
        updateMessage('初始化成功: $value');
      }).catchError((error) {
        logger.e(error);
      });
    } else {
      updateMessage('ios暂不支持XUpdate更新');
    }
  }

  void updateMessage(String message) {
    setState(() {});
    // showToast(_message);
  }

  // 保存凭据
  void _saveCredentials(String username, String password, bool remember) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? savedCredentials = prefs.getString(_credentialsKey);

    List<Map<String, dynamic>> credentialsList = [];
    if (savedCredentials != null) {
      credentialsList =
          List<Map<String, dynamic>>.from(json.decode(savedCredentials));
    }

    // 检查是否已存在相同的用户名
    bool exists = false;
    for (var i = 0; i < credentialsList.length; i++) {
      if (credentialsList[i]['username'] == username) {
        exists = true;
        credentialsList[i]['password'] = password;
        credentialsList[i]['rememberPassword'] = remember;
        break;
      }
    }

    if (!exists) {
      credentialsList.add({
        'username': username,
        'password': password,
        'rememberPassword': remember,
      });
    }

    await prefs.setString(_credentialsKey, json.encode(credentialsList));
  }

  Future<List<Map<String, dynamic>>> _getSavedCredentials() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? savedCredentials = prefs.getString(_credentialsKey);

    if (savedCredentials != null) {
      final decoded = json.decode(savedCredentials);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
          .toList();
    }
    return [];
  }

  Future<void> _showHistoryLoginSheet() async {
    final credentialsList = await _getSavedCredentials();
    if (!mounted) return;
    if (credentialsList.isEmpty) {
      showToast('暂无历史登录信息');
      return;
    }

    final selected = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) {
        final screenHeight = MediaQuery.of(context).size.height;
        final dialogHeight = screenHeight * 0.5 > 420 ? 420.0 : screenHeight * 0.5;
        return AlertDialog(
          title: const Center(child: Text('历史账号')),
          content: SizedBox(
            width: double.maxFinite,
            height: dialogHeight,
            child: ListView.separated(
              itemCount: credentialsList.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final item = credentialsList[index];
                final username = (item['username'] ?? '').toString();
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Center(
                    child: Text(username.isNotEmpty ? username : '未知账号'),
                  ),
                  onTap: () => Navigator.of(context).pop(item),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
          ],
        );
      },
    );

    if (!mounted || selected == null) return;

    final username = (selected['username'] ?? '').toString();
    final password = (selected['password'] ?? '').toString();
    final remember = selected['rememberPassword'] == true;

    setState(() {
      _unameController.text = username;
      _pwdController.text = password;
      rememberPassword = remember;
    });

    if (username.isNotEmpty && password.isNotEmpty) {
      _loginIn();
    } else {
      showToast('历史账号信息不完整');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // 背景图片
          Positioned.fill(
            child: Image.asset(
              'assets/login2.png',
              fit: BoxFit.cover,
            ),
          ),
          // 主体：表单可滚动 + 离线模式固定底部，键盘弹出时表单自动上推
          SafeArea(
            child: Column(
              children: [
                // 表单区（可滚动，键盘弹出时自动避让）
                Expanded(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.only(
                        top: 240, left: 28, right: 28),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              TextFormField(
                                controller: _unameController,
                                decoration: _inputDeco(
                                  label: '用户名',
                                  hint: '请输入用户名',
                                  icon: Icons.person_rounded,
                                ),
                                validator: (v) =>
                                    v == null || v.trim().isNotEmpty
                                        ? null
                                        : '用户名不能为空',
                                autofocus: _nameAutoFouce,
                              ),
                              const SizedBox(height: 18),
                              TextFormField(
                                controller: _pwdController,
                                autofocus: !_nameAutoFouce,
                                decoration: _inputDeco(
                                  label: '密码',
                                  hint: '请输入密码',
                                  icon: Icons.lock_rounded,
                                  suffix: IconButton(
                                    icon: Icon(pwdShow
                                        ? Icons.visibility_off_rounded
                                        : Icons.visibility_rounded),
                                    onPressed: () {
                                      setState(() {
                                        pwdShow = !pwdShow;
                                      });
                                    },
                                  ),
                                ),
                                obscureText: !pwdShow,
                                validator: (v) =>
                                    v == null || v.trim().isNotEmpty
                                        ? null
                                        : '密码不能为空',
                              ),
                              const SizedBox(height: 32),
                              // 登录按钮：与输入框同宽（都在 ConstrainedBox maxWidth:440 内）
                              SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: ElevatedButton(
                                  onPressed: _loginIn,
                                  style: ElevatedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    padding: EdgeInsets.zero,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  child: Ink(
                                    width: double.infinity,
                                    height: double.infinity,
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.centerLeft,
                                        end: Alignment.centerRight,
                                        colors: [
                                          Color(0xFF2C5F9E),
                                          Color(0xFF3A7BC4),
                                          Color(0xFF6BA9E8),
                                        ],
                                      ),
                                      borderRadius: BorderRadius.all(
                                        Radius.circular(12),
                                      ),
                                    ),
                                    child: const Center(
                                      child: Text(
                                        '登  录',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 2,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              TextButton(
                                onPressed: _showHistoryLoginSheet,
                                child: const Text(
                                  '历史账号',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF1E5EB7),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // 离线模式：最底部（键盘弹出时不会被推走）
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _gotoOfflineMode,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.85),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFDBEAFE)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.cloud_off_rounded,
                              size: 24,
                              color: Color(0xFF3B82F6),
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '离线模式',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  '未登录或无网络也可提报',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ),
                          if ((_pendingCount ?? 0) > 0)
                            Container(
                              margin: const EdgeInsets.only(right: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.orange,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '待同步 $_pendingCount',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          const Icon(Icons.chevron_right,
                              color: Color(0xFFCBD5E1), size: 22),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 统一的输入框样式
  InputDecoration _inputDeco({
    required String label,
    required String hint,
    required IconData icon,
    Widget? suffix,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF94A3B8)),
      prefixIcon: Icon(icon, size: 20, color: const Color(0xFF64748B)),
      suffixIcon: suffix,
      filled: true,
      fillColor: Colors.white.withOpacity(0.85),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF1E5EB7), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
    );
  }

  Future<void> _gotoOfflineMode() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const OfflineModePage(),
    ));
    if (mounted) {
      await _loadPendingCount();
    }
  }
  void _loginIn() async {
    // 防重复点击：如果已经在登录中，直接返回
    if (_isLoggingIn) {
      logger.w('[登录] 已在登录中，忽略本次点击');
      return;
    }
    _isLoggingIn = true;

    final totalStopwatch = Stopwatch()..start();
    Profile? profile;
    // if(F.id == "com.jcjx_phone_dev"){
    if (true) {
      try {
        final username = _unameController.text.trim();
        final passwordPlain = _pwdController.text;
        if (username.isEmpty) {
          showToast('账号不能为空');
          return;
        }
        if (passwordPlain.trim().isEmpty) {
          showToast('密码不能为空');
          return;
        }
        SmartDialog.showLoading();

        // 登录接口（15s 连接 + 30s 接收超时）
        final loginSw = Stopwatch()..start();
        String passwd = SM2.encrypt(passwordPlain, publicKey, cipherMode: 1);
        var r = await LoginApi().getProfile(
          queryParametrs: {
            'password': passwd,
            'username': username,
          },
        ).timeout(const Duration(seconds: 45), onTimeout: () {
          throw DioException(
            requestOptions: RequestOptions(path: '/auth/login'),
            type: DioExceptionType.connectionTimeout,
            message: '连接超时',
          );
        });
        loginSw.stop();
        logger.i('[登录] getProfile 耗时=${loginSw.elapsedMilliseconds}ms');

        if (mounted) {
          if (r.code == 200) {
            profile = r;
            Global.profile = profile;
            Provider.of<UserModel>(context, listen: false).accessToken = profile.data;
            _saveCredentials(username, passwordPlain, rememberPassword);

            // AppApi.init：设置 headers/证书，不应该耗时，但加 timeout 兜底
            final initSw = Stopwatch()..start();
            try {
              await AppApi.init().timeout(const Duration(seconds: 15));
            } catch (e) {
              logger.e('[登录] AppApi.init 异常（非致命，继续流程）: $e');
            }
            initSw.stop();
            logger.i('[登录] AppApi.init 耗时=${initSw.elapsedMilliseconds}ms');

            // 登录后把本机积累的异常日志补传到后端数据库
            AppLogReporter.flushPending();

            // getRouters：后台获取菜单，不阻塞登录跳转
            Global.startRepairProgressPreload().ignore();
            Global.preloadRepairData().catchError((e) => logger.e('预加载数据失败: $e'));
            Global.preloadFaultHandlePermission().catchError((e) => logger.e('预查故障处置单权限失败: $e'));
            // 同步离线售后登记
            Future<void>(() async {
              try {
                final res = await AfterSaleLocalService.instance.syncAllPending();
                final ok = res['success'] ?? 0;
                final fail = res['failed'] ?? 0;
                if (ok > 0 || fail > 0) {
                  showToast('离线售后登记同步完成：成功 $ok，失败 $fail');
                  if (mounted) {
                    final n = await AfterSaleLocalService.instance.pendingCount();
                    setState(() => _pendingCount = n);
                  }
                }
              } catch (e) {
                logger.e('离线售后登记同步失败: $e');
              }
            });
          } else {
            final msg = (r.msg ?? '').toString().trim();
            final text = msg.isEmpty ? '用户名或密码错误' : msg;
            SmartDialog.dismiss(status: SmartStatus.loading);
            if (text.contains('剩余重试次数') || text.contains('锁定') || text.contains('不在指定范围')) {
              await _showLoginErrorDialog(text);
            } else {
              showToast('登录失败：$text');
            }
          }
        }
      } on DioException catch (e) {
        String? serverMsg;
        final data = e.response?.data;
        if (data is Map) {
          serverMsg = (data['msg'] ?? data['message'] ?? data['error'] ?? data['data'])?.toString();
        } else if (data is String) {
          serverMsg = data;
        }
        serverMsg = serverMsg?.trim();
        final statusCode = e.response?.statusCode;

        SmartDialog.dismiss(status: SmartStatus.loading);

        final isTimeout = e.type == DioExceptionType.connectionTimeout
            || e.type == DioExceptionType.receiveTimeout
            || e.type == DioExceptionType.sendTimeout;

        if (isTimeout) {
          showToast('网络连接超时，请检查网络后重试');
        } else if (serverMsg != null && serverMsg.isNotEmpty) {
          if (mounted && (serverMsg.contains('剩余重试次数') || serverMsg.contains('锁定') || serverMsg.contains('不在指定范围'))) {
            await _showLoginErrorDialog(serverMsg);
          } else {
            showToast(serverMsg);
          }
        } else if (statusCode == 401) {
          showToast('用户名或密码错误');
        } else if (statusCode == 423 || statusCode == 429) {
          if (mounted) await _showLoginErrorDialog('密码错误次数过多，账号已锁定，请联系管理员');
          else showToast('密码错误次数过多，账号已锁定，请联系管理员');
        } else {
          showToast('登录失败，请检查网络后重试');
        }
      } catch (e) {
        SmartDialog.dismiss(status: SmartStatus.loading);
        logger.e('[登录] 未知异常: $e');
        showToast('登录失败：${e.runtimeType}');
      } finally {
        SmartDialog.dismiss(status: SmartStatus.loading);
        totalStopwatch.stop();
        logger.i('[登录] 总耗时=${totalStopwatch.elapsedMilliseconds}ms');
        _isLoggingIn = false;
      }
    }
  }

  Future<void> _showLoginErrorDialog(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (context) => AlertDialog(
        title: const Text('登录失败'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  void getLastUpdate() async {
    try {
      logger.i('检查更新，应用ID: ${F.id}');

      // 获取当前应用版本信息
      String currentVersion = await F.getVersion();
      int currentBuildNumber = await F.getBuildNumber();

      logger.i('当前版本: $currentVersion+$currentBuildNumber');

      // 获取当前环境对应的 env 参数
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

      // 使用 getLatestOne 获取最新版本信息
      var r = await ProductApi().getLatestOne(env: env);
      logger.i('最新版本信息123: $r');
      if (r is! Map) {
        return;
      }
      String downloadUrl = (r['downloadUrl'] ?? r['url'] ?? '').toString();
      String version = (r['version'] ?? r['versionName'] ?? '').toString();
      String description =
          (r['description'] ?? r['dec'] ?? r['updateContent'] ?? '').toString();
      final fileSize = (r['fileSize'] ?? '').toString();
      final fileSizeKb = _parseApkSizeKb(r['fileSize']);
      final fileSizeMb = fileSizeKb == null
          ? ''
          : (fileSizeKb / 1024).toStringAsFixed(2);
      logger.i(
          '更新信息: version=$version, url=$downloadUrl, description=$description, fileSize=$fileSize, fileSizeKb=$fileSizeKb, fileSizeMb=$fileSizeMb');
      // 比较版本并使用 XUpdate 下载与安装
      if (version.isNotEmpty && downloadUrl.isNotEmpty) {
        final cmp = _compareVersion(version, currentVersion);
        if (cmp == -1) {
          // 发现新版本，开始手动下载流程
          //使用 xupdate 进行更新
          FlutterXUpdate.updateByInfo(
            updateEntity: customJsonParse(r),
          );
        }
      }
    } catch (e) {
      logger.e('检查更新失败: $e');
      // 不显示错误提示，避免影响用户体验
    }
  }

  // 比较版本号（语义化版本号比较）
  // 返回值: >0 表示 version1 > version2, <0 表示 version1 < version2, 0 表示相等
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
  UpdateEntity customJsonParse(Map<dynamic, dynamic> apk) {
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

  ///传入UpdateEntity进行更新提示
  void checkUpdateByUpdateEntity(Map<String, dynamic> apk) {
    FlutterXUpdate.updateByInfo(updateEntity: customJsonParse(apk));
  }
}
