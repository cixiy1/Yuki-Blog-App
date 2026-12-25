import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:yuki_blog_app/app/routes/route_paths.dart';

/// 启动页：首帧展示品牌与「为人民服务」标语，随即在首帧回调中进主界面，不等待。
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  @override
  void initState() {
    super.initState();
    // 首帧画完即跳转，不做定时停留；go 替换栈，返回键不回启动页。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go(RoutePaths.home);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 品牌标：萤火虫（Firefly 主题的 🔥）
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(
                Icons.local_fire_department_rounded,
                size: 48,
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Yuki Blog',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 28),
            // 标语牌：启动页的核心视觉
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 28,
                vertical: 14,
              ),
              decoration: BoxDecoration(
                border: Border.all(
                  color: scheme.primary.withValues(alpha: 0.55),
                  width: 1.5,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                // letterSpacing 会在末字右侧多出 8px，左侧补齐保持视觉居中。
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  '为人民服务',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 8,
                    color: scheme.primary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
