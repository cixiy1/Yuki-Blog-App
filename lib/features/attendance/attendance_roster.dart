import 'package:flutter/material.dart';

import '../../core/attendance/attendance_files.dart';
import '../../models/attendance.dart';
import 'attendance_widgets.dart';

class AttendanceRosterPage extends StatefulWidget {
  const AttendanceRosterPage({
    super.key,
    required this.book,
    required this.files,
    required this.onCommit,
  });
  final AttendanceBook book;
  final AttendanceFiles files;
  final AttendanceCommit onCommit;

  @override
  State<AttendanceRosterPage> createState() => _AttendanceRosterPageState();
}

class _AttendanceRosterPageState extends State<AttendanceRosterPage> {
  late final _controller = TextEditingController(
    text: widget.book.roster.join('\n'),
  );
  bool _busy = false;

  List<String> get _names => _controller.text
      .split('\n')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final names = await widget.files.pickRoster();
      if (!mounted || names == null) return;
      _controller.text = names.join('\n');
      attendanceMessage(context, '已读取 ${names.length} 个姓名，核对后请保存名单');
    } on FormatException catch (e) {
      if (mounted) attendanceMessage(context, e.message);
    } catch (_) {
      if (mounted) attendanceMessage(context, '读取失败，请选择含「姓名」列的 .xlsx 文件');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final names = _names;
    if (!names.every(AttendanceEntry.validName)) {
      attendanceMessage(context, '请每行只填写一个姓名，不含学号');
      return;
    }
    if (names.toSet().length != names.length) {
      attendanceMessage(context, '名单有重复，请为同名同学加上不同的文字标记');
      return;
    }
    if (names.isEmpty && widget.book.roster.isNotEmpty) {
      final confirmed = await confirmRemoval(
        context,
        '清空花名册？',
        '只删除本机的姓名列表，已登记的考勤会保留。',
      );
      if (!mounted || !confirmed) return;
    }
    setState(() => _busy = true);
    try {
      await widget.onCommit(widget.book.withRoster(names));
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        attendanceMessage(context, '名单保存失败，请检查本机存储空间后重试');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('花名册'),
          actions: [
            if (keyboard)
              IconButton(
                tooltip: '收起键盘',
                icon: const Icon(Icons.keyboard_hide_outlined),
                onPressed: () => FocusScope.of(context).unfocus(),
              ),
          ],
        ),
        body: AttendanceBody(
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxHeight < 270;
              return Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: compact ? 4 : 16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!keyboard || !compact) ...[
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _import,
                        icon: const Icon(Icons.file_open_outlined),
                        label: const Text('从 Excel 导入'),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (!compact && !keyboard) ...[
                      Text(
                        '导入 .xlsx 第一张可见表的「姓名」列，或在下方粘贴姓名，每行一人。保存后替换本机名单，已有考勤不受影响。',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.6,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        enabled: !_busy,
                        maxLines: null,
                        minLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          alignLabelWithHint: true,
                          border: OutlineInputBorder(),
                          labelText: '学生姓名',
                          hintText: '每行一个姓名',
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        bottomNavigationBar: AttendanceActions(
          child: FilledButton(
            onPressed: _busy ? null : _save,
            child: Text('保存名单（${_names.length} 人）'),
          ),
        ),
      ),
    );
  }
}
