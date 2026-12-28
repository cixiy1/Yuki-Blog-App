import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yuki_blog_app/core/api/json_store_io.dart';
import 'package:yuki_blog_app/core/api/json_store_memory.dart';
import 'package:yuki_blog_app/core/attendance/attendance_store.dart';
import 'package:yuki_blog_app/core/timetable_resolver.dart';
import 'package:yuki_blog_app/models/attendance.dart';
import 'package:yuki_blog_app/models/timetable.dart';

void main() {
  final resolver = TimetableResolver(
    TimetableData.fromRawJson(
      File('assets/data/schedule-2615.json').readAsStringSync(),
    ),
  );
  AttendanceEntry entry(
    List<int> p, {
    String name = '甲同学',
    int day = 21,
    AttendanceKind kind = AttendanceKind.sick,
  }) => AttendanceEntry(
    name: name,
    date: DateTime(2026, 12, day, 18, 30),
    kind: kind,
    periods: p,
  );

  test('第 17 周的 4 次登记对应 3 人、5 行、14 节，不带下一周的内容', () {
    final book = AttendanceBook()
        .save(entry([8, 7, 2, 4, 1, 3, 2]))
        .save(entry([1, 2, 3, 4], name: '乙同学', kind: AttendanceKind.personal))
        .save(entry([7, 8], name: '丙同学'))
        .save(entry([1, 2], name: '丙同学', day: 25))
        .save(entry([1, 2], day: 28));
    final report = AttendanceReport(resolver: resolver, week: 17, book: book);
    expect(report.studentCount, 3);
    expect(report.rows.map((e) => e.range.label), [
      '1-4',
      '7、8',
      '1-4',
      '7、8',
      '1、2',
    ]);
    expect(report.count(), 14);
    expect(report.count(AttendanceColumn.leave), 14);
    expect(report.count(AttendanceColumn.absent), 0);
    expect(report.fileName, '软件2615班第17周考勤表.xlsx');
    expect(attendanceDate(report.rows.last.entry.date), '12.25（周五）');
  });

  test('同名同类型同节序才合写日期，多段仍各占一行，分别累计节数', () {
    final book = AttendanceBook(
      entries: [
        for (final day in [27, 23, 21, 25, 22])
          entry([1, 2, 3, 7, 8], day: day),
        entry([1, 2, 3], day: 24),
        entry([1, 2, 3, 7, 8], day: 26, kind: AttendanceKind.personal),
        entry([1, 2, 3, 7, 8], name: '乙同学'),
      ],
    );
    final report = AttendanceReport(resolver: resolver, week: 17, book: book);
    expect(report.entries.length, 8);
    expect(report.rows.first.previewDate, '12.21 周一\n至12.23 周三');
    expect(report.rows[5].previewDate, '12.25 周五，\n12.27 周日');
    expect(report.rows.last.previewDate, '12.26\n周六');
    expect(report.rows.map((r) => r.dateLabel), [
      '12.21-12.23（周一至周三）',
      '12.21-12.23（周一至周三）',
      '12.21（周一）',
      '12.21（周一）',
      '12.24（周四）',
      '12.25（周五），12.27（周日）',
      '12.25（周五），12.27（周日）',
      '12.26（周六）',
      '12.26（周六）',
    ]);
    expect(report.rows.map((r) => r.count), [9, 6, 3, 2, 3, 6, 4, 3, 2]);
    expect(report.count(), 38);
    expect(report.count(AttendanceColumn.leave), 38);
  });

  test('跨年周按实际日期隔离，周日计入、下周一排除，日期补零', () {
    final book = AttendanceBook(
      entries: [
        entry([8], day: 35),
        entry([7], day: 34),
        entry([1], day: 32),
        entry([9], day: 27),
        entry([4], day: 28),
      ],
    );
    final report = AttendanceReport(resolver: resolver, week: 18, book: book);
    expect(report.entries.map((e) => attendanceDate(e.date)), [
      '12.28（周一）',
      '01.01（周五）',
      '01.03（周日）',
    ]);
    expect(report.count(), 3);
    expect(
      () => AttendanceReport(resolver: resolver, week: 20, book: book),
      throwsRangeError,
    );
  });

  test('同日同类型补登合并，任意类型的重叠节次均拒绝，原列表不变', () {
    final original = AttendanceBook().save(entry([1, 2]));
    final book = original.save(entry([3, 4, 8]));
    expect(book.entries.single.periodText, '1-4，8');
    expect(original.entries.single.periodText, '1、2');
    expect(() => book.save(entry([3])), throwsFormatException);
    expect(
      () => book.save(entry([4, 5], kind: AttendanceKind.late)),
      throwsFormatException,
    );
    final changed = book.save(
      entry([8, 9], kind: AttendanceKind.early),
      replacing: book.entries.single,
    );
    expect(changed.entries.single.kind, AttendanceKind.early);
    expect(changed.remove(changed.entries.single).entries, isEmpty);
  });

  test('不登记空白、学号、空节次及越界节次', () {
    for (final invalid in [
      ' ',
      '26150001',
      '=A1',
      '同学\n姓名',
      '甲、乙',
      '甲,乙',
      '，',
      '---',
    ]) {
      expect(() => entry([1], name: invalid), throwsFormatException);
    }
    for (final p in [
      <int>[],
      [0],
      [12],
    ]) {
      expect(() => entry(p), throwsFormatException);
    }
    expect(entry([9, 10, 11]).periodText, '9-11');
    expect(entry([3]).periodText, '3');
  });

  test('按班级保存，重开后数据仍在，替换花名册不删除历史记录', () async {
    final storage = MemoryJsonStore();
    AttendanceStore load(String name) =>
        AttendanceStore(name, storage: storage);
    await load('软件2615')
        .write(AttendanceBook(roster: ['甲同学']).save(entry([3, 4])));
    final restored = await load('软件2615').read();
    expect(restored.roster, ['甲同学']);
    expect(restored.entries.single.date, DateTime(2026, 12, 21));
    expect(restored.withRoster([]).entries.single.periods, [3, 4]);
    expect((await load('其他班').read()).entries, isEmpty);
    expect(jsonEncode(storage.snapshot), isNot(contains('studentId')));
  });

  test('本机文件写入与损坏保护，不把读取错误当成空表', () async {
    final dir = await Directory.systemTemp.createTemp('attendance_test_');
    addTearDown(() => dir.delete(recursive: true));
    final storage = FileJsonStore(
      directory: Future.value(dir),
      strictRead: true,
    );
    final store = AttendanceStore('模拟班', storage: storage);
    expect((await store.read()).entries, isEmpty);
    await store.write(AttendanceBook().save(entry([1, 2, 4])));
    expect((await store.read()).entries.single.periodText, '1、2，4');
    final file = dir.listSync(recursive: true).whereType<File>().single;
    await file.writeAsString('incomplete');
    await expectLater(store.read(), throwsFormatException);
    expect(await file.readAsString(), 'incomplete');
  });
}
