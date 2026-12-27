import 'dart:convert';

import '../../models/attendance.dart';
import '../api/json_store.dart';

/// 单独落盘，不进入 Mock 数据库，不随演示数据重置或上传。
class AttendanceStore {
  AttendanceStore(String className, {JsonStore? storage})
    : _storage = storage ?? createJsonStore(strictRead: true),
      _key = 'attendance_v1_${base64Url.encode(utf8.encode(className))}';

  final JsonStore _storage;
  final String _key;

  Future<AttendanceBook> read() async {
    final json = await _storage.read(_key);
    return json == null ? AttendanceBook() : AttendanceBook.fromJson(json);
  }

  Future<void> write(AttendanceBook book) =>
      _storage.write(_key, book.toJson());
}
