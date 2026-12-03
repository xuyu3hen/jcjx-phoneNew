import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jcjx_phone/common/global.dart';
import 'package:jcjx_phone/models/profile.dart';
import 'package:jcjx_phone/routes/normal_mainpage.dart';

// 渲染首页：菜单权限集合由 Global.phoneChildrenMetaTitles / phoneChildrenRouteNames 提供
Future<void> _pumpMainPage(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: NormalMainPage()));
  await tester.pump();
}

// 首页 initState 会发起接口请求，测试环境无网络且请求会超时；
// 推进虚拟时钟让超时定时器结束，避免测试收尾时残留 pending timer
Future<void> _drainNetworkTimers(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 31));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    Global.profile = Profile(theme: 0);
    // 默认：后端菜单未返回任何入口
    Global.phoneChildrenMetaTitles = <String>{};
    Global.phoneChildrenRouteNames = <String>{};
  });

  testWidgets('菜单未返回试用反馈与对规检查时，两行标题与整组都不渲染', (tester) async {
    await _pumpMainPage(tester);

    // 页面本身的标题正常存在
    expect(find.text('检修生产'), findsOneWidget);

    // 试用反馈整组：标题文字、图标、图标下文字都不应出现
    expect(find.text('试用反馈'), findsNothing);
    expect(find.byIcon(Icons.feedback_outlined), findsNothing);

    // 对规管理整组：标题文字、图标、图标下文字都不应出现
    expect(find.text('对规管理'), findsNothing);
    expect(find.text('对规检查'), findsNothing);
    expect(find.byIcon(Icons.fact_check_outlined), findsNothing);

    await _drainNetworkTimers(tester);
  });

  testWidgets('菜单只返回试用反馈时，仅渲染试用反馈整组', (tester) async {
    Global.phoneChildrenMetaTitles = <String>{'试用反馈'};
    await _pumpMainPage(tester);

    // 标题 + 图标下文字，共两处
    expect(find.text('试用反馈'), findsNWidgets(2));
    expect(find.byIcon(Icons.feedback_outlined), findsOneWidget);

    // 对规管理整组不出现
    expect(find.text('对规管理'), findsNothing);
    expect(find.text('对规检查'), findsNothing);
    expect(find.byIcon(Icons.fact_check_outlined), findsNothing);

    await _drainNetworkTimers(tester);
  });

  testWidgets('菜单只返回对规检查时，仅渲染对规管理整组', (tester) async {
    Global.phoneChildrenMetaTitles = <String>{'对规检查'};
    await _pumpMainPage(tester);

    expect(find.text('对规管理'), findsOneWidget);
    expect(find.text('对规检查'), findsOneWidget);
    expect(find.byIcon(Icons.fact_check_outlined), findsOneWidget);

    // 试用反馈整组不出现
    expect(find.text('试用反馈'), findsNothing);
    expect(find.byIcon(Icons.feedback_outlined), findsNothing);

    await _drainNetworkTimers(tester);
  });
}
