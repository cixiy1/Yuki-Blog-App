import 'package:flutter/material.dart';

import '../../core/timetable_resolver.dart';
import '../../models/attendance.dart';
import 'attendance_widgets.dart';
import 'student_picker.dart';

class AttendanceEditor extends StatefulWidget {
  const AttendanceEditor({
    super.key,
    required this.book,
    required this.report,
    required this.schedule,
    required this.offline,
    required this.onCommit,
    this.entry,
  });

  final AttendanceBook book;
  final AttendanceReport report;
  final WeekSchedule schedule;
  final bool offline;
  final AttendanceEntry? entry;
  final AttendanceCommit onCommit;

  @override
  State<AttendanceEditor> createState() => _AttendanceEditorState();
}

class _AttendanceEditorState extends State<AttendanceEditor> {
  late final _names = TextEditingController(text: widget.entry?.name);
  late final _periods = <int>{...?widget.entry?.periods};
  late AttendanceKind? _kind = widget.entry?.kind;
  late DateTime _date;
  bool _busy = false;

  bool get _editing => widget.entry != null;

  @override
  void initState() {
    super.initState();
    final today = attendanceDay(DateTime.now());
    final monday = widget.report.monday;
    final inWeek =
        !today.isBefore(monday) && today.isBefore(attendanceDay(monday, 7));
    _date = widget.entry?.date ?? (inWeek ? today : monday);
  }

  @override
  void dispose() {
    _names.dispose();
    super.dispose();
  }

  List<String> get _selected => _names.text
      .split(RegExp(r'[、,，\n]'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  Future<void> _pickStudents() async {
    FocusScope.of(context).unfocus();
    final names = await showModalBottomSheet<List<String>>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => StudentPicker(
        roster: widget.book.roster,
        initial: _selected,
        multiple: !_editing,
      ),
    );
    if (mounted && names != null) _names.text = names.join('、');
  }

  Future<void> _commit(AttendanceBook next) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onCommit(next);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      attendanceMessage(context, '保存失败，原记录已保留。请检查设备空间后重试');
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final names = _selected;
    if (names.isEmpty) return attendanceMessage(context, '请填写或选择姓名');
    if (_editing && names.length != 1) {
      return attendanceMessage(context, '修改记录时请选择一名同学');
    }
    if (names.toSet().length != names.length) {
      return attendanceMessage(context, '同一批登记中有重复姓名');
    }
    if (_kind == null) return attendanceMessage(context, '请选择考勤类型');
    if (_periods.isEmpty) return attendanceMessage(context, '请至少选择一节课');
    var next = widget.book;
    try {
      for (final name in names) {
        final entry = AttendanceEntry(
          name: name,
          date: _date,
          kind: _kind!,
          periods: _periods,
        );
        next = next.save(entry, replacing: widget.entry);
      }
    } on FormatException catch (error) {
      return attendanceMessage(context, error.message);
    }
    // 先校验整批，再写一次。发生冲突时不部分提交。
    await _commit(next);
  }

  Future<void> _delete() async {
    final old = widget.entry!;
    final confirmed = await confirmRemoval(
      context,
      '删除这条记录？',
      '${old.name}，${attendanceDate(old.date)}第 ${old.periodText} 节，${old.kind.label}。',
    );
    if (!mounted || !confirmed) return;
    await _commit(widget.book.remove(old));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final courses = periodSuggestions(widget.schedule, _date.weekday);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_editing ? '修改考勤' : '登记考勤'),
          actions: [
            if (_editing)
              IconButton(
                onPressed: _busy ? null : _delete,
                tooltip: '删除记录',
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        body: AttendanceBody(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              TextField(
                controller: _names,
                enabled: !_busy,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: '姓名',
                  hintText: _editing ? '输入姓名' : '多人可用顿号分隔',
                  prefixIcon: const Icon(Icons.person_outline),
                  suffixIcon: widget.book.roster.isEmpty
                      ? null
                      : TextButton.icon(
                          onPressed: _pickStudents,
                          icon: const Icon(Icons.group_outlined, size: 18),
                          label: const Text('选同学'),
                        ),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                '第 ${widget.report.week} 周',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: _dayButton(attendanceDay(widget.report.monday, i)),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Text('考勤类型', style: theme.textTheme.titleSmall),
              const SizedBox(height: 6),
              for (var start = 0; start < 6; start += 3)
                Row(
                  children: [
                    for (final kind
                        in AttendanceKind.values.skip(start).take(3))
                      Expanded(
                        child: _option(
                          label: kind.label,
                          selected: _kind == kind,
                          onTap: () => setState(() => _kind = kind),
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('节次', style: theme.textTheme.titleSmall),
                  const Spacer(),
                  Text(
                    '已选 ${_periods.length} 节',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (var start = 1; start <= 9; start += 4)
                Row(
                  children: [
                    for (var p = start; p < start + 4; p++)
                      Expanded(child: _periodButton(p)),
                  ],
                ),
              if (courses.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  widget.offline ? '按离线课表选择，请核对调课信息' : '按当天课程选择',
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final course in courses)
                      FilterChip(
                        label: Text('${course.name} ${course.slot}节'),
                        selected: _periods.containsAll(course.periods),
                        onSelected: (value) => setState(() {
                          if (value) {
                            _periods.addAll(course.periods);
                          } else {
                            _periods.removeAll(course.periods);
                          }
                        }),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Text('不连续的节次会自动拆行。', style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        bottomNavigationBar: AttendanceActions(
          child: FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(_editing ? '保存修改' : '保存登记'),
          ),
        ),
      ),
    );
  }

  Widget _periodButton(int period) {
    if (period > AttendanceEntry.maxPeriod) {
      return TextButton(
        onPressed: _periods.isEmpty ? null : () => setState(_periods.clear),
        child: const Text('清空'),
      );
    }
    return _option(
      label: '$period',
      semantic: '第 $period 节',
      selected: _periods.contains(period),
      onTap: () => setState(() {
        if (!_periods.remove(period)) _periods.add(period);
      }),
    );
  }

  Widget _dayButton(DateTime day) {
    return _option(
      label: '${attendanceWeekday(day)}\n${day.month}/${day.day}',
      semantic: attendanceDate(day),
      selected: _date == day,
      compact: true,
      onTap: () => setState(() => _date = day),
    );
  }

  Widget _option({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    String? semantic,
    bool compact = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    final text = Text(
      label,
      textAlign: TextAlign.center,
      semanticsLabel: semantic,
      style: TextStyle(
        fontSize: compact ? 12 : 14,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? colors.onPrimary : colors.onSurface,
      ),
    );
    return Padding(
      padding: EdgeInsets.all(compact ? 1.5 : 3),
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          borderRadius: BorderRadius.circular(12),
          color: selected ? colors.primary : colors.surfaceContainer,
          child: InkWell(
            onTap: _busy ? null : onTap,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              alignment: Alignment.center,
              constraints: const BoxConstraints(minHeight: 44),
              padding: EdgeInsets.symmetric(vertical: compact ? 9 : 7),
              child: compact
                  ? FittedBox(fit: BoxFit.scaleDown, child: text)
                  : text,
            ),
          ),
        ),
      ),
    );
  }
}

/// 只提供能明确对应节次的实际课程。自习、停课、非本周和临时时刻不会自动计入。
List<({String name, String slot, Set<int> periods})> periodSuggestions(
  WeekSchedule week,
  int day,
) {
  final result = <({String name, String slot, Set<int> periods})>[];
  for (final row in week.rows) {
    for (final e in week.entriesAt(day, row.key)) {
      if (e.status != CellStatus.on && e.status != CellStatus.add) continue;
      final match = RegExp(r'^(\d{1,2})(?:-(\d{1,2}))?$').firstMatch(e.slot);
      if (match == null) continue;
      final first = int.parse(match[1]!);
      final last = int.parse(match[2] ?? match[1]!);
      if (first < 1 || last > AttendanceEntry.maxPeriod || first > last) {
        continue;
      }
      result.add((
        name: e.short,
        slot: e.slot,
        periods: {for (var i = first; i <= last; i++) i},
      ));
    }
  }
  return result;
}
