import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../../models/attendance.dart';

const attendanceTemplate = 'assets/data/attendance-template.xlsx';
const maxRosterBytes = 4 * 1024 * 1024;
const _sheetPath = 'xl/worksheets/sheet1.xml';

/// 仅处理内置空白表的周序和明细，保留学校表头、批注、列宽、行高、边框和合并区域。
Uint8List exportAttendanceExcel(Uint8List template, AttendanceReport report) {
  final archive = ZipDecoder().decodeBytes(template);
  final doc = XmlDocument.parse(
    utf8.decode(archive.findFile(_sheetPath)!.content),
  );
  final sheet = doc.findAllElements('sheetData', namespace: '*').single;
  final rows = sheet.findElements('row', namespace: '*').toList();
  final weekCell = rows[1].childElements.singleWhere(
    (c) => c.getAttribute('r') == 'I2',
  );
  _writeValue(weekCell, '周序：第${report.week}周');

  // 原表预留 60 行。超出时复制最后一行的样式，不丢弃记录。
  final blank = rows.last.copy();
  final lastRow = report.rows.length + 3;
  if (lastRow > rows.length) {
    doc
        .findAllElements('dimension', namespace: '*')
        .firstOrNull
        ?.setAttribute('ref', 'A1:K$lastRow');
  }
  for (final (index, record) in report.rows.indexed) {
    final rowNumber = index + 4;
    final XmlElement row;
    if (rowNumber <= rows.length) {
      row = rows[rowNumber - 1];
    } else {
      row = blank.copy()..setAttribute('r', '$rowNumber');
      sheet.children.add(row);
    }
    final entry = record.entry;
    final values = <Object?>[
      entry.name,
      AttendanceReport.college,
      report.className,
      record.dateLabel,
      record.range.label,
      for (final column in AttendanceColumn.values)
        entry.kind.column == column ? record.count : null,
      AttendanceReport.teacher,
      if (entry.kind.column == AttendanceColumn.leave)
        entry.kind.label
      else
        null,
    ];
    for (final (column, cell) in row.childElements.indexed) {
      cell.setAttribute('r', '${String.fromCharCode(65 + column)}$rowNumber');
      _writeValue(cell, values[column]);
    }
  }
  // 浏览器无需为几行数据同步压缩整份工作表。其他原始组件保留原压缩方式。
  archive.add(
    ArchiveFile.string(_sheetPath, doc.toXmlString())
      ..compression = CompressionType.none,
  );
  return ZipEncoder().encodeBytes(archive);
}

/// 节序与日期一律是文本，避免 Excel 将 1-4 识别成日期。
void _writeValue(XmlElement cell, Object? value) {
  cell.children.clear();
  if (value == null) {
    cell.removeAttribute('t');
    return;
  }
  XmlElement element(String tag, XmlNode child) =>
      XmlElement(XmlName(tag, cell.name.prefix), [], [child]);
  final text = XmlText(value.toString());
  cell.setAttribute('t', value is int ? 'n' : 'inlineStr');
  cell.children.add(
    value is int ? element('v', text) : element('is', element('t', text)),
  );
}

// Excel 调整工作表顺序后，首张可见表的文件名未必是 sheet1.xml。
ArchiveFile? _firstWorksheet(
  Archive archive,
  XmlDocument Function(ArchiveFile) read,
) {
  final book = archive.findFile('xl/workbook.xml');
  final rels = archive.findFile('xl/_rels/workbook.xml.rels');
  if (book == null && rels == null) return archive.findFile(_sheetPath);
  if (book == null || rels == null) return null;
  final first = read(book)
      .findAllElements('sheet', namespace: '*')
      .where((s) => (s.getAttribute('state') ?? 'visible') == 'visible')
      .firstOrNull;
  final id = first?.attributes
      .where((a) => a.name.local == 'id')
      .firstOrNull
      ?.value;
  if (id == null) return null;
  final relation = read(rels)
      .findAllElements('Relationship', namespace: '*')
      .where((r) => r.getAttribute('Id') == id)
      .firstOrNull;
  final target = relation?.getAttribute('Target');
  if (target == null || relation?.getAttribute('TargetMode') == 'External') {
    return null;
  }
  final uri = Uri(path: '/xl/workbook.xml').resolve(target);
  if (uri.hasScheme ||
      uri.hasAuthority ||
      !uri.path.startsWith('/xl/worksheets/')) {
    return null;
  }
  return archive.findFile(uri.path.substring(1));
}

/// 只提取姓名列的文本，不保留学号、其他列、公式或导入文件。
List<String> parseAttendanceRoster(Uint8List bytes) {
  if (bytes.length > maxRosterBytes) {
    throw const FormatException('花名册文件过大，请仅保留姓名列后重试');
  }
  final archive = ZipDecoder().decodeBytes(bytes);
  XmlDocument read(ArchiveFile file) {
    if (file.size > maxRosterBytes) {
      throw const FormatException('花名册内容过多，请仅保留姓名列后重试');
    }
    try {
      return XmlDocument.parse(utf8.decode(file.content));
    } on FormatException {
      throw const FormatException('工作簿格式损坏，请另存为 .xlsx 文件后重试');
    }
  }

  final sheet = _firstWorksheet(archive, read);
  if (sheet == null) throw const FormatException('找不到工作表，请选择 .xlsx 花名册');
  final shared = archive.findFile('xl/sharedStrings.xml');
  String richText(XmlElement element) => element
      .findAllElements('t', namespace: '*')
      .map((node) => node.innerText)
      .join();
  final strings = shared == null
      ? const <String>[]
      : read(shared)
            .findAllElements('si', namespace: '*')
            .map(richText)
            .toList();

  String text(XmlElement cell) {
    final type = cell.getAttribute('t');
    if (type == 'inlineStr') return richText(cell);
    final value = cell.getElement('v', namespace: '*')?.innerText ?? '';
    if (type == 's') {
      final index = int.tryParse(value);
      if (index == null || index < 0 || index >= strings.length) {
        throw const FormatException('工作簿的文本引用无效，请另存为 .xlsx 文件后重试');
      }
      return strings[index];
    }
    return type == 'str' ? value : '';
  }

  final columnPattern = RegExp(r'^[A-Z]+');
  String? column;
  final names = <String>{};
  for (final cell in read(sheet).findAllElements('c', namespace: '*')) {
    final col = columnPattern.stringMatch(cell.getAttribute('r') ?? '');
    if (col == null || (column != null && col != column)) continue;
    if (cell.getElement('f', namespace: '*') != null) {
      if (column != null) throw const FormatException('姓名列包含公式，请粘贴为纯文本后导入');
      continue;
    }
    final name = text(cell).trim();
    if (const {'姓名', '学生姓名'}.contains(name.replaceAll(RegExp(r'\s+'), ''))) {
      column = col;
      continue;
    }
    if (column == null) continue;
    if (name.isEmpty) {
      if (cell.innerText.trim().isNotEmpty && cell.getAttribute('t') != 's') {
        throw const FormatException('姓名列有非文本值，请核对后导入');
      }
      continue;
    }
    if (!AttendanceEntry.validName(name)) {
      throw const FormatException('姓名列含无效内容，请检查后重试');
    }
    if (!names.add(name)) {
      throw const FormatException('花名册有重名，请先为同名同学标注不同的姓名');
    }
  }
  if (column == null) throw const FormatException('第一张工作表中未找到「姓名」列');
  if (names.isEmpty) throw const FormatException('姓名列为空');
  return names.toList();
}
