import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yuki_blog_app/core/attendance/attendance_files.dart';
import 'package:yuki_blog_app/core/timetable_resolver.dart';
import 'package:yuki_blog_app/models/attendance.dart';
import 'package:yuki_blog_app/models/timetable.dart';

/// 只替代系统选择对话框，模板从实际资源包读取，Excel 在独立 isolate 生成。
class _Picker extends FilePickerPlatform {
  _File? file;
  bool cancel = false;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    expect(
      mimeType,
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
    expect(darwinOptions.saveExtensions, ['xlsx']);
    if (cancel) return null;
    file = _File(fileName, bytes);
    return file!.uri;
  }

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    expect(type, FileType.custom);
    expect(allowedExtensions, ['xlsx']);
    return cancel ? null : file;
  }
}

final class _File extends PlatformFile {
  _File(this.name, this.bytes);
  final Uint8List bytes;
  @override
  final String name;
  @override
  Uri get uri => Uri.file('/test/$name');
  @override
  Never get xFile => throw UnsupportedError('unused');
  @override
  int lengthSync() => bytes.length;
  @override
  Future<int> length() async => lengthSync();
  @override
  Future<Uint8List> readAsBytes() async => bytes;
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('系统文件选择器收到正确的文件名和可读工作簿，取消时不报告成功', () async {
    final original = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = original);
    final picker = _Picker();
    FilePickerPlatform.instance = picker;
    final schedule = TimetableData.fromRawJson(
      File('assets/data/schedule-2615.json').readAsStringSync(),
    );
    final report = AttendanceReport(
      resolver: TimetableResolver(schedule),
      week: 17,
      book: AttendanceBook(
        roster: ['未登记同学'],
        entries: [
          AttendanceEntry(
            name: '测试甲',
            date: DateTime(2026, 12, 21),
            kind: AttendanceKind.personal,
            periods: [1, 2],
          ),
          AttendanceEntry(
            name: '测试乙',
            date: DateTime(2026, 12, 22),
            kind: AttendanceKind.late,
            periods: [3],
          ),
        ],
      ),
    );
    const files = AttendanceFiles();
    expect(await files.save(report), isTrue);
    expect(picker.file!.name, '软件2615班第17周考勤表.xlsx');
    expect(await files.pickRoster(), ['测试甲', '测试乙']);
    picker.cancel = true;
    expect(await files.save(report), isFalse);
    expect(await files.pickRoster(), isNull);
  });
}
