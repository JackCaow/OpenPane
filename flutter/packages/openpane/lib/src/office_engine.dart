import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

enum OfficeFormat {
  word('docx', 'Word document'),
  workbook('xlsx', 'Excel workbook'),
  slides('pptx', 'PowerPoint presentation'),
  pdf('pdf', 'PDF document');

  const OfficeFormat(this.extension, this.label);

  final String extension;
  final String label;

  bool get continuous => this == word || this == pdf;
  String get unit => switch (this) {
    workbook => 'Sheet',
    slides => 'Slide',
    _ => 'Page',
  };
}

typedef _RenderC =
    Int32 Function(
      Pointer<Void>,
      Int32,
      Int32,
      Int32,
      Int32,
      Int32,
      Int32,
      Int32,
      Pointer<Uint8>,
      Int32,
    );
typedef _RenderDart =
    int Function(
      Pointer<Void>,
      int,
      int,
      int,
      int,
      int,
      int,
      int,
      Pointer<Uint8>,
      int,
    );

class _NativeOffice {
  _NativeOffice()
    : library = Platform.isAndroid
          ? DynamicLibrary.open('libopenpane_ffi.so')
          : DynamicLibrary.open(
              '${File(Platform.resolvedExecutable).parent.path}'
              '/Frameworks/OpenPaneRuntime.framework/OpenPaneRuntime',
            );

  final DynamicLibrary library;

  late final open = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf8>),
        Pointer<Void> Function(Pointer<Utf8>)
      >('op_open_document');
  late final count = library
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('op_document_part_count');
  late final size = library
      .lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Pointer<Int32>),
        int Function(Pointer<Void>, int, Pointer<Int32>)
      >('op_document_part_size');
  late final wordPages = library
      .lookupFunction<
        Pointer<Utf8> Function(Pointer<Void>),
        Pointer<Utf8> Function(Pointer<Void>)
      >('op_word_page_rectangles');
  late final partInfo = library
      .lookupFunction<
        Pointer<Utf8> Function(Pointer<Void>, Int32),
        Pointer<Utf8> Function(Pointer<Void>, int)
      >('op_workbook_part_info');
  late final sheetHeaders = library
      .lookupFunction<
        Pointer<Utf8> Function(
          Pointer<Void>,
          Int32,
          Int32,
          Int32,
          Int32,
          Int32,
          Int32,
          Int32,
        ),
        Pointer<Utf8> Function(Pointer<Void>, int, int, int, int, int, int, int)
      >('op_sheet_headers');
  late final render = library.lookupFunction<_RenderC, _RenderDart>(
    'op_render_tile',
  );
  late final freeText = library
      .lookupFunction<
        Void Function(Pointer<Utf8>),
        void Function(Pointer<Utf8>)
      >('op_free_text');
  late final close = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('op_close_document');

  String? takeText(Pointer<Utf8> text) {
    if (text == nullptr) return null;
    try {
      return text.toDartString();
    } finally {
      freeText(text);
    }
  }

  List<OfficePart> parts(Pointer<Void> document, OfficeFormat format) {
    if (format == OfficeFormat.word) {
      final rectangles = takeText(wordPages(document));
      if (rectangles != null && rectangles.trim().isNotEmpty) {
        return [
          for (final rectangle in rectangles.split(';')) _wordPage(rectangle),
        ];
      }
    }
    final dimensions = calloc<Int32>(2);
    try {
      final parts = <OfficePart>[];
      final length = count(document);
      for (var part = 0; part < length; part++) {
        var name = '';
        if (format == OfficeFormat.workbook) {
          final info =
              jsonDecode(takeText(partInfo(document, part))!)
                  as Map<String, dynamic>;
          if (info['visible'] as int == 0) continue;
          name = info['name'] as String;
        }
        if (size(document, part, dimensions) == 0) {
          throw StateError(
            'Could not read ${format.unit.toLowerCase()} ${part + 1}',
          );
        }
        parts.add((
          nativeIndex: part,
          left: 0,
          top: 0,
          width: dimensions[0],
          height: dimensions[1],
          name: name,
        ));
      }
      if (parts.isEmpty) {
        throw StateError('The document has no visible content');
      }
      return parts;
    } finally {
      calloc.free(dimensions);
    }
  }

  OfficePart _wordPage(String rectangle) {
    final values = rectangle
        .split(',')
        .map((field) => int.parse(field.trim()))
        .toList();
    if (values.length != 4 ||
        values[0] < 0 ||
        values[1] < 0 ||
        values[2] <= 0 ||
        values[3] <= 0 ||
        values[0] + values[2] > 0x7fffffff ||
        values[1] + values[3] > 0x7fffffff) {
      throw const FormatException('Invalid Word page rectangle');
    }
    return (
      nativeIndex: 0,
      left: values[0],
      top: values[1],
      width: values[2],
      height: values[3],
      name: '',
    );
  }
}

typedef OfficePart = ({
  int nativeIndex,
  int left,
  int top,
  int width,
  int height,
  String name,
});
typedef OfficeRaster = ({
  int part,
  int left,
  int top,
  int width,
  int height,
  int pixelWidth,
  int pixelHeight,
});
typedef GridLabel = ({String text, int start, int end});
typedef SheetGrid = ({List<GridLabel> columns, List<GridLabel> rows});

SheetGrid? _parseHeaders(String? text) {
  if (text == null) return null;
  final json = jsonDecode(text) as Map<String, dynamic>;
  List<GridLabel> axis(String name) {
    final positions = (json[name] as List).cast<Map<String, dynamic>>();
    final labels = <GridLabel>[];
    for (var i = 1; i < positions.length; i++) {
      final start = positions[i - 1]['size'] as int;
      final end = positions[i]['size'] as int;
      if (end > start) {
        labels.add((
          text: positions[i]['text'] as String,
          start: start,
          end: end,
        ));
      }
    }
    return labels;
  }

  return (columns: axis('columns'), rows: axis('rows'));
}

Future<void> _renderWorker((String, OfficeFormat, SendPort) args) async {
  final (path, format, reply) = args;
  final commands = ReceivePort();
  _NativeOffice? api;
  Pointer<Void> document = nullptr;
  try {
    final native = api = _NativeOffice();
    final pathPointer = path.toNativeUtf8();
    try {
      document = native.open(pathPointer);
    } finally {
      malloc.free(pathPointer);
    }
    if (document == nullptr) {
      throw StateError('LibreOfficeKit could not open the ${format.label}');
    }

    reply.send((commands.sendPort, native.parts(document, format)));
    await for (final command in commands) {
      if (command == null) break;
      final (tile, headers, response) =
          command as (OfficeRaster, bool, SendPort);
      final length = tile.pixelWidth * tile.pixelHeight * 4;
      final pixels = calloc<Uint8>(length);
      try {
        final painted = native.render(
          document,
          tile.part,
          tile.left,
          tile.top,
          tile.width,
          tile.height,
          tile.pixelWidth,
          tile.pixelHeight,
          pixels,
          length,
        );
        if (painted == 0) {
          response.send(null);
          continue;
        }
        SheetGrid? grid;
        if (headers) {
          try {
            grid = _parseHeaders(
              native.takeText(
                native.sheetHeaders(
                  document,
                  tile.part,
                  tile.left,
                  tile.top,
                  tile.width,
                  tile.height,
                  tile.pixelWidth,
                  tile.pixelHeight,
                ),
              ),
            );
          } on FormatException {
            // A missing optional header does not invalidate sheet pixels.
          } on TypeError {
            // Likewise, the engine can omit a header axis on an empty sheet.
          }
        }
        response.send((
          TransferableTypedData.fromList([pixels.asTypedList(length)]),
          grid,
        ));
      } finally {
        calloc.free(pixels);
      }
    }
  } catch (error) {
    reply.send(error.toString());
  } finally {
    commands.close();
    if (document != nullptr) api!.close(document);
  }
}

class OfficeEngine {
  OfficeEngine._(this._commands, this.parts, this._stopped);

  final SendPort _commands;
  final List<OfficePart> parts;
  final Future<dynamic> _stopped;
  bool _closed = false;

  static Future<OfficeEngine> open(String path, OfficeFormat format) async {
    final reply = ReceivePort();
    final exit = ReceivePort();
    try {
      await Isolate.spawn(_renderWorker, (
        path,
        format,
        reply.sendPort,
      ), onExit: exit.sendPort);
      final stopped = exit.first.whenComplete(exit.close);
      final result = await Future.any([reply.first, stopped]);
      if (result is! (SendPort, List<OfficePart>)) {
        throw StateError(result?.toString() ?? 'The document renderer stopped');
      }
      return OfficeEngine._(result.$1, result.$2, stopped);
    } catch (_) {
      exit.close();
      rethrow;
    } finally {
      reply.close();
    }
  }

  Future<(Uint8List, SheetGrid?)?> render(
    OfficeRaster raster, {
    bool headers = false,
  }) async {
    if (_closed) return null;
    final response = ReceivePort();
    _commands.send((raster, headers, response.sendPort));
    try {
      final data = await response.first as (TransferableTypedData, SheetGrid?)?;
      return data == null
          ? null
          : (data.$1.materialize().asUint8List(), data.$2);
    } finally {
      response.close();
    }
  }

  Future<void> close() async {
    if (!_closed) {
      _closed = true;
      _commands.send(null);
    }
    await _stopped;
  }
}
