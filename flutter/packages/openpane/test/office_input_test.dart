import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:openpane/openpane.dart';
import 'package:openpane/src/preview_package.dart';
import 'package:openpane/src/word_layout.dart';
import 'package:xml/xml.dart';

void main() {
  const samples = '../../../samples';
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('openpane-test-');
  });
  tearDown(() async {
    await temp.delete(recursive: true);
  });

  Future<Archive> stage(String name) async {
    final source = File('$samples/$name');
    final before = await source.readAsBytes();
    final preview = await OfficeInput.imported(XFile(source.path)).stage(temp);
    expect(await source.readAsBytes(), before);
    return ZipDecoder().decodeBytes(await preview.readAsBytes(), verify: true);
  }

  XmlDocument part(Archive zip, String name) =>
      XmlDocument.parse(utf8.decode(zip.findFile(name)!.content));

  test(
    'stages the cached dashboard map and retains its original anchor and cells',
    () async {
      final zip = await stage('Microsoft-Sales-Dashboard.xlsx');
      final drawing = part(zip, 'xl/drawings/drawing6.xml');
      final first = drawing.rootElement.childElements.first;
      expect(
        first.getElement('xdr:from')!.getElement('xdr:row')!.innerText,
        '1',
      );
      expect(
        first.getElement('xdr:to')!.getElement('xdr:row')!.innerText,
        '15',
      );
      final image = first.findAllElements('a:blip').single;
      final rels = part(zip, 'xl/drawings/_rels/drawing6.xml.rels');
      final rel = rels.rootElement.childElements.singleWhere(
        (r) => r.getAttribute('Id') == image.getAttribute('r:embed'),
      );
      expect(rel.getAttribute('Type'), endsWith('/image'));
      final png = zip.findFile(
        "xl/${rel.getAttribute('Target')!.substring(3)}",
      )!;
      final map = img.decodePng(png.content)!;
      // The cached state shapes and cells, not just the title, must be present.
      final area = img.copyCrop(
        map,
        x: 20,
        y: 60,
        width: map.width - 40,
        height: map.height - 140,
      );
      expect(area.where((p) => p.b > p.r + 45).length, greaterThan(20000));
      expect(
        area.where((p) => p.r < 60 && p.b > 150).length,
        greaterThan(1000),
      );
      final original = ZipDecoder().decodeBytes(
        File('$samples/Microsoft-Sales-Dashboard.xlsx').readAsBytesSync(),
      );
      for (final file in original.where(
        (f) =>
            f.name.startsWith('xl/worksheets/') ||
            f.name.startsWith('xl/charts/'),
      )) {
        expect(zip.findFile(file.name)!.content, file.content);
      }
    },
  );

  test('does not draw partial totals when a sales value is missing', () {
    final original = ZipDecoder().decodeBytes(
      File('$samples/Microsoft-Sales-Dashboard.xlsx').readAsBytesSync(),
    );
    const name = 'xl/worksheets/sheet1.xml';
    final sheet = part(original, name);
    sheet
        .findAllElements('c')
        .singleWhere((e) => e.getAttribute('r') == 'O2')
        .remove();
    original.add(ArchiveFile.bytes(name, utf8.encode(sheet.toXmlString())));
    expect(
      previewPackage(ZipEncoder().encodeBytes(original), OfficeFormat.workbook),
      isNull,
    );
  });

  test('missing cached geography does not replace a chart', () {
    final original = ZipDecoder().decodeBytes(
      File('$samples/Microsoft-Sales-Dashboard.xlsx').readAsBytesSync(),
    );
    const name = 'xl/charts/chartEx1.xml';
    final chart = part(original, name);
    chart.findAllElements('cx:geoCache').single.remove();
    original.add(ArchiveFile.bytes(name, utf8.encode(chart.toXmlString())));
    expect(
      previewPackage(ZipEncoder().encodeBytes(original), OfficeFormat.workbook),
      isNull,
    );
  });

  test(
    'keeps the annual report text, row heights, anchors and hard breaks',
    () async {
      final zip = await stage('Insolvency-Annual-Report.docx');
      final original = ZipDecoder().decodeBytes(
        File('$samples/Insolvency-Annual-Report.docx').readAsBytesSync(),
      );
      final before = part(original, 'word/document.xml');
      final after = part(zip, 'word/document.xml');
      for (final tag in ['w:t', 'w:trHeight', 'w:br', 'wp:positionV']) {
        expect(
          after.findAllElements(tag).map((e) => e.toXmlString()),
          before.findAllElements(tag).map((e) => e.toXmlString()),
        );
      }
      expect(
        after.findAllElements('w:pageBreakBefore').length,
        greaterThan(before.findAllElements('w:pageBreakBefore').length),
      );
      final last = after
          .findAllElements('w:body')
          .single
          .findElements('w:p')
          .last;
      expect(
        last.findAllElements('w:spacing').single.getAttribute('w:line'),
        '1',
      );
    },
  );

  test('only a hidden empty final paragraph loses its line height', () {
    final doc = XmlDocument.parse(
      '''<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:tbl><w:tr>
      <w:tc><w:tcPr><w:hideMark/></w:tcPr><w:p/><w:p/></w:tc>
      <w:tc><w:tcPr><w:hideMark w:val="0"/></w:tcPr><w:p/></w:tc>
      <w:tc><w:tcPr><w:hideMark/></w:tcPr><w:p><w:r><w:t>keep</w:t></w:r></w:p></w:tc>
      <w:tc><w:tcPr><w:hideMark/></w:tcPr><w:p><w:r><w:br w:type="page"/></w:r></w:p></w:tc>
    </w:tr></w:tbl><w:p/></w:body></w:document>''',
    );
    expect(normalizeWordLayout(doc), isTrue);
    final marks = doc
        .findAllElements('w:p')
        .map((p) => p.findAllElements('w:spacing').length);
    expect(marks, [0, 1, 0, 0, 0, 0]);
  });
}
