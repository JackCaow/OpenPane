import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:cross_file/cross_file.dart';
import 'package:flutter/services.dart';
import 'package:xml/xml.dart';

import 'office_engine.dart';
import 'preview_package.dart';

class OfficeInput {
  const OfficeInput.sample(this.name, this.format) : _import = null;
  OfficeInput.imported(XFile file)
    : name = file.name,
      format = OfficeFormat.values.firstWhere(
        (format) => file.name.toLowerCase().endsWith('.${format.extension}'),
      ),
      _import = file;

  final String name;
  final OfficeFormat format;
  final XFile? _import;
  static const _fileLimit = 25 * 1024 * 1024;

  Future<File> stage(Directory directory) async {
    final file = File('${directory.path}/preview.${format.extension}');
    final imported = _import;
    if (imported == null) {
      final data = await rootBundle.load('assets/samples/$name');
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } else {
      final length = await imported.length();
      if (length < 1 || length > _fileLimit) {
        throw const FormatException('Unsupported file size');
      }
      final sink = file.openWrite();
      try {
        var written = 0;
        await sink.addStream(
          imported.openRead().map((chunk) {
            written += chunk.length;
            if (written > _fileLimit) {
              throw const FormatException('Unsupported file size');
            }
            return chunk;
          }),
        );
      } finally {
        await sink.close();
      }
    }
    if (format != OfficeFormat.pdf) {
      final path = file.path;
      final importedFormat = format;
      await Isolate.run(() => _inspectPackage(path, importedFormat));
    }
    return file;
  }
}

// Apply the same local import restrictions as the native examples.
void _inspectPackage(String path, OfficeFormat format) {
  final input = File(path).readAsBytesSync();
  final directory = ZipDirectory()
    ..read(InputMemoryStream(input), verify: true);
  final root = switch (format) {
    OfficeFormat.word => 'word/document.xml',
    OfficeFormat.workbook => 'xl/workbook.xml',
    OfficeFormat.slides => 'ppt/presentation.xml',
    _ => throw const FormatException('Unexpected archive type'),
  };
  final names = directory.fileHeaders.map((entry) => entry.filename).toSet();
  if (directory.filePosition < 0 ||
      names.length != directory.fileHeaders.length ||
      !names.contains('[Content_Types].xml') ||
      !names.contains(root)) {
    throw const FormatException('Invalid Office package');
  }
  var expanded = 0;
  for (final entry in directory.fileHeaders) {
    final bytes = entry.uncompressedSize;
    expanded += bytes;
    final name = entry.filename.toLowerCase();
    final unixLink =
        entry.versionMadeBy >> 8 == 3 &&
        (entry.externalFileAttributes >> 16) & 0xf000 == 0xa000;
    if (unixLink ||
        bytes < 0 ||
        expanded > 256 * 1024 * 1024 ||
        name.contains('/activex/') ||
        name.endsWith('/vbaproject.bin')) {
      throw const FormatException('Unsupported Office package');
    }
    final relationships = name.endsWith('.rels');
    final externalLinks =
        name.startsWith('xl/externallinks/') && name.endsWith('.xml');
    if (!relationships && !externalLinks) continue;
    if (bytes < 1 || bytes > 2 * 1024 * 1024) {
      throw const FormatException('Invalid Office package metadata');
    }
    final file = entry.file!..throwOnError = true;
    final content = file.getStream().toUint8List();
    if (content.length != bytes) {
      throw const FormatException('Invalid Office package metadata');
    }
    final xml = XmlDocument.parse(utf8.decode(content));
    for (final element in xml.descendantElements) {
      if (externalLinks &&
          const {'ddeLink', 'oleLink'}.contains(element.localName)) {
        throw const FormatException('Unsupported external link');
      }
      if (relationships && element.localName == 'Relationship') {
        final type = element.getAttribute('Type')?.split('/').last;
        if (const {
              'oleObject',
              'control',
              'activeXControl',
              'activeXControlBinary',
            }.contains(type) ||
            (type == 'package' && !name.contains('/charts/_rels/'))) {
          throw const FormatException('Unsupported embedded object');
        }
      }
    }
  }
  if (format == OfficeFormat.word ||
      names.any((n) => n.startsWith('xl/charts/chartEx'))) {
    final changed = previewPackage(input, format);
    if (changed != null) File(path).writeAsBytesSync(changed);
  }
}
