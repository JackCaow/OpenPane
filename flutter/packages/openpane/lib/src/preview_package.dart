import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'office_engine.dart';
import 'region_map.dart';
import 'word_layout.dart';

/// Called in the import isolate, after package validation. The source file is
/// never written. If an optional conversion fails, keep the native preview.
Uint8List? previewPackage(Uint8List input, OfficeFormat format) {
  try {
    final zip = ZipDecoder().decodeBytes(input);
    if (format == OfficeFormat.word) {
      const part = 'word/document.xml';
      final file = zip.findFile(part);
      if (file == null || file.size > 12 * 1024 * 1024) return null;
      final xml = utf8.decode(file.content);
      if (!xml.contains('w:hideMark') && !xml.contains('wp:anchor')) {
        return null;
      }
      final document = XmlDocument.parse(xml);
      if (!normalizeWordLayout(document)) return null;
      _write(zip, part, document);
    } else if (format != OfficeFormat.workbook || !_replaceMaps(zip)) {
      return null;
    }
    return ZipEncoder().encodeBytes(zip, level: 1);
  } on ArgumentError {
    // Some codecs report malformed optional data as an argument error.
    return null;
  } on Exception {
    return null;
  }
}

void _write(Archive zip, String name, XmlDocument document) {
  zip.add(ArchiveFile.bytes(name, utf8.encode(document.toXmlString())));
}

const _relationships =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _chartEx = 'http://schemas.microsoft.com/office/drawing/2014/chartex';

// Retain the original two-cell anchor and the rest of the sheet drawing.
// Only replace a ChartEx region map with a complete offline preview.
bool _replaceMaps(Archive zip) {
  final targets = zip.files
      .where(
        (file) => RegExp(r'^xl/drawings/drawing\d+\.xml$').hasMatch(file.name),
      )
      .toList();
  var count = 0;
  for (final file in targets) {
    final base = file.name.split('/').last;
    final rel = zip.findFile('xl/drawings/_rels/$base.rels');
    if (rel == null || rel.size > 1048576 || file.size > 4194304) continue;
    final rels = XmlDocument.parse(utf8.decode(rel.content));
    final drawing = XmlDocument.parse(utf8.decode(file.content));
    var modified = false;
    for (final link in rels.rootElement.childElements) {
      final target = link.getAttribute('Target') ?? '';
      final rid = link.getAttribute('Id');
      if (rid == null ||
          link.getAttribute('TargetMode') == 'External' ||
          !RegExp(r'^\.\./charts/chartEx\d+\.xml$').hasMatch(target)) {
        continue;
      }
      final chart = zip.findFile('xl/${target.substring(3)}');
      if (chart == null || chart.size > 4194304 || count >= 8) continue;
      final matches = drawing.descendantElements
          .where(
            (node) =>
                node.localName == 'chart' &&
                node.namespaceUri == _chartEx &&
                node.getAttribute('r:id') == rid,
          )
          .toList();
      if (matches.length != 1) continue;
      final anchor = matches.single.ancestors
          .whereType<XmlElement>()
          .where((e) => e.localName == 'twoCellAnchor')
          .firstOrNull;
      if (anchor == null) continue;
      final shape = anchor.childElements
          .where(
            (e) =>
                e.localName == 'AlternateContent' ||
                e.localName == 'graphicFrame',
          )
          .firstOrNull;
      if (shape == null) continue;
      final png = renderRegionMap(
        zip,
        XmlDocument.parse(utf8.decode(chart.content)).rootElement,
      );
      if (png == null) continue;
      final name = 'openpane-map-$count.png';
      if (zip.findFile('xl/media/$name') != null) return false;
      final id =
          shape.descendantElements
              .where((e) => e.localName == 'cNvPr')
              .firstOrNull
              ?.getAttribute('id') ??
          '0';
      final pic = XmlDocument.parse(
        '''<xdr:pic xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing"
        xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="$_relationships">
        <xdr:nvPicPr><xdr:cNvPr id="0" name="Region map"/><xdr:cNvPicPr/></xdr:nvPicPr>
        <xdr:blipFill><a:blip/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>
        <xdr:spPr><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr>
      </xdr:pic>''',
      ).rootElement.copy();
      pic.findAllElements('xdr:cNvPr').single.setAttribute('id', id);
      pic.findAllElements('a:blip').single.setAttribute('r:embed', rid);
      anchor.children[anchor.children.indexOf(shape)] = pic;
      link.setAttribute('Type', '$_relationships/image');
      link.setAttribute('Target', '../media/$name');
      zip.add(ArchiveFile.bytes('xl/media/$name', png));
      modified = true;
      count++;
    }
    if (modified) {
      _write(zip, rel.name, rels);
      _write(zip, file.name, drawing);
    }
  }
  if (count == 0) return false;
  const path = '[Content_Types].xml';
  final types = XmlDocument.parse(utf8.decode(zip.findFile(path)!.content));
  if (!types.rootElement.childElements.any(
    (e) => e.getAttribute('Extension') == 'png',
  )) {
    types.rootElement.children.insert(
      0,
      XmlDocument.parse(
        '<Default Extension="png" ContentType="image/png"/>',
      ).rootElement.copy(),
    );
    _write(zip, path, types);
  }
  return true;
}
