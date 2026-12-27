import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yuki_blog_app/core/asset_timetable_repository.dart';
import 'package:yuki_blog_app/core/network_timetable_repository.dart';
import 'package:yuki_blog_app/core/timetable_resolver.dart';
import 'package:yuki_blog_app/features/attendance/attendance_page.dart';
import 'package:yuki_blog_app/features/schedule/schedule_page.dart';
import 'package:yuki_blog_app/features/schedule/widgets/course_cell.dart';
import 'package:yuki_blog_app/features/schedule/widgets/course_detail_panel.dart';
import 'package:yuki_blog_app/features/schedule/widgets/timetable_grid.dart';
import 'package:yuki_blog_app/models/timetable.dart';
import 'package:yuki_blog_app/widgets/immersive_scaffold.dart';

/// 「回到本周」现在是网格右下角的悬浮胶囊（不占布局流，本周时透明 + 禁用），
/// 断言检查按钮是否可点（本周 = 禁用）。
Finder backToToday() => find.ancestor(
  of: find.text('回到本周'),
  matching: find.byType(TextButton),
);

void main() {
  // 让“今天”固定落在有课的第 17 周，保留两周翻页空间。
  // 真实周次已到第 18/19 周时，连点两次也不应出现不存在的第 20 周。
  final fixture = jsonDecode(
      File('assets/data/schedule-2615.json').readAsStringSync());
  final now = DateTime.now();
  final firstMonday = DateTime(
      now.year, now.month, now.day - now.weekday + 1 - 16 * 7);
  fixture['meta']['week1Monday'] = firstMonday.toIso8601String();
  final data = TimetableData.fromRawJson(jsonEncode(fixture));
  final realWeek = TimetableResolver(data).currentWeek();

  Widget wrapApp() => MaterialApp(
        // 真实 App 里由 HomeShell 的 Scaffold 提供 Material 祖先
        home: Scaffold(
          body: SchedulePage(repository: InMemoryTimetableRepository(data)),
        ),
      );

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  /// 加高测试视口，让首屏断言不必滚动（默认 800x600 装不下整个课表）。
  Future<void> pumpTall(WidgetTester tester, Widget widget) async {
    await tester.pumpWidget(widget);
    await TestWidgetsFlutterBinding.instance
        .setSurfaceSize(const Size(420, 2000));
    // setSurfaceSize 是 binding 级的覆盖，优先级高于 tester.view.physicalSize，
    // 不复位会漏给后面的用例：视口还是 2000 高，页面撑不满就滚不动，
    // jumpTo 被夹到 0，沉浸标题栏那类「滚过阈值才出玻璃」的断言必挂。
    addTearDown(() => TestWidgetsFlutterBinding.instance.setSurfaceSize(null));
    await tester.pumpAndSettle();
  }

  testWidgets('动态课程表首屏渲染', (tester) async {
    await pumpTall(tester, wrapApp());

    // 头部 / 周条 / 通知 / 本周调整 / 图例
    expect(find.text('软件2615'), findsOneWidget);
    expect(find.text('第 $realWeek 周'), findsOneWidget);
    expect(find.text('通知'), findsOneWidget);
    expect(find.text('有课'), findsWidgets); // 图例
    expect(find.text('本周调整'), findsOneWidget);

    // 面板顺序：通知在上、本周调整在下。
    expect(
      tester.getTopLeft(find.text('通知')).dy,
      lessThan(tester.getTopLeft(find.text('本周调整')).dy),
      reason: '「通知」应在「本周调整」上方',
    );

    // 表头只渲染本周有课的列（没课的整天不显示，剩余列平分宽度）。
    final resolver = TimetableResolver(data);
    final viewSchedule = resolver.resolve(realWeek);
    final monday = resolver.mondayOf(realWeek);
    for (final day in viewSchedule.days) {
      final date = monday.add(Duration(days: day - 1));
      expect(find.text(weekdayShortNames[day - 1]), findsOneWidget,
          reason: '周${weekdayLabel(day)}有课，短星期名应在表头');
      expect(find.text('${date.month}/${date.day}'), findsOneWidget,
          reason: '第 $day 列（${date.month}/${date.day}）应在表头');
    }
    for (var day = 1; day <= 7; day++) {
      if (!viewSchedule.days.contains(day)) {
        expect(find.text(weekdayShortNames[day - 1]), findsNothing,
            reason: '周${weekdayLabel(day)}本周没课，不应渲染该列');
      }
    }

    // 今天落在本周且今天有课时，表头出现今天的短星期名。
    final today = DateTime.now();
    expect(
      find.text(weekdayShortNames[today.weekday - 1]),
      viewSchedule.days.contains(today.weekday) ? findsOneWidget : findsNothing,
    );

    // 已在本周时「回到本周」透明且禁用（悬浮胶囊不占布局，无空白无跳动）。
    expect(find.text('回到本周'), findsOneWidget);
    expect(tester.widget<TextButton>(backToToday()).onPressed, isNull);

    // 有课程格子
    expect(find.byType(CourseCell), findsWidgets);

    // 数据更新历在页面最底部（超出视口，懒构建）：滚动到底再断言。
    // 页面里有多个 Scrollable（网格横向滚动），须显式指定纵向的列表。
    final verticalList = find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    ).first;
    await tester.scrollUntilVisible(
      find.text('数据更新历'),
      600,
      scrollable: verticalList,
      maxScrolls: 20,
    );
    expect(find.text('数据更新历'), findsOneWidget);
    expect(find.textContaining('最近更新于'), findsWidgets);
    // 更新历默认折叠（只建最新 4 条），更早的记录要先展开才看得到。
    // 折叠是刻意的：面板原来内嵌滚动框，会独占鼠标滚轮，页面滑到这里就卡住。
    final expandLabel = find.textContaining('展开全部');
    expect(expandLabel, findsOneWidget);
    await tester.ensureVisible(expandLabel);
    await tester.pumpAndSettle();
    await tester.tap(expandLabel);
    await tester.pumpAndSettle();
    expect(find.textContaining('团支书'), findsWidgets); // 更新历 + 通知区
  });

  testWidgets('网络同步失败时置顶展示离线数据提醒', (tester) async {
    final staleRepo = SyncTimetableRepository(
      client: MockClient((req) async => http.Response('offline', 503)),
      // 不碰 path_provider：测试环境未 mock 平台通道，会挂死 / 留 pending timer。
      cache: _NoCache(),
    );
    await pumpTall(
      tester,
      MaterialApp(
        home: Scaffold(
          body: SchedulePage(repository: staleRepo),
        ),
      ),
    );

    expect(find.textContaining('网络同步失败'), findsOneWidget);
    expect(find.textContaining('可能不是最新'), findsOneWidget);
    // 正常展示课表内容（离线兜底生效）
    expect(find.text('软件2615'), findsOneWidget);
  });

  testWidgets('网络同步成功时不展示离线提醒', (tester) async {
    final okRepo = SyncTimetableRepository(
      client: MockClient((req) async => http.Response.bytes(
            utf8.encode(
                File('assets/data/schedule-2615.json').readAsStringSync()),
            200,
          )),
      cache: _NoCache(),
    );
    await pumpTall(
      tester,
      MaterialApp(
        home: Scaffold(
          body: SchedulePage(repository: okRepo),
        ),
      ),
    );

    expect(find.textContaining('网络同步失败'), findsNothing);
  });

  testWidgets('点击格子展开详情，再点收起', (tester) async {
    await pumpTall(tester, wrapApp());

    // 目标格 = 周一 1-2 习概（c01）。第 7 周起多了一行「体检」顶行（周日列），
    // DOM 里第一个 CourseCell 不再是习概，必须按 entry.key 定位。
    final firstCell = find.byWidgetPredicate(
        (w) => w is CourseCell && w.entry.key == 'c01');
    await tester.ensureVisible(firstCell);
    await tester.tap(firstCell);
    await tester.pumpAndSettle();

    expect(find.textContaining('习近平新时代'), findsWidgets); // 详情面板标题
    expect(find.text('教师'), findsOneWidget);
    expect(find.text('周次'), findsOneWidget);

    // 详情紧贴网格，排在通知之上（点哪格就在它下面看，不用跨过通知区）
    expect(
      tester.getTopLeft(find.byType(CourseDetailPanel)).dy,
      lessThan(tester.getTopLeft(find.text('通知')).dy),
      reason: '课程详情应在「通知」上方',
    );

    // 再点同一格收起
    await tester.tap(firstCell);
    await tester.pumpAndSettle();
    expect(find.text('教师'), findsNothing);
  });

  testWidgets('课程详情的调整说明走高亮：只有词表着色，不铺句子底纹', (tester) async {
    await pumpTall(tester, wrapApp());

    // 目标格 = 周一 1-2 习概（c01，本周带「换地点」长期说明）
    final firstCell = find.byWidgetPredicate(
        (w) => w is CourseCell && w.entry.key == 'c01');
    await tester.ensureVisible(firstCell);
    await tester.tap(firstCell);
    await tester.pumpAndSettle();

    final panel = find.byType(CourseDetailPanel);
    expect(panel, findsOneWidget);

    // visitChildren 自身会递归（并在 text 非空时先访问自身），回调里不要再递归
    final spans = <TextSpan>[];
    bool visit(InlineSpan s) {
      if (s is TextSpan) spans.add(s);
      return true;
    }

    for (final rt in tester.widgetList<RichText>(
      find.descendant(of: panel, matching: find.byType(RichText)),
    )) {
      rt.text.visitChildren(visit);
    }

    expect(spans, isNotEmpty);
    // 长说明被词表着色：出现带同色划线的高亮词
    expect(
      spans.any((s) => s.style?.decoration != null && s.style?.color != null),
      isTrue,
      reason: '详情里的长说明应走高亮（词表着色）',
    );
    // 只着色：整块详情不铺任何句子底纹、不按档位加粗
    expect(spans.every((s) => s.style?.background == null), isTrue);
    expect(
      spans.every((s) => s.style?.fontWeight != FontWeight.w600),
      isTrue,
    );
  });



  testWidgets('翻周后立即进考勤，登记页采用新选的周次', (tester) async {
    await pumpTall(tester, wrapApp());
    await tester.tap(find.byTooltip('下一周'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('考勤'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final page = tester.widget<AttendancePage>(find.byType(AttendancePage));
    expect(page.initialWeek, realWeek + 1);
    expect(page.resolver.data, same(data));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('下一周后出现「回到本周」，且可跳回', (tester) async {
    await pumpTall(tester, wrapApp());

    await tester.tap(find.byTooltip('下一周'));
    await tester.pumpAndSettle();
    expect(find.text('第 ${realWeek + 1} 周'), findsOneWidget);
    expect(tester.widget<TextButton>(backToToday()).onPressed, isNotNull);

    await tester.tap(find.text('回到本周'));
    await tester.pumpAndSettle();
    expect(find.text('第 $realWeek 周'), findsOneWidget);
    expect(tester.widget<TextButton>(backToToday()).onPressed, isNull);
  });

  testWidgets('动画进行中连点下一周：每次点击都推进一周，不卡住不横扫', (tester) async {
    // 回归：旧实现动画中再点时 _viewWeek 未提交、begin 是中途位移——
    // 连点同向会重复设置同一个目标（看起来卡住）。
    await pumpTall(tester, wrapApp());

    await tester.tap(find.byTooltip('下一周'));
    // 不等动画结束立刻再点（进入 _settle.isAnimating 分支）
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byTooltip('下一周'));
    await tester.pumpAndSettle();

    expect(find.text('第 ${realWeek + 2} 周'), findsOneWidget,
        reason: '连点两次应翻到第 realWeek+2 周');
    expect(find.text('第 ${realWeek + 1} 周'), findsNothing);
  });

  testWidgets('翻周动画进行中点「回到本周」不被吞掉', (tester) async {
    // 回归：目标周恰好等于（尚未提交的）当前周时，旧实现在结算前
    // 提前 return，这次点击被吞、最终停在下一周。
    await pumpTall(tester, wrapApp());

    await tester.tap(find.byTooltip('下一周'));
    await tester.pump(const Duration(milliseconds: 50)); // 动画进行中
    await tester.tap(find.text('回到本周'));
    await tester.pumpAndSettle();

    expect(find.text('第 $realWeek 周'), findsOneWidget);
  });

  testWidgets('翻周动画中途改为拖拽：结算后从干净状态跟随手指', (tester) async {
    // 回归：动画被手势打断时只 stop 不结算，pending 与中途位移带进
    // 后续判定；「连续切换后卡住」即半途状态无入口可收敛。
    await pumpTall(tester, wrapApp());

    await tester.tap(find.byTooltip('下一周'));
    await tester.pump(const Duration(milliseconds: 50)); // 动画进行中

    // 手指按下网格（触发结算：pending 立即提交为当前周），
    // 小幅拖拽不足阈值后松手 → 弹回，稳定停在下一周。
    // 动画中本周与相邻周网格同屏，取第一张（当前周）。
    final gesture = await tester.startGesture(
        tester.getCenter(find.byType(TimetableGrid).first));
    await gesture.moveBy(const Offset(-8, 0));
    await gesture.moveBy(const Offset(-8, 0));
    await gesture.moveBy(const Offset(-8, 0));
    await gesture.moveBy(const Offset(-30, 0));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('第 ${realWeek + 1} 周'), findsOneWidget);
    expect(tester.widget<TextButton>(backToToday()).onPressed, isNotNull);
  });

  testWidgets('网格左右滑动切换周次，周条文案联动', (tester) async {
    await pumpTall(tester, wrapApp());

    // 往左滑 = 下一周（内容向左走）。
    await tester.fling(
      find.byType(TimetableGrid),
      const Offset(-400, 0),
      1200,
    );
    await tester.pumpAndSettle();
    expect(find.text('第 ${realWeek + 1} 周'), findsOneWidget);
    expect(tester.widget<TextButton>(backToToday()).onPressed, isNotNull);

    // 往右滑 = 上一周，滑回本周。
    await tester.fling(
      find.byType(TimetableGrid),
      const Offset(400, 0),
      1200,
    );
    await tester.pumpAndSettle();
    expect(find.text('第 $realWeek 周'), findsOneWidget);
    expect(tester.widget<TextButton>(backToToday()).onPressed, isNull);
  });

  testWidgets('跟手翻周：拖拽中相邻周网格同屏，拖一半松手弹回', (tester) async {
    await pumpTall(tester, wrapApp());

    final gesture = await tester.startGesture(tester.getCenter(
      find.byType(TimetableGrid),
    ));
    // 拖出一半：本周网格跟着位移，下一周网格从右侧露出。
    // 三小步累计跨过拖拽斜距（判胜帧只触发 start），最后一步才有 update。
    await gesture.moveBy(const Offset(-8, 0));
    await gesture.moveBy(const Offset(-8, 0));
    await gesture.moveBy(const Offset(-8, 0));
    await gesture.moveBy(const Offset(-96, 0));
    await tester.pump(); // 只推进一帧，不结算吸附
    expect(
      find.byType(TimetableGrid),
      findsNWidgets(2),
      reason: '拖拽中应同时渲染本周与相邻周两张网格',
    );
    expect(find.text('第 $realWeek 周'), findsOneWidget,
        reason: '未松手前周次不变');

    // 拖一半就松手（位移 < 40% 且无速度）：弹回原周。
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(TimetableGrid), findsOneWidget);
    expect(find.text('第 $realWeek 周'), findsOneWidget,
        reason: '拖一半松手应弹回，不翻周');

    // 拖过阈值再松手：翻到下一周。
    final g2 = await tester.startGesture(tester.getCenter(
      find.byType(TimetableGrid),
    ));
    await g2.moveBy(const Offset(-8, 0));
    await g2.moveBy(const Offset(-8, 0));
    await g2.moveBy(const Offset(-8, 0));
    await g2.moveBy(const Offset(-236, 0));
    await g2.up();
    await tester.pumpAndSettle();
    expect(find.text('第 ${realWeek + 1} 周'), findsOneWidget);
  });

  testWidgets('周次选择弹层：跳到第 5 周显示无课横幅', (tester) async {
    await pumpTall(tester, wrapApp());

    await tester.tap(find.text('第 $realWeek 周'));
    await tester.pumpAndSettle();
    expect(find.text('选择周次'), findsOneWidget);
    expect(find.text('第 19 周'), findsOneWidget);

    await tester.tap(find.text('第 5 周'));
    await tester.pumpAndSettle();
    expect(find.text('第 5 周'), findsOneWidget);
    expect(find.textContaining('第 5 周无课安排'), findsOneWidget);
  });
  testWidgets('套沉浸标题栏后：首屏避开标题栏，滚动时内容钻到它下面', (tester) async {
    // 回归：Scaffold 挂了 appBar 会把 body 的 MediaQuery.padding.top 清成 0，
    // 而 ListView 又只在 padding 为 null 时自动套用 MediaQuery 留白 ——
    // 课表页是显式 padding，所以必须自己补上标题栏高度，否则首屏内容会被压住。
    //
    // 视口显式钉死并复位：前面的用例用 pumpTall 把测试面拉到 420x2000，
    // 那份尺寸会残留到后续用例，页面撑不满视口就滚不动，jumpTo 直接失效。
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: ImmersiveScaffold(
        title: '动态课程表',
        body: SchedulePage(repository: InMemoryTimetableRepository(data)),
      ),
    ));
    await tester.pumpAndSettle();

    final header = find.text('软件2615');
    expect(tester.getTopLeft(header).dy, greaterThanOrEqualTo(kToolbarHeight));

    // 纵向列表 = 页面自己那个（横向课表网格也是 Scrollable，按轴向挑）
    final verticalList = find
        .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down)
        .first;
    final position = tester.state<ScrollableState>(verticalList).position;
    expect(position.maxScrollExtent, greaterThan(60),
        reason: '页面要能滚动，否则这个用例测不到折叠进度');

    // 往上一推，班级名就钻进标题栏底下（毛玻璃这才有东西可糊）。
    // 只滚 60px：标题行仍半露在视口里不会被回收，又已经进入标题栏那条带；
    // 用 jumpTo 而不是 drag —— drag 抬手的惯性会把首屏几行直接甩出缓存区。
    position.jumpTo(60);
    await tester.pump();
    expect(tester.getTopLeft(header).dy, lessThan(kToolbarHeight));

    await tester.pumpAndSettle();
    // 整条统一模糊：只有一层（分带写法已废）
    expect(find.byType(BackdropFilter), findsOneWidget);
  });
}

/// 无操作缓存：widget 测试环境没有 path_provider 平台通道实现，
/// 默认的 FileTimetableCache 会挂死或留下 pending timer，必须注入这个。
class _NoCache implements TimetableCache {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String raw) async {}
}
