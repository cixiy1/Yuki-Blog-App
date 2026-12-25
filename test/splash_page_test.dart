import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yuki_blog_app/features/splash/splash_page.dart';

Widget _harness() {
  final router = GoRouter(
    initialLocation: '/splash',
    routes: [
      GoRoute(
        path: '/splash',
        builder: (_, _) => const SplashPage(),
      ),
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('主页已就位')),
      ),
    ],
  );
  return MaterialApp.router(routerConfig: router);
}

void main() {
  testWidgets('启动页首帧展示品牌与「为人民服务」标语', (tester) async {
    await tester.pumpWidget(_harness());

    expect(find.text('Yuki Blog'), findsOneWidget);
    expect(find.text('为人民服务'), findsOneWidget);
    expect(find.byIcon(Icons.local_fire_department_rounded), findsOneWidget);
  });

  testWidgets('无等待：首帧后立即进入主页，返回键不回启动页', (tester) async {
    await tester.pumpWidget(_harness());
    await tester.pump();

    expect(find.text('主页已就位'), findsOneWidget);
    expect(find.text('为人民服务'), findsNothing,
        reason: 'go 是替换栈，启动页不应留在栈底');
  });
}
