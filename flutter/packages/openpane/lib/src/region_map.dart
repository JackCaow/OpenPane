import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import 'package:xml/xml.dart';

extension on XmlElement {
  Iterable<XmlElement> all(String tag) =>
      descendantElements.where((n) => n.localName == tag);
  XmlElement? first(String tag) => all(tag).firstOrNull;
  String attr(String name) => getAttribute(name) ?? '';
}

typedef _Point = ({double x, double y});

// Inverse of Bing's point compression algorithm. ChartEx caches use '_-'
// for digits 62 and 63. Each code packs two zigzag deltas by Cantor pairing.
// https://learn.microsoft.com/bingmaps/rest-services/elevations/point-compression-algorithm
Iterable<_Point> _points(String ring) sync* {
  const alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-';
  int signed(int n) => (n >> 1) ^ -(n & 1);
  int lon = 0, lat = 0, value = 0, shift = 0;
  for (var i = 0; i < ring.length; i++) {
    final digit = alphabet.indexOf(ring[i]);
    if (digit < 0 || shift > 50) {
      throw const FormatException('Invalid map point');
    }
    value |= (digit & 31) << shift;
    if (digit >= 32) {
      shift += 5;
      continue;
    }
    final sum = ((math.sqrt(8 * value + 1) - 1) / 2).floor();
    final y = value - (sum * (sum + 1) ~/ 2);
    lon += signed(sum - y);
    lat += signed(y);
    value = shift = 0;
    yield (x: lon / 1e5, y: lat / 1e5);
  }
  if (shift != 0) throw const FormatException('Incomplete map point');
}

// Resolve only ordinary local rectangular ranges, never formulas or links.
typedef _Range = ({String sheet, String column, int start, int end});
_Range? _range(String? reference, Map<String, String> names) {
  if (reference == null) return null;
  final match = RegExp(
    r"^(?:'((?:[^']|'')+)'|([^'!]+))!\$?[A-Z]{1,3}\$?(\d+):\$?([A-Z]{1,3})\$?(\d+)$",
  ).firstMatch(names[reference] ?? reference);
  if (match == null) return null;
  return (
    sheet: match[1]?.replaceAll("''", "'") ?? match[2]!,
    column: match[4]!,
    start: int.parse(match[3]!),
    end: int.parse(match[5]!),
  );
}

Map<String, double>? _values(
  XmlElement chart,
  XmlElement cache,
  XmlElement workbook,
  XmlElement sheet,
  List<String> strings,
  String sheetName,
) {
  final names = {
    for (final n in workbook.all('definedName')) n.attr('name'): n.innerText,
  };
  final labels = _range(chart.first('strDim')?.first('f')?.innerText, names);
  final numbers = _range(chart.first('numDim')?.first('f')?.innerText, names);
  if (labels == null ||
      numbers == null ||
      labels.sheet != sheetName ||
      numbers.sheet != sheetName ||
      labels.start != numbers.start ||
      labels.end != numbers.end ||
      labels.start < 1 ||
      labels.end > 1048576 ||
      labels.end - labels.start > 10000) {
    return null;
  }
  final cells = <String, String>{};
  for (final cell in sheet.all('c')) {
    final value = cell.first('v')?.innerText ?? cell.first('t')?.innerText;
    if (value == null) continue;
    if (cell.attr('t') == 's') {
      final i = int.tryParse(value);
      if (i != null && i >= 0 && i < strings.length) {
        cells[cell.attr('r')] = strings[i];
      }
    } else {
      cells[cell.attr('r')] = value;
    }
  }
  final districts = {
    for (final area in cache.all('geoHierarchyEntity'))
      if (area.attr('entityType') == 'adminDistrict')
        area.attr('entityName'): area.attr('entityId'),
  };
  final codes = {...districts};
  for (final location in cache.all('geoLocation')) {
    final area = districts[location.attr('entityName')];
    final code = location.first('address')?.attr('adminDistrict');
    if (area != null && code != null && code.isNotEmpty) codes[code] = area;
  }
  final totals = <String, double>{};
  for (int row = labels.start; row <= labels.end; row++) {
    final key = cells[labels.column + row.toString()];
    final value = double.tryParse(cells[numbers.column + row.toString()] ?? '');
    // A partial aggregate would present misleading totals.
    if (key == null || value == null) return null;
    final id = codes[key];
    if (id == null || !value.isFinite) return null;
    final total = (totals[id] ?? 0) + value;
    if (!total.isFinite) return null;
    totals[id] = total;
  }
  return totals.isEmpty ? null : totals;
}

XmlElement _read(Archive zip, String part) {
  final f = zip.findFile(part);
  if (f == null || f.size > 8 * 1024 * 1024) {
    throw const FormatException('Missing map source');
  }
  return XmlDocument.parse(utf8.decode(f.content)).rootElement;
}

Uint8List? renderRegionMap(Archive zip, XmlElement chart) {
  final series = chart.all('series').toList();
  if (series.length != 1 ||
      series.single.attr('layoutId') != 'regionMap' ||
      chart.all('strDim').length != 1 ||
      chart.all('numDim').length != 1 ||
      chart.first('numDim')?.attr('type') != 'colorVal') {
    return null;
  }
  final geography = chart.first('geography');
  final binary = geography?.first('binary');
  if (binary == null || binary.innerText.length > 4000000) return null;
  // Office may terminate its raw DEFLATE stream with Z_SYNC_FLUSH.
  final packed = base64Decode(binary.innerText.replaceAll(RegExp(r'\s+'), ''));
  final data = const ZLibDecoder().decodeBytes(
    [...packed, 3, 0],
    raw: true,
    maxOutputSize: 8 * 1024 * 1024,
  );
  final cache = XmlDocument.parse(utf8.decode(data)).rootElement;
  final book = _read(zip, 'xl/workbook.xml');
  final rels = _read(zip, 'xl/_rels/workbook.xml.rels');
  final source = _range(chart.first('strDim')?.first('f')?.innerText, {
    for (final n in book.all('definedName')) n.attr('name'): n.innerText,
  });
  if (source == null) return null;
  final sheet = book
      .all('sheet')
      .where((s) => s.attr('name') == source.sheet)
      .firstOrNull;
  if (sheet == null) return null;
  final target = rels
      .all('Relationship')
      .where((r) => r.attr('Id') == sheet.attr('r:id'))
      .firstOrNull
      ?.attr('Target');
  if (target == null ||
      !RegExp(r'^(?:/xl/)?worksheets/[^/]+\.xml$').hasMatch(target)) {
    return null;
  }
  final strings = zip.findFile('xl/sharedStrings.xml') == null
      ? <String>[]
      : _read(
          zip,
          'xl/sharedStrings.xml',
        ).all('si').map((e) => e.innerText).toList();
  final totals = _values(
    chart,
    cache,
    book,
    _read(zip, target.startsWith('/') ? target.substring(1) : 'xl/$target'),
    strings,
    source.sheet,
  );
  if (totals == null) return null;
  final ids = cache
      .all('geoHierarchyEntity')
      .map((n) => n.attr('entityId'))
      .toSet();
  final shapes = <String, List<List<_Point>>>{};
  var budget = 350000;
  for (final region in cache.all('geoData')) {
    final id = region.attr('entityId');
    if (!ids.contains(id)) continue;
    for (final polygon in region.all('geoPolygon')) {
      final rings = polygon.attr('pcaRings').split(',');
      if (rings.first != '1') continue;
      for (final ring in rings.skip(1)) {
        final points = _points(ring).take(budget + 1).toList();
        budget -= points.length;
        if (budget < 0) return null;
        if (points.length >= 3) (shapes[id] ??= []).add(points);
      }
    }
  }
  if (!totals.keys.every(shapes.containsKey)) return null;
  final title = chart.first('title')?.first('v')?.innerText ?? '';
  return _paint(shapes, totals, title, geography!.attr('attribution'));
}

// Even-odd scan conversion keeps work proportional to edges and filled pixels,
// rather than testing every pixel against every edge of a detailed coastline.
void _fill(img.Image canvas, List<List<img.Point>> rings, img.Color color) {
  final rows = <int, List<int>>{};
  var remainingIntersections = 500000;
  for (final path in rings) {
    var a = path.last;
    for (final b in path) {
      final top = math.min(a.yi, b.yi).clamp(0, canvas.height);
      final bottom = math.max(a.yi, b.yi).clamp(0, canvas.height);
      remainingIntersections -= bottom - top;
      if (remainingIntersections < 0) {
        throw const FormatException('Map is too complex');
      }
      for (int y = top; y < bottom; y++) {
        final x = a.xi + (y + .5 - a.yi) * (b.xi - a.xi) / (b.yi - a.yi);
        (rows[y] ??= []).add(x.round());
      }
      a = b;
    }
  }
  rows.forEach((y, xs) {
    xs.sort();
    for (int i = 1; i < xs.length; i += 2) {
      img.drawLine(
        canvas,
        x1: xs[i - 1],
        x2: xs[i],
        y1: y,
        y2: y,
        color: color,
      );
    }
  });
}

Uint8List? _paint(
  Map<String, List<List<_Point>>> shapes,
  Map<String, double> totals,
  String title,
  String attribution,
) {
  final points = totals.keys.expand((key) => shapes[key]!).expand((p) => p);
  double west = 180, east = -180, north = -90, south = 90;
  for (final point in points) {
    west = math.min(west, point.x);
    east = math.max(east, point.x);
    north = math.max(north, point.y);
    south = math.min(south, point.y);
  }
  if (east <= west ||
      north <= south ||
      east - west > 180 ||
      north > 90 ||
      south < -90) {
    return null;
  }
  final canvas = img.Image(width: 1080, height: 720);
  final white = img.ColorRgb8(255, 255, 255);
  final label = img.ColorRgb8(47, 65, 82);
  img.fill(canvas, color: white);
  final ratio = math.cos((north + south) * math.pi / 360);
  final scale = math.min(990 / ((east - west) * ratio), 540 / (north - south));
  final low = totals.values.reduce(math.min),
      high = totals.values.reduce(math.max);
  img.Color shade(double t) => img.ColorRgb8(
    (151 - 135 * t).round(),
    (212 - 112 * t).round(),
    (243 - 65 * t).round(),
  );
  for (final region in shapes.entries) {
    final paths = <List<img.Point>>[];
    for (final ring in region.value) {
      final path = <img.Point>[];
      for (final p in ring) {
        final x = (540 + (p.x - (west + east) / 2) * scale * ratio).round();
        final y = (357 - (p.y - (north + south) / 2) * scale).round();
        if (x < 0 || x >= 1080 || y < 50 || y > 660) {
          path.clear();
          break;
        }
        if (path.isEmpty || path.last.xi != x || path.last.yi != y) {
          path.add(img.Point(x, y));
        }
      }
      if (path.length > 2) paths.add(path);
    }
    final value = totals[region.key];
    _fill(
      canvas,
      paths,
      value == null
          ? img.ColorRgb8(228, 232, 237)
          : shade(high == low ? 1 : (value - low) / (high - low)),
    );
    for (final path in paths) {
      img.drawPolygon(canvas, vertices: path, color: white, thickness: 2);
    }
  }
  void text(String s, int x, int y) =>
      img.drawString(canvas, s, font: img.arial24, x: x, y: y, color: label);
  text(title, 32, 14);
  for (int x = 0; x < 260; x++) {
    img.drawLine(
      canvas,
      x1: 162 + x,
      x2: 162 + x,
      y1: 677,
      y2: 696,
      color: shade(x / 259),
    );
  }
  text(low.toString(), 36, 673);
  text(high.toString(), 442, 673);
  text(attribution, 795, 673);
  return img.encodePng(canvas, level: 3);
}
