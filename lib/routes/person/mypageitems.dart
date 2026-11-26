import '../../index.dart';


class MyPageItems extends StatefulWidget {
  const MyPageItems({super.key});

  @override
  State createState() => _MyPageItems();
}

class _MyPageItems extends State<MyPageItems> {
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
  }

  /// 点击「拉取最新」检查更新：有新版本则调起下载安装，已是最新版本只做提示
  Future<void> _checkUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final apk = await UpdateApi().getAvailableUpdate();
      if (apk != null) {
        FlutterXUpdate.updateByInfo(
          updateEntity: UpdateApi().toUpdateEntity(apk),
        );
      } else {
        showToast('当前已是最新版本');
      }
    } catch (e) {
      AppLogger.logger.e('手动检查更新失败: $e');
      showToast('检查版本失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScrollConfiguration(
        behavior: const ScrollBehavior(),
        child: ListView(
          padding: EdgeInsets.zero,
          children: <Widget>[
            const SizedBox(
              height: 10,
            ),
            Stack(
              children: [
                FutureBuilder<String>(
                  future: F.getVersion(),
                  builder: (context, snapshot) {
                    String version = snapshot.data ?? F.version;
                    return ListTile(
                      leading:
                          Icon(Icons.update, color: Theme.of(context).primaryColor),
                      title: const Text('版本号：', style: TextStyle(fontSize: 18)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(version, style: const TextStyle(fontSize: 18)),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: _checkingUpdate ? null : _checkUpdate,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              foregroundColor: Theme.of(context).primaryColor,
                              side: BorderSide(
                                color: Theme.of(context).primaryColor,
                                width: 1,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              textStyle: const TextStyle(fontSize: 13),
                            ),
                            child: Text(_checkingUpdate ? '检查中...' : '拉取最新'),
                          ),
                        ],
                      ),
                      onTap: _checkUpdate,
                    );
                  },
                ),
              ],
            ),
            _loginTitle(context),
          ],
        ));
  }

  Widget _buildItem(
          BuildContext context, IconData icon, String title, String linkTo,
          {VoidCallback? onTap}) =>
      ListTile(
        leading: Icon(
          icon,
          color: Theme.of(context).primaryColor,
        ),
        title: Text(title, style: const TextStyle(fontSize: 18)),
        trailing:
            Icon(Icons.chevron_right, color: Theme.of(context).primaryColor),
        onTap: () {
          if (linkTo.isNotEmpty) {
            Navigator.of(context).pushNamed(linkTo);
            if (onTap != null) onTap();
          }
        },
      );

  Widget _loginTitle(BuildContext context) {
    UserModel usermodel = Provider.of<UserModel>(context);
    if (usermodel.isLogin) {
      return ListTile(
        leading:
            Icon(Icons.logout_outlined, color: Theme.of(context).primaryColor),
        title: const Text('退出登录', style: TextStyle(fontSize: 18)),
        onTap: () {
          showDialog(
              context: context,
              builder: (context) {
                return AlertDialog(
                  content: const Text('退出登录'),
                  actions: <Widget>[
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消')),
                    TextButton(
                        onPressed: () async {
                          usermodel.accessToken = null;
                          Global.profile = Profile();
                          Global.clearAllCache();
                         
                          var prefs = await SharedPreferences.getInstance();
                          prefs.remove('profile');
                          Navigator.pop(context);
                          // Scaffold.of(context).closeDrawer();
                          // 需要改为StatefulWidget父类
                        },
                        child: const Text('确定'))
                  ],
                );
              });
        },
      );
    } else {
      return ListTile(
        leading:
            Icon(Icons.logout_outlined, color: Theme.of(context).primaryColor),
        title: const Text('登录', style: TextStyle(fontSize: 18)),
        onTap: () {
          Navigator.of(context).pushNamed('login');
        },
      );
    }
  }
}
