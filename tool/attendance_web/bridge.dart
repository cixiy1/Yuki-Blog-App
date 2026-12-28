import 'dart:convert';
import 'dart:js_interop';

import 'package:yuki_blog_app/core/attendance/attendance_excel.dart';
import 'package:yuki_blog_app/core/timetable_resolver.dart';
import 'package:yuki_blog_app/models/attendance.dart';
import 'package:yuki_blog_app/models/timetable.dart';

@JS('attendanceEngine')
external set _engine(JSObject value);

void main() {
  _engine = createJSInteropWrapper(AttendanceEngine());
}

/// 轻量网页和 Flutter 客户端共用同一套校历、冲突校验、拆行和 Excel 生成代码。
/// 这里只处理当前设备上的数据，不接触网络或存储。
@JSExport()
class AttendanceEngine {
  late TimetableResolver _resolver;

  String _reply(Object? Function() action) {
    try {
      return jsonEncode({'data': action()});
    } on FormatException catch (e) {
      return jsonEncode({'error': e.message});
    } catch (_) {
      return jsonEncode({'error': '内容无法读取，请检查文件或重新打开。原有数据不会被覆盖。'});
    }
  }

  String configure(String calendar) => _reply(() {
    final meta = jsonDecode(calendar) as Map<String, dynamic>;
    _resolver = TimetableResolver(TimetableData.fromJson({'meta': meta}));
    final today = attendanceDay(DateTime.now());
    final inTerm =
        !today.isBefore(_resolver.data.meta.week1Monday) &&
        !today.isAfter(_resolver.sundayOf(_resolver.data.meta.totalWeeks));
    return {
      'className': _resolver.data.meta.className,
      'totalWeeks': _resolver.data.meta.totalWeeks,
      'currentWeek': _resolver.currentWeek(today),
      'inTerm': inTerm,
      'today': _iso(today),
      'kinds': {for (final k in AttendanceKind.values) k.name: k.label},
      'maxPeriod': AttendanceEntry.maxPeriod,
      'college': AttendanceReport.college,
      'teacher': AttendanceReport.teacher,
    };
  });

  String _iso(DateTime day) => day.toIso8601String().split('T').first;

  String roster(JSUint8Array data) =>
      _reply(() => parseAttendanceRoster(data.toDart));

  AttendanceBook _read(String raw) {
    if (raw.isEmpty) return AttendanceBook();
    final book = AttendanceBook.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
    _checkRoster(book.roster);
    return book;
  }

  void _checkRoster(List<String> names) {
    if (!names.every(AttendanceEntry.validName)) {
      throw const FormatException('名单每行只填一人，请检查姓名和分隔符');
    }
    if (names.toSet().length != names.length) {
      throw const FormatException('有同名同学，请分别加上文字标记');
    }
  }

  String restore(String raw) => _reply(() {
    final book = _read(raw);
    final seen = <(String, DateTime, int)>{};
    for (final entry in book.entries) {
      for (final p in entry.periods) {
        if (!seen.add((entry.name, entry.date, p))) {
          throw const FormatException('备份中有重叠节次，已停止恢复');
        }
      }
    }
    return jsonEncode(book.toJson());
  });

  String report(String raw, int week) => _reply(() {
    final book = _read(raw);
    final r = AttendanceReport(resolver: _resolver, week: week, book: book);
    final indices = {for (final (i, e) in book.entries.indexed) e: i};
    return {
      'fileName': r.fileName,
      'roster': book.roster,
      'dates': [for (var i = 0; i < 7; i++) _iso(attendanceDay(r.monday, i))],
      'entries': [
        for (final e in r.entries)
          {...e.toJson(), 'index': indices[e], 'periodText': e.periodText},
      ],
      'rows': [
        for (final row in r.rows)
          {
            'name': row.entry.name,
            'kind': row.entry.kind.name,
            'day': _iso(row.entry.date),
            if (row.dates.length > 1) 'multiDay': row.previewDate,
            'periods': row.range.label,
            'count': row.count,
          },
      ],
      'totals': {for (final c in AttendanceColumn.values) c.name: r.count(c)},
      'students': r.studentCount,
      'periods': r.count(),
    };
  });

  /// 浏览器先算出完整新状态，写入成功后才替换视图。批量冲突不会留下半批记录。
  String change(String raw, String payload) => _reply(() {
    var book = _read(raw);
    final p = jsonDecode(payload) as Map<String, dynamic>;
    final idx = p['index'] as int?;
    final original = idx == null ? null : book.entries[idx];
    switch (p['op']) {
      case 'roster':
        final names = (p['names'] as List).cast<String>();
        _checkRoster(names);
        book = book.withRoster(names);
      case 'delete':
        book = book.remove(original!);
      case 'save':
        final names = (p['names'] as List).cast<String>();
        if (names.isEmpty) throw const FormatException('请填写或选择同学');
        if (original != null && names.length != 1) {
          throw const FormatException('修改时请选择一名同学');
        }
        if (names.toSet().length != names.length) {
          throw const FormatException('同一批登记中有重复姓名');
        }
        for (final name in names) {
          book = book.save(
            AttendanceEntry.fromJson({
              'date': p['date'],
              'name': name,
              'kind': p['kind'],
              'periods': p['periods'],
            }),
            replacing: original,
          );
        }
      default:
        throw const FormatException('无法保存这项操作');
    }
    return jsonEncode(book.toJson());
  });

  JSUint8Array excel(String raw, int week, JSUint8Array template) {
    final report = AttendanceReport(
      resolver: _resolver,
      week: week,
      book: _read(raw),
    );
    return exportAttendanceExcel(template.toDart, report).toJS;
  }
}
