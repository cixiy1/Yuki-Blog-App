import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/attendance/attendance_files.dart';
import '../../models/attendance.dart';
import 'attendance_widgets.dart';

class AttendancePreview extends StatefulWidget {
  const AttendancePreview({
    super.key,
    required this.report,
    required this.files,
  });
  final AttendanceReport report;
  final AttendanceFiles files;

  @override
  State<AttendancePreview> createState() => _AttendancePreviewState();
}

class _AttendancePreviewState extends State<AttendancePreview> {
  bool _exporting = false;

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final saved = await widget.files.save(widget.report);
      if (mounted && saved) {
        attendanceMessage(context, kIsWeb ? '已开始下载考勤表' : '考勤表已保存至所选位置');
      }
    } catch (_) {
      if (mounted) attendanceMessage(context, '导出失败，请检查保存位置和可用空间后重试');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return PopScope(
      canPop: !_exporting,
      child: Scaffold(
        appBar: AppBar(title: const Text('导出预览')),
        body: AttendanceBody(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                report.fileName,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${AttendanceReport.college}　班主任 ${AttendanceReport.teacher}',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 18),
              Text(
                '共 ${report.studentCount} 人，${report.rows.length} 行，${report.count()} 节',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: scheme.primary,
                ),
              ),
              const SizedBox(height: 10),
              Material(
                color: theme.brightness == Brightness.light
                    ? scheme.surfaceContainerLowest
                    : scheme.surfaceContainer,
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.circular(14),
                child: Table(
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  columnWidths: const {
                    0: FlexColumnWidth(1.2),
                    1: FlexColumnWidth(1.25),
                    2: FlexColumnWidth(1.1),
                    3: FlexColumnWidth(1),
                    4: FlexColumnWidth(.85),
                  },
                  border: TableBorder(
                    horizontalInside: BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: .5),
                    ),
                  ),
                  children: [
                    TableRow(
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                      ),
                      children: [
                        for (final label in ['姓名', '日期', '节序', '类型', '节数'])
                          _cell(label, heading: true),
                      ],
                    ),
                    for (final row in report.rows)
                      TableRow(
                        children: [
                          _cell(row.entry.name),
                          _cell(
                            '${attendanceDate(row.entry.date).substring(0, 5)}\n${attendanceWeekday(row.entry.date)}',
                          ),
                          _cell(row.range.label),
                          _cell(row.entry.kind.label),
                          _cell('${row.range.length}'),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                report.rows.isEmpty
                    ? '本周没有登记。导出文件只含学校表头、周序和空白明细。'
                    : '请假备注只填假别，其他备注留空。表格到「备注」列为止。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: AttendanceActions(
          child: FilledButton.icon(
            onPressed: _exporting ? null : _export,
            icon: _exporting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.file_download_outlined),
            label: Text(_exporting ? '正在导出…' : '导出 Excel'),
          ),
        ),
      ),
    );
  }

  Widget _cell(String text, {bool heading = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 13,
        fontWeight: heading ? FontWeight.w600 : FontWeight.w400,
      ),
    ),
  );
}
