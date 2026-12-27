import 'package:flutter/material.dart';

import '../../core/attendance/attendance_files.dart';
import '../../core/attendance/attendance_store.dart';
import '../../core/timetable_resolver.dart';
import '../../models/attendance.dart';
import '../schedule/widgets/week_bar.dart';
import 'attendance_editor.dart';
import 'attendance_preview.dart';
import 'attendance_roster.dart';
import 'attendance_widgets.dart';

class AttendancePage extends StatefulWidget {
  const AttendancePage({
    super.key,
    required this.resolver,
    required this.initialWeek,
    this.store,
    this.files = const AttendanceFiles(),
    this.offline = false,
  });
  final TimetableResolver resolver;
  final int initialWeek;
  final AttendanceStore? store;
  final AttendanceFiles files;
  final bool offline;

  @override
  State<AttendancePage> createState() => _AttendancePageState();
}

class _AttendancePageState extends State<AttendancePage> {
  late final _store =
      widget.store ?? AttendanceStore(widget.resolver.data.meta.className);
  late int _week = widget.initialWeek;
  AttendanceBook? _book;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final book = await _store.read();
      if (mounted) setState(() => _book = book);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  // 以磁盘写入成功为准。失败时保留原列表，编辑页保留未保存的内容。
  Future<void> _commit(AttendanceBook next) async {
    await _store.write(next);
    if (mounted) setState(() => _book = next);
  }

  void _roster() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AttendanceRosterPage(
          book: _book!,
          files: widget.files,
          onCommit: _commit,
        ),
      ),
    );
  }

  void _edit(AttendanceReport report, [AttendanceEntry? entry]) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AttendanceEditor(
          book: _book!,
          report: report,
          entry: entry,
          schedule: widget.resolver.resolve(report.week),
          offline: widget.offline,
          onCommit: _commit,
        ),
      ),
    );
  }

  void _preview(AttendanceReport report) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AttendancePreview(report: report, files: widget.files),
      ),
    );
  }

  void _switchWeek(int week) => setState(() => _week = week);

  @override
  Widget build(BuildContext context) {
    final resolver = widget.resolver;
    final meta = resolver.data.meta;
    final today = attendanceDay(DateTime.now());
    final inTerm =
        !today.isBefore(meta.week1Monday) &&
        !today.isAfter(resolver.sundayOf(meta.totalWeeks));
    final current = inTerm ? resolver.currentWeek(today) : 0;
    final book = _book;
    final report = book == null
        ? null
        : AttendanceReport(resolver: resolver, week: _week, book: book);
    return Scaffold(
      appBar: AppBar(
        title: const Text('班级考勤'),
        actions: [
          TextButton.icon(
            onPressed: book == null ? null : _roster,
            icon: const Icon(Icons.contacts_outlined, size: 19),
            label: const Text('花名册'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: report == null
          ? Center(
              child: _failed
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('本机考勤数据读取失败，原记录已保留'),
                        TextButton(onPressed: _load, child: const Text('重新读取')),
                      ],
                    )
                  : const CircularProgressIndicator(),
            )
          : AttendanceBody(
              child: ListView(
                key: ValueKey(_week),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  WeekBar(
                    week: _week,
                    totalWeeks: meta.totalWeeks,
                    currentWeek: current,
                    weekMonday: report.monday,
                    weekSunday: attendanceDay(report.monday, 6),
                    onPrev: () => _switchWeek(_week - 1),
                    onNext: () => _switchWeek(_week + 1),
                    onToday: () => _switchWeek(current),
                    onPickWeek: () => showWeekPicker(
                      context,
                      week: _week,
                      totalWeeks: meta.totalWeeks,
                      currentWeek: current,
                      week1Monday: meta.week1Monday,
                      onPick: _switchWeek,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _WeeklyOverview(report: report),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 20, 2, 8),
                    child: Row(
                      children: [
                        Text(
                          '登记记录',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const Spacer(),
                        if (current != 0 && _week != current)
                          TextButton(
                            onPressed: () => _switchWeek(current),
                            child: const Text('回到本周'),
                          ),
                      ],
                    ),
                  ),
                  if (report.entries.isEmpty)
                    _EmptyWeek(
                      hasRoster: book!.roster.isNotEmpty,
                      onRoster: _roster,
                    )
                  else
                    for (final group in report.days.entries)
                      _DayRecords(
                        date: group.key,
                        entries: group.value,
                        onEdit: (entry) => _edit(report, entry),
                      ),
                  const SizedBox(height: 18),
                  Text(
                    '名单和记录仅存本机，同一设备上的校园账号共用。',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
      bottomNavigationBar: report == null
          ? null
          : AttendanceActions(
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _preview(report),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.table_view_outlined, size: 18),
                      label: const Text('预览导出'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _edit(report),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.add, size: 19),
                      label: const Text('登记考勤'),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _WeeklyOverview extends StatelessWidget {
  const _WeeklyOverview({required this.report});
  final AttendanceReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              Text(
                report.className,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '${report.studentCount} 人，导出 ${report.rows.length} 行',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          Divider(height: 28, color: scheme.primary.withValues(alpha: .14)),
          Row(
            children: [
              for (final col in [
                AttendanceColumn.leave,
                AttendanceColumn.absent,
                AttendanceColumn.late,
                AttendanceColumn.early,
              ])
                Expanded(
                  child: Column(
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text.rich(
                          TextSpan(
                            text: '${report.count(col)}',
                            children: [
                              TextSpan(
                                text: ' 节',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.primary,
                                ),
                              ),
                            ],
                          ),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(col.label, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyWeek extends StatelessWidget {
  const _EmptyWeek({required this.hasRoster, required this.onRoster});
  final bool hasRoster;
  final VoidCallback onRoster;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 28),
        child: Column(
          children: [
            Icon(
              Icons.fact_check_outlined,
              size: 38,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text('本周还没有记录', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              hasRoster ? '点击「登记考勤」选择同学和节次。' : '可直接输入姓名，或先导入全班名单。',
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            if (!hasRoster)
              TextButton(onPressed: onRoster, child: const Text('导入花名册')),
          ],
        ),
      ),
    );
  }
}

class _DayRecords extends StatelessWidget {
  const _DayRecords({
    required this.date,
    required this.entries,
    required this.onEdit,
  });
  final DateTime date;
  final List<AttendanceEntry> entries;
  final ValueChanged<AttendanceEntry> onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        color: theme.brightness == Brightness.light
            ? colors.surfaceContainerLowest
            : colors.surfaceContainer,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Text(
                attendanceDate(date),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                ),
              ),
            ),
            for (final (i, e) in entries.indexed) ...[
              if (i != 0) const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                title: Text(e.name, style: theme.textTheme.titleSmall),
                subtitle: Text('第 ${e.periodText} 节，共 ${e.periods.length} 节'),
                leading: AttendanceTag(kind: e.kind),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onEdit(e),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
