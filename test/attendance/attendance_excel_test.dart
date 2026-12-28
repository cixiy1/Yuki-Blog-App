import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';
import 'package:yuki_blog_app/core/attendance/attendance_excel.dart';
import 'package:yuki_blog_app/core/timetable_resolver.dart';
import 'package:yuki_blog_app/models/attendance.dart';
import 'package:yuki_blog_app/models/timetable.dart';

void main() {
  final resolver = TimetableResolver(
    TimetableData.fromRawJson(
      File('assets/data/schedule-2615.json').readAsStringSync(),
    ),
  );
  final blank = File(attendanceTemplate).readAsBytesSync();
  const xmlPath = 'xl/worksheets/sheet1.xml';
  final template = ZipDecoder().decodeBytes(blank);
  final source = XmlDocument.parse(
    utf8.decode(template.findFile(xmlPath)!.content),
  );

  // 用户要求整列移除学号，包括表头和空白单元格。空周和续行也要检查。
  void checkColumns(Archive archive, XmlDocument sheet) {
    final strings = XmlDocument.parse(
      utf8.decode(archive.findFile('xl/sharedStrings.xml')!.content),
    ).findAllElements('si', namespace: '*').map((e) => e.innerText).toList();
    final header = sheet.findAllElements('row', namespace: '*').elementAt(2);
    expect(header.childElements.map((c) => strings[int.parse(c.innerText)]), [
      '姓名',
      '院系',
      '班别',
      '日期(周)',
      '节序',
      '旷课(数)',
      '迟到',
      '早退',
      '请假',
      '班主任',
      '备注',
    ]);
    expect(
      sheet
          .findAllElements('c', namespace: '*')
          .map((c) => c.getAttribute('r')),
      everyElement(matches(RegExp(r'^[A-K][1-9]\d*$'))),
    );
    for (final part in archive.where((f) => f.name.endsWith('.xml'))) {
      expect(
        utf8.decode(part.content),
        isNot(contains('学号')),
        reason: part.name,
      );
    }
  }

  test('学校模板严格保留 A 至 K 共 11 列，备注后无学号列', () {
    checkColumns(template, source);
  });

  test('保留校方列宽、模板批注和教程规定的明细格式，无筛选或个人路径', () {
    XmlElement first(XmlNode parent, String tag) =>
        parent.findAllElements(tag, namespace: '*').first;
    expect(first(source, 'dimension').getAttribute('ref'), 'A1:K63');
    expect(
      first(source, 'sheetView').getAttribute('zoomScale') ?? '100',
      '100',
    );
    expect(source.findAllElements('autoFilter', namespace: '*'), isEmpty);
    expect(
      first(source, 'cols').childElements.map((c) => c.getAttribute('width')),
      [
        '9.17592592592593',
        '15.1759259259259',
        '12.3611111111111',
        '38.6296296296296',
        '14.1759259259259',
        '11.3611111111111',
        '9',
      ],
    );
    XmlDocument part(String path) =>
        XmlDocument.parse(utf8.decode(template.findFile(path)!.content));
    final workbook = part('xl/workbook.xml');
    expect(workbook.findAllElements('absPath', namespace: '*'), isEmpty);
    expect(workbook.toXmlString(), isNot(contains('_FilterDatabase')));
    final comments = part('xl/comments1.xml');
    expect(first(comments, 'author').innerText, '模板');
    expect(
      comments
          .findAllElements('comment', namespace: '*')
          .map((c) => c.getAttribute('ref')),
      contains('K3'),
    );
    final styles = part('xl/styles.xml');
    final formats = first(styles, 'cellXfs').childElements.toList();
    final fonts = first(styles, 'fonts').childElements.toList();
    final borders = first(styles, 'borders').childElements.toList();
    final ids = first(source, 'sheetData').childElements
        .skip(3)
        .expand((r) => r.childElements)
        .map((c) => int.parse(c.getAttribute('s')!))
        .toSet();
    for (final id in ids) {
      final style = formats[id];
      final font = fonts[int.parse(style.getAttribute('fontId')!)];
      expect(first(font, 'name').getAttribute('val'), '宋体');
      expect(first(font, 'sz').getAttribute('val'), '14');
      final align = first(style, 'alignment');
      expect(align.getAttribute('horizontal'), 'center');
      expect(align.getAttribute('vertical'), 'center');
      expect(align.getAttribute('wrapText') ?? '0', '0');
      final border = borders[int.parse(style.getAttribute('borderId')!)];
      for (final side in ['left', 'top', 'right', 'bottom']) {
        expect(first(border, side).getAttribute('style'), 'thin');
      }
    }
  });

  XmlDocument export(List<AttendanceEntry> entries) {
    final report = AttendanceReport(
      resolver: resolver,
      week: 18,
      book: AttendanceBook(entries: entries),
    );
    final result = ZipDecoder().decodeBytes(
      exportAttendanceExcel(blank, report),
    );
    for (final original in template.where((f) => f.name != xmlPath)) {
      expect(
        result.findFile(original.name)!.content,
        original.content,
        reason: original.name,
      );
    }
    final sheet = XmlDocument.parse(
      utf8.decode(result.findFile(xmlPath)!.content),
    );
    checkColumns(result, sheet);
    return sheet;
  }

  XmlElement cell(XmlNode sheet, String ref) => sheet
      .findAllElements('c', namespace: '*')
      .singleWhere((e) => e.getAttribute('r') == ref);
  AttendanceEntry record(AttendanceKind kind, String name, List<int> periods) =>
      AttendanceEntry(
        name: name,
        kind: kind,
        periods: periods,
        date: DateTime(2027, 1, 1),
      );

  test('空白模板没有名单，空周只填写周序，保留三处合并区域和 60 行空表', () {
    final sheet = export([]);
    expect(cell(sheet, 'I2').innerText, '周序：第18周');
    expect(
      sheet
          .findAllElements('mergeCell', namespace: '*')
          .map((e) => e.getAttribute('ref')),
      ['A1:K1', 'B2:F2', 'I2:K2'],
    );
    expect(
      sheet
          .findAllElements('sheetView', namespace: '*')
          .single
          .getAttribute('showGridLines'),
      '0',
    );
    expect(sheet.findAllElements('pane', namespace: '*'), isEmpty);
    for (final doc in [source, sheet]) {
      final height = doc
          .findAllElements('sheetFormatPr', namespace: '*')
          .single
          .getAttribute('defaultRowHeight');
      expect(height, '17.5');
      final rows = doc.findAllElements('row', namespace: '*').skip(3);
      expect(rows.length, 60);
      for (final r in rows) {
        expect(r.innerText, isEmpty);
        expect(r.getAttribute('ht') ?? height, '17.5');
        expect(r.childElements.length, 11);
      }
    }
  });

  test('分段、日期文本、各类节数与仅假别备注写入正确列，保留样式且不写学号', () {
    final sheet = export([
      record(AttendanceKind.sick, '甲&同学', [1, 2, 3, 4, 7, 8]),
      record(AttendanceKind.personal, '乙同学', [3]),
      record(AttendanceKind.official, '丙同学', [5, 6]),
      record(AttendanceKind.absent, '丁同学', [1, 2, 3]),
      record(AttendanceKind.late, '戊同学', [1]),
      record(AttendanceKind.early, '己同学', [4]),
    ]);
    expect(cell(sheet, 'A4').innerText, '甲&同学');
    expect(cell(sheet, 'B4').innerText, '人工智能学院');
    expect(cell(sheet, 'C4').innerText, '软件2615');
    expect(cell(sheet, 'D4').innerText, '01.01（周五）');
    expect(cell(sheet, 'E4').innerText, '1-4');
    expect(cell(sheet, 'E4').getAttribute('t'), 'inlineStr');
    expect(cell(sheet, 'E5').innerText, '7、8');
    expect(cell(sheet, 'J4').innerText, '丁灿');
    for (final (i, expected) in [
      'I4',
      'I2',
      'I1',
      'I2',
      'F3',
      'G1',
      'H1',
    ].indexed) {
      final row = 4 + i;
      for (final col in ['F', 'G', 'H', 'I']) {
        final target = cell(sheet, '$col$row');
        expect(target.innerText, col == expected[0] ? expected[1] : '');
        if (col == expected[0]) expect(target.getAttribute('t'), 'n');
      }
      expect(
        cell(sheet, 'K$row').innerText,
        ['病假', '病假', '事假', '公假', '', '', ''][i],
      );
      expect(
        cell(sheet, 'E$row').getAttribute('s'),
        cell(source, 'E$row').getAttribute('s'),
      );
    }
    expect(
      sheet
          .findAllElements('c', namespace: '*')
          .where((c) => c.getAttribute('r')!.startsWith('L')),
      isEmpty,
    );
    expect(sheet.findAllElements('f', namespace: '*'), isEmpty);
  });

  test('跨年连续日期和不相邻日期写入 D 列，节数按实际日期累计', () {
    final sheet = export([
      for (final day in [28, 30, 31, 32, 34])
        AttendanceEntry(
          name: '甲同学',
          date: DateTime(2026, 12, day),
          kind: AttendanceKind.personal,
          periods: [1, 2, 3],
        ),
    ]);
    expect(cell(sheet, 'D4').innerText, '12.28（周一）');
    expect(cell(sheet, 'D5').innerText, '12.30-01.01（周三至周五）');
    expect(cell(sheet, 'I5').innerText, '9');
    expect(cell(sheet, 'K5').innerText, '事假');
    expect(cell(sheet, 'D6').innerText, '01.03（周日）');
    final separate = export([
      for (final day in [28, 30])
        AttendanceEntry(
          name: '甲同学',
          date: DateTime(2026, 12, day),
          kind: AttendanceKind.absent,
          periods: [1, 2, 3],
        ),
    ]);
    expect(cell(separate, 'D4').innerText, '12.28（周一），12.30（周三）');
    expect(cell(separate, 'F4').innerText, '6');
    expect(cell(separate, 'K4').innerText, isEmpty);
  });

  test('超出 60 行的明细复制空白行格式并正确续写地址和数值', () {
    final sheet = export([
      for (var i = 0; i < 62; i++)
        record(AttendanceKind.sick, '同学${String.fromCharCode(0x4e00 + i)}', [
          2,
          3,
        ]),
    ]);
    expect(sheet.findAllElements('row', namespace: '*').length, 65);
    expect(
      sheet
          .findAllElements('dimension', namespace: '*')
          .single
          .getAttribute('ref'),
      'A1:K65',
    );
    expect(
      cell(sheet, 'A65').innerText,
      '同学${String.fromCharCode(0x4e00 + 61)}',
    );
    expect(
      cell(sheet, 'E65').getAttribute('s'),
      cell(source, 'E63').getAttribute('s'),
    );
    expect(cell(sheet, 'I65').innerText, '2');
    expect(cell(sheet, 'K65').innerText, '病假');
  });

  // 小型内存夹具只覆盖读取路径，不随测试提交真实姓名或原始花名册。
  List<String> roster(String rows) {
    final a = Archive()
      ..add(
        ArchiveFile.string(
          xmlPath,
          '<worksheet><sheetData>$rows</sheetData></worksheet>',
        ),
      )
      ..add(
        ArchiveFile.string(
          'xl/sharedStrings.xml',
          '<sst><si><t>姓 名</t></si><si><t>测试甲</t></si></sst>',
        ),
      );
    return parseAttendanceRoster(ZipEncoder().encodeBytes(a));
  }

  const header = '<row><c r="B1" t="s"><v>0</v></c></row>';
  const row =
      '<row><c r="A2"><v>1234</v></c><c r="B2" t="s"><v>1</v></c><c r="C2" t="str"><v>无关信息</v></c></row>';
  test('只导入姓名，兼容共享字符串、行内文本、带空格的表头', () {
    expect(
      roster(
        '$header$row<row><c r="B3" t="inlineStr"><is><t>测试乙</t></is></c></row>',
      ),
      ['测试甲', '测试乙'],
    );
  });
  test('按工作簿顺序选第一张可见表，忽略隐藏表及其他列', () {
    final archive = Archive()
      ..add(
        ArchiveFile.string(
          'xl/workbook.xml',
          '<workbook xmlns:r="urn:relationships"><sheets>'
              '<sheet name="封面" state="hidden" r:id="r1"/>'
              '<sheet name="名单" r:id="r8"/>'
              '<sheet name="备份" r:id="r2"/>'
              '</sheets></workbook>',
        ),
      )
      ..add(
        ArchiveFile.string(
          'xl/_rels/workbook.xml.rels',
          '<Relationships>'
              '<Relationship Id="r1" Target="worksheets/sheet1.xml"/>'
              '<Relationship Id="r2" Target="worksheets/sheet2.xml"/>'
              '<Relationship Id="r8" Target="/xl/worksheets/sheet8.xml"/>'
              '</Relationships>',
        ),
      )
      ..add(ArchiveFile.string(xmlPath, '<worksheet/>'))
      ..add(
        ArchiveFile.string(
          'xl/worksheets/sheet8.xml',
          '<worksheet><sheetData>'
              '<row><c r="AA6" t="inlineStr"><is><t>学生姓名</t></is></c></row>'
              '<row><c r="Z7"><v>123456</v></c>'
              '<c r="AA7" t="inlineStr"><is><r><t>测试</t></r><r><t>乙</t></r></is></c></row>'
              '</sheetData></worksheet>',
        ),
      );
    expect(parseAttendanceRoster(ZipEncoder().encodeBytes(archive)), ['测试乙']);
  });

  test('无表头、空名单、重复姓名、数字和公式都阻止覆盖名单', () {
    for (final invalid in [
      row,
      header,
      '$header$row$row',
      '$header$row<row><c r="B3"><v>123456</v></c></row>',
      '$header$row<row><c r="B3" t="str"><f>A3</f><v>另一人</v></c></row>',
    ]) {
      expect(() => roster(invalid), throwsFormatException);
    }
  });
}
