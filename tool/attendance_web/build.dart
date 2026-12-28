import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as image;
import 'package:yuki_blog_app/core/attendance/attendance_excel.dart';
import 'package:yuki_blog_app/core/timetable_resolver.dart';
import 'package:yuki_blog_app/models/attendance.dart';
import 'package:yuki_blog_app/models/timetable.dart';

const _offlineFiles = {
  'index.html',
  'style.css',
  'app.js',
  'excel-worker.js',
  'manifest.webmanifest',
  'icon-180.png',
  'icon-512.png',
  'calendar.json',
  'attendance-template.xlsx',
  'engine.js',
};

/// 用法见 README。发布目录由白名单重建，不复制 Flutter 的账号、通知和本地文件。
Future<void> main(List<String> args) async {
  const src = 'tool/attendance_web';
  final out = Directory('build/attendance-web');
  final timetable = TimetableData.fromRawJson(
    File(args.isEmpty ? 'assets/data/schedule-2615.json' : args.single)
        .readAsStringSync(),
  );
  final resolver = TimetableResolver(timetable);
  final m = timetable.meta;
  if (m.className != '软件2615' ||
      m.totalWeeks < 1 ||
      m.totalWeeks > 54 ||
      m.week1Monday.weekday != DateTime.monday) {
    throw const FormatException('请核对班别、周序和开学日期');
  }

  // 每天只输出有效课程的短名称和对应节次，不拷贝课表里的教师、教室和通知。
  final suggestions = <String, List<Map<String, dynamic>>>{};
  final slot = RegExp(r'^(\d{1,2})(?:-(\d{1,2}))?$');
  for (int w = 1; w <= m.totalWeeks; w++) {
    final week = resolver.resolve(w);
    for (final row in week.rows) {
      for (final day in week.days) {
        for (final e in week.entriesAt(day, row.key)) {
          if (e.status != CellStatus.on && e.status != CellStatus.add) continue;
          final match = slot.firstMatch(e.slot);
          if (match == null || e.selfStudy) continue;
          final first = int.parse(match[1]!);
          final last = int.parse(match[2] ?? match[1]!);
          if (first < 1 || last > AttendanceEntry.maxPeriod || first > last) {
            continue;
          }
          final date = attendanceDay(
            resolver.mondayOf(w),
            day - 1,
          ).toIso8601String().split('T').first;
          (suggestions[date] ??= []).add({
            'label': '${e.short} ${e.slot}节',
            'periods': [for (var i = first; i <= last; i++) i],
          });
        }
      }
    }
  }
  final metadata = {
    'className': m.className,
    'week1Monday': m.week1Monday.toIso8601String().split('T').first,
    'totalWeeks': m.totalWeeks,
    'updated': m.updated,
  };
  final version = RegExp(
    r'^version:\s*(\S+)',
    multiLine: true,
  ).firstMatch(File('pubspec.yaml').readAsStringSync())![1]!;
  final release = '$version-${DateTime.now().millisecondsSinceEpoch}';
  const allowed = {
    ..._offlineFiles,
    'update.html',
    'update.js',
    'sw.js',
    '_headers',
  };
  out.createSync(recursive: true);
  void verifyFiles() {
    for (final item in out.listSync(followLinks: false)) {
      if (item is! File || !allowed.contains(item.uri.pathSegments.last)) {
        throw StateError('输出目录含预期外文件，请另存后重试：${item.path}');
      }
    }
  }

  verifyFiles();
  // 编译器会写出包含本机路径的依赖清单。编译失败或中途退出也不能把它留在站点。
  final scratch = await Directory.systemTemp.createTemp('attendance-web-');
  try {
    await _compile(src, scratch);
    _writeSite(src, scratch, release, version, metadata, suggestions);
    verifyFiles();
    for (final name in allowed) {
      File('${scratch.path}/$name').copySync('${out.path}/$name');
    }
  } finally {
    await scratch.delete(recursive: true);
  }
  verifyFiles();
  stdout.writeln(
    '已生成 $version，${m.totalWeeks} 周，课表 ${m.updated}。发布目录 ${out.path}',
  );
}

void _writeSite(
  String src,
  Directory scratch,
  String release,
  String version,
  Map<String, Object> metadata,
  Map<String, List<Map<String, dynamic>>> suggestions,
) {
  final dest = scratch.path;
  String integrity(String name) {
    final bytes = File('$dest/$name').readAsBytesSync();
    return 'sha256-${base64Encode(sha256.convert(bytes).bytes)}';
  }

  File(attendanceTemplate).copySync('$dest/attendance-template.xlsx');
  final templateHash = integrity('attendance-template.xlsx');
  for (final f in [
    'index.html',
    'style.css',
    'app.js',
    'excel-worker.js',
    'update.html',
    'update.js',
    'manifest.webmanifest',
    '_headers',
  ]) {
    final s = File('$src/static/$f')
        .readAsStringSync()
        .replaceAll('__TEMPLATE_HASH__', templateHash);
    File('$dest/$f').writeAsStringSync(s);
  }
  File('$dest/calendar.json').writeAsStringSync(
    jsonEncode({
      'version': version,
      'meta': metadata,
      'suggestions': suggestions,
    }),
  );
  _icon(dest);
  // 上线切换时各资源可能短暂属于不同版本。仅允许同一批构建通过离线安装。
  final manifest = {
    for (final name in _offlineFiles)
      (name == 'index.html' ? './' : name): integrity(name),
  };
  final worker = File('$src/static/sw.js')
      .readAsStringSync()
      .replaceAll('__CACHE_ID__', release)
      .replaceAll('__ASSET_HASHES__', jsonEncode(manifest));
  File('$dest/sw.js').writeAsStringSync(worker);
}

Future<void> _compile(String src, Directory scratch) async {
  final result = await Process.start(Platform.resolvedExecutable, [
    'compile',
    'js',
    '-O2',
    '--no-source-maps',
    '$src/bridge.dart',
    '-o',
    '${scratch.path}/engine.js',
  ], mode: ProcessStartMode.inheritStdio);
  if (await result.exitCode != 0) throw StateError('编译失败');
}

void _icon(String dest) {
  final blue = image.ColorRgb8(39, 78, 162);
  final white = image.ColorRgb8(255, 255, 255);
  final pale = image.ColorRgb8(176, 207, 255);
  final canvas = image.Image(width: 512, height: 512);
  image.fill(canvas, color: blue);
  void box(int x1, int y1, int x2, int y2, int radius, image.Color c) =>
      image.fillRect(
        canvas,
        x1: x1,
        y1: y1,
        x2: x2,
        y2: y2,
        radius: radius,
        color: c,
      );
  box(82, 110, 430, 414, 56, white);
  box(82, 110, 430, 191, 42, pale);
  box(82, 156, 430, 191, 0, pale);
  for (final x in [157, 319]) {
    box(x, 73, x + 36, 149, 18, white);
  }
  for (final (x1, y1, x2, y2) in [(173, 287, 231, 343), (231, 343, 345, 234)]) {
    image.drawLine(
      canvas,
      x1: x1,
      y1: y1,
      x2: x2,
      y2: y2,
      thickness: 35,
      color: blue,
    );
  }
  for (final (x, y) in [(173, 287), (231, 343), (345, 234)]) {
    image.fillCircle(canvas, x: x, y: y, radius: 17, color: blue);
  }
  for (final width in [180, 512]) {
    final icon = width == 512
        ? canvas
        : image.copyResize(
            canvas,
            width: width,
            interpolation: image.Interpolation.average,
          );
    File('$dest/icon-$width.png').writeAsBytesSync(image.encodePng(icon));
  }
}
