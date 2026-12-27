import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuki_blog_app/app/theme.dart';
import 'package:yuki_blog_app/core/api/json_store_memory.dart';
import 'package:yuki_blog_app/core/attendance/attendance_files.dart';
import 'package:yuki_blog_app/core/attendance/attendance_store.dart';
import 'package:yuki_blog_app/core/timetable_resolver.dart';
import 'package:yuki_blog_app/features/attendance/attendance_page.dart';
import 'package:yuki_blog_app/models/attendance.dart';
import 'package:yuki_blog_app/models/timetable.dart';

class _Files extends AttendanceFiles {
  List<String>? names;
  AttendanceReport? saved;
  bool cancel = false;
  bool fail = false;

  @override
  Future<List<String>?> pickRoster() async => names;

  @override
  Future<bool> save(AttendanceReport report) async {
    if (fail) throw const FileSystemException();
    if (cancel) return false;
    saved = report;
    return true;
  }
}

class _Storage extends MemoryJsonStore {
  bool failRead = false;
  bool failWrite = false;
  @override
  Future<Map<String, dynamic>?> read(String key) async {
    if (failRead) throw const FileSystemException();
    return super.read(key);
  }

  @override
  Future<void> write(String key, Map<String, dynamic> value) async {
    if (failWrite) throw const FileSystemException();
    await super.write(key, value);
  }
}

void main() {
  final resolver = TimetableResolver(
    TimetableData.fromRawJson(
      File('assets/data/schedule-2615.json').readAsStringSync(),
    ),
  );
  late _Files files;
  late _Storage storage;
  late AttendanceStore store;
  setUp(() {
    files = _Files();
    storage = _Storage();
    store = AttendanceStore(resolver.data.meta.className, storage: storage);
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: AttendancePage(
          resolver: resolver,
          initialWeek: 17,
          store: store,
          files: files,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    final finder = find.text(label);
    if (finder.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        finder,
        160,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
        maxScrolls: 10,
      );
      await t.pumpAndSettle();
    }
    expect(finder, findsOneWidget, reason: label);
    if (finder.hitTestable().evaluate().isEmpty) {
      await t.ensureVisible(finder);
      await t.pumpAndSettle();
    }
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> back(WidgetTester t) async {
    await t.pageBack();
    await t.pumpAndSettle();
  }

  Future<void> register(
    WidgetTester t,
    String names,
    List<String> periods,
  ) async {
    await tap(t, '登记考勤');
    await t.enterText(find.byType(TextField), names);
    for (final label in ['周一\n12/21', '病假', ...periods, '保存登记']) {
      await tap(t, label);
    }
  }

  testWidgets('登记、预览拆行、导出、修改、确认删除和空周导出', (t) async {
    await open(t);
    await register(t, '甲同学', ['1', '2', '3', '4', '7', '8']);
    expect(find.text('第 1-4，7、8 节，共 6 节'), findsOneWidget);
    expect(find.text('1 人，导出 2 行'), findsOneWidget);
    await tap(t, '预览导出');
    expect(find.text('共 1 人，2 行，6 节'), findsOneWidget);
    expect(find.text('1-4'), findsOneWidget);
    expect(find.text('7、8'), findsOneWidget);
    await tap(t, '导出 Excel');
    expect(files.saved!.fileName, '软件2615班第17周考勤表.xlsx');
    expect(files.saved!.count(), 6);
    await back(t);
    await tap(t, '甲同学');
    await tap(t, '早退');
    await tap(t, '清空');
    await tap(t, '8');
    await tap(t, '保存修改');
    expect((await store.read()).entries.single.kind, AttendanceKind.early);
    expect(find.text('第 8 节，共 1 节'), findsOneWidget);
    await tap(t, '甲同学');
    await t.tap(find.byTooltip('删除记录'));
    await t.pumpAndSettle();
    await tap(t, '取消');
    expect((await store.read()).entries, hasLength(1));
    await t.tap(find.byTooltip('删除记录'));
    await t.pumpAndSettle();
    await tap(t, '确认删除');
    expect(find.text('本周还没有记录'), findsOneWidget);
    expect((await store.read()).entries, isEmpty);
    await tap(t, '预览导出');
    await tap(t, '导出 Excel');
    expect(files.saved!.rows, isEmpty);
  });

  testWidgets('导入只填草稿，显式保存后可搜索、多选、按当天课表选节和切周', (t) async {
    await open(t);
    await tap(t, '导入花名册');
    files.names = ['甲同学', '乙同学'];
    await tap(t, '从 Excel 导入');
    expect((await store.read()).roster, isEmpty);
    await tap(t, '保存名单（2 人）');
    expect((await store.read()).roster, files.names);
    await tap(t, '登记考勤');
    await tap(t, '选同学');
    await t.enterText(find.byType(TextField).last, '乙');
    await t.pumpAndSettle();
    expect(find.text('甲同学'), findsNothing);
    await tap(t, '乙同学');
    await t.enterText(find.byType(TextField).last, '');
    await t.pumpAndSettle();
    await tap(t, '甲同学');
    await tap(t, '确定（2 人）');
    await tap(t, '周一\n12/21');
    await tap(t, '公假');
    final course = find.textContaining('1-2节').first;
    await t.ensureVisible(course);
    await t.pumpAndSettle();
    await t.tap(course);
    await t.pumpAndSettle();
    expect(find.text('已选 2 节'), findsOneWidget);
    await tap(t, '保存登记');
    expect((await store.read()).entries.map((e) => e.name), ['乙同学', '甲同学']);
    await t.tap(find.byTooltip('下一周'));
    await t.pumpAndSettle();
    expect(find.text('第 18 周'), findsOneWidget);
    expect(find.text('本周还没有记录'), findsOneWidget);
    await t.tap(find.byTooltip('上一周'));
    await t.pumpAndSettle();
    expect(find.text('2 人，导出 2 行'), findsOneWidget);
  });

  testWidgets('一批内最后一个人有冲突时不写入前面的人', (t) async {
    await open(t);
    await register(t, '甲同学', ['7']);
    await register(t, '乙同学、甲同学', ['7', '8']);
    expect(find.textContaining('已登记病假'), findsOneWidget);
    expect((await store.read()).entries.single.name, '甲同学');
    expect(find.text('保存登记'), findsOneWidget);
    await tap(t, '7');
    await tap(t, '保存登记');
    expect((await store.read()).entries.first.periods, [7, 8]);
  });

  testWidgets('读写失败留住原数据和草稿，取消和导出失败分别处理', (t) async {
    storage.failRead = true;
    await open(t);
    expect(find.text('登记考勤'), findsNothing);
    storage.failRead = false;
    await tap(t, '重新读取');
    storage.failWrite = true;
    await register(t, '甲同学', ['1']);
    expect((await store.read()).entries, isEmpty);
    expect(find.textContaining('原记录已保留'), findsOneWidget);
    storage.failWrite = false;
    await tap(t, '保存登记');
    expect((await store.read()).entries.single.name, '甲同学');
    await tap(t, '预览导出');
    files.cancel = true;
    await tap(t, '导出 Excel');
    expect(find.textContaining('考勤表已保存'), findsNothing);
    files.fail = true;
    await tap(t, '导出 Excel');
    expect(find.textContaining('导出失败'), findsOneWidget);
    expect((await store.read()).entries, hasLength(1));
  });

  testWidgets('小屏大字号和软键盘下能编辑名单和登记', (t) async {
    await open(t, size: const Size(320, 620), scale: 1.25);
    await tap(t, '花名册');
    addTearDown(t.view.resetViewInsets);
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.enterText(find.byType(TextField), '甲同学\n乙同学');
    await t.pumpAndSettle();
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await tap(t, '保存名单（2 人）');
    await register(t, '甲同学', ['1', '11']);
    await tap(t, '预览导出');
    expect(find.text('共 1 人，2 行，2 节'), findsOneWidget);
  });

  testWidgets('小屏选周后，预览文件名随当前周更新', (t) async {
    await open(t, size: const Size(320, 620), scale: 1.25);
    await tap(t, '第 17 周');
    await tap(t, '第 2 周');
    await tap(t, '预览导出');
    expect(find.text('软件2615班第2周考勤表.xlsx'), findsOneWidget);
  });

  testWidgets('横屏键盘弹出仍可输入、搜索和选择同学', (t) async {
    await open(t, size: const Size(844, 390));
    await tap(t, '花名册');
    addTearDown(t.view.resetViewInsets);
    const keyboard = FakeViewPadding(bottom: 230);
    t.view.viewInsets = keyboard;
    await t.enterText(find.byType(TextField), '甲同学\n乙同学');
    await t.pumpAndSettle();
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await tap(t, '保存名单（2 人）');
    await tap(t, '登记考勤');
    await tap(t, '选同学');
    t.view.viewInsets = keyboard;
    await t.enterText(find.byType(TextField).last, '乙');
    await t.pumpAndSettle();
    expect(find.text('甲同学'), findsNothing);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await tap(t, '乙同学');
    await tap(t, '确定（1 人）');
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '乙同学');
  });
}
