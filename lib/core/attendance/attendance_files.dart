import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../models/attendance.dart';
import 'attendance_excel.dart';

/// 系统文件选择器只访问用户选定的文件。取消和保存失败由界面分别处理。
class AttendanceFiles {
  const AttendanceFiles();

  Future<List<String>?> pickRoster() async {
    final file = await FilePicker.pickFile(
      dialogTitle: '导入花名册',
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
    );
    if (file == null) return null;
    if ((await file.length() ?? 0) > maxRosterBytes) {
      throw const FormatException('花名册文件过大，请仅保留姓名列后重试');
    }
    return compute(parseAttendanceRoster, await file.readAsBytes());
  }

  Future<bool> save(AttendanceReport report) async {
    final data = await rootBundle.load(attendanceTemplate);
    final bytes = await compute(_build, (Uint8List.sublistView(data), report));
    final uri = await FilePicker.saveFile(
      dialogTitle: '导出考勤表',
      fileName: report.fileName,
      bytes: bytes,
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      darwinOptions: const DarwinOptions(saveExtensions: ['xlsx']),
      windowsOptions: const WindowsOptions(saveExtensions: ['xlsx']),
      linuxOptions: const LinuxOptions(saveExtensions: ['xlsx']),
    );
    return kIsWeb || uri != null;
  }

  static Uint8List _build((Uint8List, AttendanceReport) input) =>
      exportAttendanceExcel(input.$1, input.$2);
}
