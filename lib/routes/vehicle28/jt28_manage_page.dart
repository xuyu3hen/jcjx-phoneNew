import 'package:flutter/material.dart';
import 'package:jcjx_phone/zjc_common/widgets/zjc_top_tabbar.dart';

import 'jt28_dispatch_tab.dart';
import 'jt28_query_tab.dart';
import 'submit28_manage.dart';

/// 机统28（管理）入口：提报 / 查询 / 派工 三个子页面
///
/// 首页「报机统28（管理）」菜单路由 jt28submitManage 指向本页。
/// 提报复用 Vehicle28FormManage（内嵌模式，不再自带 Scaffold/AppBar）。
class Jt28ManagePage extends StatefulWidget {
  const Jt28ManagePage({Key? key}) : super(key: key);

  @override
  State<Jt28ManagePage> createState() => _Jt28ManagePageState();
}

class _Jt28ManagePageState extends State<Jt28ManagePage> {
  /// 切到查询/派工 Tab 时递增，通知对应子页刷新数据
  int _refreshTick = 0;

  @override
  Widget build(BuildContext context) {
    return ZjcTopTabBar(
      title: '机统28（管理）',
      tabModelArr: [
        const ZjcTopTabBarModel(
          title: '提报',
          widget: Vehicle28FormManage(embedded: true),
        ),
        ZjcTopTabBarModel(
          title: '查询',
          widget: Jt28QueryTab(refreshTick: _refreshTick),
        ),
        ZjcTopTabBarModel(
          title: '派工',
          widget: Jt28DispatchTab(refreshTick: _refreshTick),
        ),
      ],
      isScrollable: false,
      switchPageCallBack: (index) {
        // 提报提交后切到查询/派工时自动刷新，避免看到旧数据
        if (index != 0) {
          setState(() => _refreshTick++);
        }
      },
    );
  }
}
