import 'package:yuki_blog_app/core/timetable_resolver.dart';

/// 顺序对应学校考勤表的 F、G、H、I 四列。数值统一按节数填写。
enum AttendanceColumn {
  absent('旷课'),
  late('迟到'),
  early('早退'),
  leave('请假');

  const AttendanceColumn(this.label);
  final String label;
}

enum AttendanceKind {
  sick('病假', AttendanceColumn.leave),
  personal('事假', AttendanceColumn.leave),
  official('公假', AttendanceColumn.leave),
  absent('旷课', AttendanceColumn.absent),
  late('迟到', AttendanceColumn.late),
  early('早退', AttendanceColumn.early);

  const AttendanceKind(this.label, this.column);
  final String label;
  final AttendanceColumn column;
}

String attendanceWeekday(DateTime date) => '周${'一二三四五六日'[date.weekday - 1]}';

String attendanceDate(DateTime date) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(date.month)}.${two(date.day)}（${attendanceWeekday(date)}）';
}

/// 日期按校历日存储，不随设备时区变化换算为另一天。
DateTime attendanceDay(DateTime date, [int offset = 0]) =>
    DateTime(date.year, date.month, date.day + offset);

/// 节序按学校教程填写。两节用顿号，三节起用半角连字符。
class PeriodRange {
  const PeriodRange(this.first, this.last);
  final int first;
  final int last;
  int get length => last - first + 1;
  String get label => switch (length) {
    1 => '$first',
    2 => '$first、$last',
    _ => '$first-$last',
  };
}

/// 一次登记可选多段，上交时各段单独成行。
class AttendanceEntry {
  AttendanceEntry({
    required String name,
    required DateTime date,
    required this.kind,
    required Iterable<int> periods,
  }) : name = name.trim(),
       date = attendanceDay(date),
       periods = List.unmodifiable(periods.toSet().toList()..sort()) {
    if (!validName(this.name)) {
      throw const FormatException('请填写有效姓名，不能包含数字或分隔符');
    }
    if (this.periods.isEmpty ||
        this.periods.first < 1 ||
        this.periods.last > maxPeriod) {
      throw const FormatException('请选择有效节次');
    }
  }

  static const maxPeriod = 11;
  static bool validName(String name) =>
      name.length <= 40 &&
      RegExp(r'\p{L}', unicode: true).hasMatch(name) &&
      !RegExp(r'[\x00-\x1f0-9０-９、,，]').hasMatch(name) &&
      !RegExp(r'^[=+@-]').hasMatch(name.trim());

  final String name;
  final DateTime date;
  final AttendanceKind kind;
  final List<int> periods;

  Iterable<PeriodRange> get ranges sync* {
    var first = periods.first;
    var last = first;
    for (final period in periods.skip(1)) {
      if (period != last + 1) {
        yield PeriodRange(first, last);
        first = period;
      }
      last = period;
    }
    yield PeriodRange(first, last);
  }

  String get periodText => ranges.map((r) => r.label).join('，');

  Map<String, dynamic> toJson() => {
    'name': name,
    'date': date.toIso8601String().substring(0, 10),
    'kind': kind.name,
    'periods': periods,
  };

  factory AttendanceEntry.fromJson(Map<String, dynamic> json) {
    final raw = json['date'] as String;
    final date = DateTime.parse(raw);
    if (date.toIso8601String().split('T').first != raw) {
      throw const FormatException('考勤日期无效');
    }
    return AttendanceEntry(
      name: json['name'] as String,
      date: date,
      kind: AttendanceKind.values.byName(json['kind'] as String),
      periods: (json['periods'] as List).cast<int>(),
    );
  }
}

/// 与校园演示账号无关的本机登记簿。按实际日期取周，跨年或新学期不串周。
class AttendanceBook {
  AttendanceBook({
    Iterable<String> roster = const [],
    Iterable<AttendanceEntry> entries = const [],
  }) : roster = List.unmodifiable(roster),
       entries = List.unmodifiable(entries);

  final List<String> roster;
  final List<AttendanceEntry> entries;

  AttendanceBook withRoster(Iterable<String> names) =>
      AttendanceBook(roster: names, entries: entries);

  AttendanceBook remove(AttendanceEntry original) => AttendanceBook(
    roster: roster,
    entries: entries.where((e) => e != original),
  );

  /// 相同姓名、日期和类型的补登合并节次，重叠时拒绝整次保存。
  AttendanceBook save(AttendanceEntry value, {AttendanceEntry? replacing}) {
    final next = entries.toList();
    final position = replacing == null ? next.length : next.indexOf(replacing);
    if (replacing != null) next.removeAt(position);
    for (final old in next) {
      if (old.name != value.name || old.date != value.date) continue;
      final overlap = value.periods.where(old.periods.contains);
      if (overlap.isNotEmpty) {
        throw FormatException(
          '${value.name}第 ${overlap.join('、')} 节已登记${old.kind.label}，请修改原记录或调整节次',
        );
      }
    }
    final index = next.indexWhere(
      (old) =>
          old.name == value.name &&
          old.date == value.date &&
          old.kind == value.kind,
    );
    if (index < 0) {
      next.insert(position, value);
    } else {
      next[index] = AttendanceEntry(
        name: value.name,
        date: value.date,
        kind: value.kind,
        periods: [...next[index].periods, ...value.periods],
      );
    }
    return AttendanceBook(roster: roster, entries: next);
  }

  Map<String, dynamic> toJson() => {
    'roster': roster,
    'entries': entries.map((e) => e.toJson()).toList(),
  };

  factory AttendanceBook.fromJson(Map<String, dynamic> json) => AttendanceBook(
    roster: (json['roster'] as List).cast<String>(),
    entries: (json['entries'] as List).cast<Map<String, dynamic>>().map(
      AttendanceEntry.fromJson,
    ),
  );
}

typedef AttendanceRow = ({AttendanceEntry entry, PeriodRange range});

/// 预览和实际导出共用一份已分行、按日排序的快照。
class AttendanceReport {
  AttendanceReport({
    required TimetableResolver resolver,
    required this.week,
    required AttendanceBook book,
  }) : className = resolver.data.meta.className,
       monday = attendanceDay(resolver.mondayOf(week)) {
    RangeError.checkValueInInterval(
      week,
      1,
      resolver.data.meta.totalWeeks,
      'week',
    );
    final byDay = <DateTime, List<AttendanceEntry>>{};
    final end = attendanceDay(monday, 7);
    for (final e in book.entries) {
      if (!e.date.isBefore(monday) && e.date.isBefore(end)) {
        (byDay[e.date] ??= []).add(e);
      }
    }
    days = Map.unmodifiable({
      for (final date in byDay.keys.toList()..sort())
        date: List<AttendanceEntry>.unmodifiable(byDay[date]!),
    });
    entries = List.unmodifiable(days.values.expand((list) => list));
    rows = List.unmodifiable([
      for (final e in entries)
        for (final r in e.ranges) (entry: e, range: r),
    ]);
  }
  static const college = '人工智能学院';
  static const teacher = '丁灿';
  final int week;
  final String className;
  final DateTime monday;
  late final Map<DateTime, List<AttendanceEntry>> days;
  late final List<AttendanceEntry> entries;
  late final List<AttendanceRow> rows;
  int get studentCount => entries.map((e) => e.name).toSet().length;
  int count([AttendanceColumn? column]) => rows.fold(
    0,
    (sum, row) =>
        sum +
        (column == null || row.entry.kind.column == column
            ? row.range.length
            : 0),
  );

  String get fileName {
    final safe = className.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
    final name = safe.endsWith('班') ? safe : '$safe班';
    return '$name第$week周考勤表.xlsx';
  }
}
