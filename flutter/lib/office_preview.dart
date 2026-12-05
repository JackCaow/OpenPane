import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'office_engine.dart';
import 'office_input.dart';

class OfficePreview extends StatefulWidget {
  const OfficePreview({super.key, required this.input, required this.custom});

  final OfficeInput input;
  final bool custom;

  @override
  State<OfficePreview> createState() => _OfficePreviewState();
}

class _OfficePreviewState extends State<OfficePreview>
    with SingleTickerProviderStateMixin {
  static const _tiers = [1.0, 1.25, 1.5, 2.0, 3.0, 4.0, 5.0];
  static const _tileSideLimit = 2560;
  static const _tilePixelLimit = 3000000;
  static const _stripWidthPixels = 1280;
  static const _stripHeightPixels = 512;
  static const _continuousCacheBytes = 48 * 1024 * 1024;
  static const _traceRendering = bool.fromEnvironment('OPENPANE_RENDER_TRACE');

  static const _sheetInsets = EdgeInsets.only(left: 40, top: 24);

  OfficeFormat get _format => widget.input.format;
  bool get _sheet => _format == OfficeFormat.workbook;
  OfficeEngine? _engine;
  bool _customTheme = true;
  final _partPositions = <int, (Offset, double)>{};
  Directory? _temporary;
  String? _error;
  Size _viewport = Size.zero;
  List<Rect> _pages = [];
  Offset _offset = Offset.zero;
  Offset _lastFocus = Offset.zero;
  Offset _gestureStart = Offset.zero;
  final _navigationScroll = ScrollController();
  double _zoom = 1;
  double _gestureZoom = 1;
  double _documentHeight = 0;
  double _documentWidth = 0;
  double _density = 1;
  int _page = 0;
  int _direction = 1;
  bool _busy = false;
  bool _moving = false;
  bool _zooming = false;
  final _clock = Stopwatch()..start();
  int _lastMoveMs = 0;
  double _scrollSpeed = 0;
  double _sharpRenderMs = 35;
  int _lastScrollTraceMs = -120;
  IOSink? _renderTrace;
  Timer? _settle;
  final _low = <_Tile>[];
  final _high = <_Tile>[];
  late final _fling = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 370),
  )..addListener(_animateScroll);
  Offset _flingStart = Offset.zero;
  Offset _flingEnd = Offset.zero;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    Directory? directory;
    try {
      directory = await Directory.systemTemp.createTemp('openpane-ffi-');
      final file = await widget.input.stage(directory);
      final engine = await OfficeEngine.open(file.path, _format);
      if (!mounted) {
        await engine.close();
        await directory.delete(recursive: true);
        return;
      }
      _temporary = directory;
      setState(() => _engine = engine);
    } catch (error) {
      await directory?.delete(recursive: true);
      if (mounted) setState(() => _error = 'Unable to open this document');
    }
  }

  @override
  void dispose() {
    _settle?.cancel();
    final renderTrace = _renderTrace;
    if (renderTrace != null) unawaited(renderTrace.close());
    _fling.dispose();
    _navigationScroll.dispose();
    final engine = _engine;
    final directory = _temporary;
    if (engine != null && directory != null) {
      unawaited(engine.close().then((_) => directory.delete(recursive: true)));
    }
    for (final tile in [..._low, ..._high]) {
      tile.image.dispose();
    }
    super.dispose();
  }

  void _setGeometry(Size viewport, double density, {int? selectedPart}) {
    if (!mounted ||
        viewport.isEmpty ||
        (selectedPart == null &&
            _viewport == viewport &&
            _density == density &&
            _pages.isNotEmpty)) {
      return;
    }

    _settle?.cancel();
    _fling.stop();
    _moving = false;
    _zooming = false;
    _scrollSpeed = 0;
    for (final tile in [..._low, ..._high]) {
      tile.image.dispose();
    }
    _low.clear();
    _high.clear();

    final nextPage = selectedPart ?? _page;
    final parts = _engine!.parts;
    final frames = List<Rect>.filled(parts.length, Rect.zero);
    var height = viewport.height;
    var width = viewport.width;
    if (_format.continuous) {
      var top = 12.0;
      final pageWidth = math.max(1.0, viewport.width - 32);
      for (final (index, part) in parts.indexed) {
        final pageHeight = pageWidth * part.height / part.width;
        frames[index] = Rect.fromLTWH(16, top, pageWidth, pageHeight);
        top += pageHeight + 8;
      }
      height = math.max(height, top + 4);
    } else {
      final part = parts[nextPage];
      final scale = _sheet
          ? 1 / 15
          : math.min(
              viewport.width / part.width,
              viewport.height / part.height,
            );
      final partWidth = part.width * scale;
      final partHeight = part.height * scale;
      frames[nextPage] = Rect.fromLTWH(
        _sheet ? 0 : (viewport.width - partWidth) / 2,
        _sheet ? 0 : (viewport.height - partHeight) / 2,
        partWidth,
        partHeight,
      );
      width = math.max(width, partWidth);
      height = math.max(height, partHeight);
    }

    setState(() {
      _viewport = viewport;
      _density = density;
      _documentWidth = width;
      _documentHeight = height;
      _pages = frames;
      _page = nextPage;
      if (_format.continuous) {
        _offset = _clamp(Offset(_offset.dx, frames[_page].top * _zoom - 12));
      } else {
        final (origin, zoom) = selectedPart == null
            ? (_offset, _zoom)
            : _partPositions[nextPage] ?? (Offset.zero, 1.0);
        _zoom = zoom;
        _offset = _clamp(origin);
      }
    });
    _request();
  }

  double get _rasterTier =>
      _tiers.firstWhere((candidate) => candidate >= _zoom);

  Rect get _visible => Rect.fromLTWH(
    _offset.dx / _zoom,
    _offset.dy / _zoom,
    _viewport.width / _zoom,
    _viewport.height / _zoom,
  );

  Offset _clamp(Offset point) => _clampForZoom(point, _zoom);

  Offset _clampForZoom(Offset point, double zoom) => Offset(
    point.dx.clamp(0.0, math.max(0.0, _documentWidth * zoom - _viewport.width)),
    point.dy.clamp(
      0.0,
      math.max(0.0, _documentHeight * zoom - _viewport.height),
    ),
  );

  void _position(Offset offset, double zoom) {
    final now = _clock.elapsedMilliseconds;
    final dy = _clampForZoom(offset, zoom).dy - _offset.dy;
    final elapsed = now - _lastMoveMs;
    _scrollSpeed = _moving && elapsed <= 95 && zoom == _zoom
        ? dy.abs() / math.max(8, elapsed)
        : 0;
    _lastMoveMs = now;

    setState(() {
      if (zoom != _zoom) _zooming = true;
      _zoom = zoom;
      _offset = _clamp(offset);
      if (dy.abs() >= 1) _direction = dy > 0 ? 1 : -1;
      if (_format.continuous) {
        final rect = _visible;
        final anchor = rect.top + math.min(rect.height * .36, 250 / _zoom);
        var index = _pages.lastIndexWhere((frame) => frame.top <= anchor);
        if (_offset.dy > 0 &&
            _offset.dy >= _documentHeight * _zoom - _viewport.height - 2) {
          index = _pages.length - 1;
        }
        _page = math.max(0, index);
      }
      _moving = true;
    });
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 95), () {
      if (!mounted) return;
      _moving = false;
      _zooming = false;
      _scrollSpeed = 0;
      _traceScroll('settled');
      _request();
    });
    _traceScroll('moving');
    _request();
  }

  void _animateScroll() {
    if (_pages.isEmpty) return;
    final fraction = Curves.easeOutCubic.transform(_fling.value);
    _position(Offset.lerp(_flingStart, _flingEnd, fraction)!, _zoom);
  }

  void _onScaleStart(ScaleStartDetails details) {
    _fling.stop();
    _lastFocus = details.localFocalPoint;
    _gestureStart = _lastFocus;
    _gestureZoom = _zoom;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final zoom = (_gestureZoom * details.scale).clamp(1.0, 5.0);
    final next =
        (_offset + _lastFocus) * (zoom / _zoom) - details.localFocalPoint;
    _lastFocus = details.localFocalPoint;
    _position(next, zoom);
  }

  void _onScaleEnd(ScaleEndDetails details) {
    final swipe = _lastFocus - _gestureStart;
    if (_format == OfficeFormat.slides &&
        _gestureZoom == 1 &&
        _zoom == 1 &&
        swipe.dx.abs() > 52 &&
        swipe.dx.abs() > swipe.dy.abs()) {
      _goTo(_page + (swipe.dx < 0 ? 1 : -1));
      return;
    }
    final velocity = -details.velocity.pixelsPerSecond;
    if (velocity.distance < 250) return;
    _flingStart = _offset;
    _flingEnd = _clamp(_offset + velocity * .24);
    if ((_flingEnd - _flingStart).distance > 12) _fling.forward(from: 0);
  }

  void _goTo(int page) {
    if (page < 0 || page >= _pages.length) return;
    _fling.stop();
    if (_format.continuous) {
      _position(Offset(0, _pages[page].top * _zoom - 12), _zoom);
    } else if (page != _page) {
      _partPositions[_page] = (_offset, _zoom);
      _setGeometry(_viewport, _density, selectedPart: page);
      if (_navigationScroll.hasClients) {
        final position = _navigationScroll.position;
        final extent = _sheet ? 148.0 : 86.0;
        final target =
            (page * extent - (position.viewportDimension - extent) / 2).clamp(
              0.0,
              position.maxScrollExtent,
            );
        unawaited(
          _navigationScroll.animateTo(
            target,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
          ),
        );
      }
    }
  }

  void _zoomTo(double value, Offset focalPoint) {
    _fling.stop();
    _position((_offset + focalPoint) * (value / _zoom) - focalPoint, value);
  }

  void _request() {
    if (_busy || _engine == null || _pages.isEmpty || _error != null) return;
    _busy = true;
    unawaited(_renderVisible());
  }

  Future<void> _renderVisible() async {
    try {
      while (mounted) {
        final request = _nextTile();
        if (request == null) {
          if (!_moving) _traceScroll('ready');
          return;
        }

        final frame = _pages[request.page];
        final part = _engine!.parts[request.page];
        final area = request.area;
        final scaleX = part.width / frame.width;
        final scaleY = part.height / frame.height;
        final left = ((area.left - frame.left) * scaleX).floor().clamp(
          0,
          part.width - 1,
        );
        final top = ((area.top - frame.top) * scaleY).floor().clamp(
          0,
          part.height - 1,
        );
        final right = ((area.right - frame.left) * scaleX).ceil().clamp(
          left + 1,
          part.width,
        );
        final bottom = ((area.bottom - frame.top) * scaleY).ceil().clamp(
          top + 1,
          part.height,
        );
        final OfficeRaster raster = (
          part: part.nativeIndex,
          left: part.left + left,
          top: part.top + top,
          width: right - left,
          height: bottom - top,
          pixelWidth: request.pixelWidth,
          pixelHeight: request.pixelHeight,
        );
        final startedAt = _clock.elapsedMilliseconds;
        final rendered = await _engine!.render(
          raster,
          headers: _sheet && request.tier != 0,
        );
        if (!mounted) return;
        if (!identical(frame, _pages[request.page])) continue;
        if (rendered == null) {
          throw StateError(
            'Could not render ${_format.unit.toLowerCase()} ${request.page + 1}',
          );
        }
        final (bytes, grid) = rendered;
        final image = await _decodePixels(
          bytes,
          raster.pixelWidth,
          raster.pixelHeight,
        );
        if (!mounted || !identical(frame, _pages[request.page])) {
          image.dispose();
          continue;
        }

        if (_format.continuous && request.tier != 0) {
          final duration = _clock.elapsedMilliseconds - startedAt;
          _sharpRenderMs = _sharpRenderMs * .75 + duration * .25;
        }
        final tiles = request.tier == 0 ? _low : _high;
        setState(() {
          tiles.add(
            _Tile(
              request.page,
              request.tier,
              request.area,
              image,
              grid == null ? null : (grid, raster),
            ),
          );
          if (request.tier == 0) {
            if (_low.length > 8) _low.removeAt(0).image.dispose();
          } else {
            _trimSharpCache();
          }
        });
        if (_traceRendering && (_format.continuous || request.tier != 0)) {
          _logRenderTrace(
            'OpenPane ${_format.name} ${_format.unit.toLowerCase()}=${request.page + 1} '
            'zoom=${(_zoom * 100).round()} tier=${(request.tier * 100).round()} '
            'raster=${raster.pixelWidth}x${raster.pixelHeight} '
            'lane=${request.ahead ? 'ahead' : 'visible'} moving=$_moving '
            'direction=$_direction ms=${_clock.elapsedMilliseconds - startedAt}',
          );
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Unable to render this document');
    } finally {
      _busy = false;
    }
  }

  void _trimSharpCache() {
    final visible = _visible;
    final tier = _rasterTier;
    int bytes(_Tile tile) => tile.image.width * tile.image.height * 4;
    var total = _high.fold(0, (value, tile) => value + bytes(tile));
    while (_format.continuous
        ? total > _continuousCacheBytes
        : _high.length > 6) {
      var farthest = -1;
      var evictionScore = -1.0;
      for (final (index, tile) in _high.indexed) {
        if (index == _high.length - 1 ||
            (tile.tier == tier && tile.area.overlaps(visible))) {
          continue;
        }
        final distance = (tile.area.center - visible.center).distance;
        // Prefer nearby tiles in either direction, including after a reversal.
        final score = distance + (tile.tier == tier ? 0 : visible.height * 2);
        if (score > evictionScore) {
          evictionScore = score;
          farthest = index;
        }
      }
      if (farthest < 0) break;
      final tile = _high.removeAt(farthest);
      total -= bytes(tile);
      tile.image.dispose();
    }
  }

  void _traceScroll(String phase) {
    if (!_traceRendering || !_format.continuous) return;
    final now = _clock.elapsedMilliseconds;
    if (phase == 'moving' && now - _lastScrollTraceMs < 120) return;
    _lastScrollTraceMs = now;
    final visible = _visible;
    double overlap(Rect frame) {
      final area = frame.intersect(visible);
      return area.isEmpty ? 0 : area.width * area.height;
    }

    final documentArea = _pages.fold(0.0, (sum, frame) => sum + overlap(frame));
    if (documentArea == 0) return;
    final sharpArea = _high
        .where((tile) => tile.tier == _rasterTier)
        .fold(0.0, (sum, tile) => sum + overlap(tile.area));
    _logRenderTrace(
      'OpenPane scroll $phase page=${_page + 1} direction=$_direction '
      'high=${(100 * sharpArea / documentArea).clamp(0, 100).round()}% '
      'speed=${(_scrollSpeed * 1000).round()}',
    );
  }

  void _logRenderTrace(String line) {
    if (!Platform.isIOS) {
      debugPrintSynchronously(line);
      return;
    }
    final trace = _renderTrace ??= File(
      '${Directory.systemTemp.path}/openpane-scroll-trace.log',
    ).openWrite();
    trace.writeln('${_clock.elapsedMilliseconds} $line');
  }

  _TileRequest? _nextTile() {
    final visible = _visible;
    if (_format.continuous) return _nextContinuousTile(visible);

    final page = _page;
    final tier = _rasterTier;
    final frame = _pages[page];
    final target = frame.intersect(visible);
    if (!_moving) {
      final area = frame.intersect(visible.inflate(38 / _zoom));
      for (final request in _sharpTiles(page, tier, area)) {
        final region = request.area.intersect(visible);
        if (region.isEmpty) continue;
        if (!_high.any(
          (tile) =>
              tile.page == page &&
              tile.tier == tier &&
              tile.area.inflate(.08).contains(region.topLeft) &&
              tile.area.inflate(.08).contains(region.bottomRight),
        )) {
          return request;
        }
      }
    }
    if (!_low.any(
      (tile) =>
          tile.page == page &&
          tile.area.inflate(.08).contains(target.topLeft) &&
          tile.area.inflate(.08).contains(target.bottomRight),
    )) {
      return _previewTile(
        page,
        _sheet ? frame.intersect(visible.inflate(125 / _zoom)) : frame,
      );
    }
    return null;
  }

  _TileRequest? _nextContinuousTile(Rect visible) {
    final tier = _rasterTier;
    if (_zooming) {
      // Keep existing detail during pinch; avoid queueing intermediate zoom tiers.
      for (final (page, frame) in _pages.indexed) {
        if (frame.overlaps(visible) && !_low.any((tile) => tile.page == page)) {
          return _previewTile(page, frame);
        }
      }
      return null;
    }

    final sharp = _missingStrip(visible, tier);
    if (sharp != null) {
      final stripOnScreen = _stripHeightPixels * _zoom / (tier * _density);
      final fallingBehind =
          _moving && _scrollSpeed * _sharpRenderMs >= stripOnScreen;
      if (fallingBehind && !_low.any((tile) => tile.page == sharp.page)) {
        return _previewTile(sharp.page, _pages[sharp.page]);
      }
      return sharp;
    }

    // A single bounded band is recomputed after each render, so a reversal
    // never leaves an old forward prefetch queue in front of the viewport.
    final distance = math.min(visible.height * .32, 200 / _zoom);
    final ahead = Rect.fromLTWH(
      visible.left,
      _direction > 0 ? visible.bottom : visible.top - distance,
      visible.width,
      distance,
    );
    return _missingStrip(ahead, tier, ahead: true);
  }

  _TileRequest? _missingStrip(Rect area, double tier, {bool ahead = false}) {
    final scale = tier * _density;
    final cellWidth = _stripWidthPixels / scale;
    final cellHeight = _stripHeightPixels / scale;
    final orderedPages = _direction > 0
        ? _pages.indexed
        : _pages.indexed.toList().reversed;
    for (final (page, frame) in orderedPages) {
      final target = frame.intersect(area);
      if (target.isEmpty) continue;
      final firstColumn = ((target.left - frame.left) / cellWidth).floor();
      final lastColumn = ((target.right - frame.left) / cellWidth).ceil() - 1;
      final firstRow = ((target.top - frame.top) / cellHeight).floor();
      final lastRow = ((target.bottom - frame.top) / cellHeight).ceil() - 1;
      // Stable page-relative tiles can be reused even when the viewport moves
      // by a fraction of a point or returns from the opposite direction.
      for (
        var row = _direction > 0 ? firstRow : lastRow;
        row >= firstRow && row <= lastRow;
        row += _direction
      ) {
        for (var column = firstColumn; column <= lastColumn; column++) {
          final cell = Rect.fromLTRB(
            frame.left + column * cellWidth,
            frame.top + row * cellHeight,
            math.min(frame.right, frame.left + (column + 1) * cellWidth),
            math.min(frame.bottom, frame.top + (row + 1) * cellHeight),
          );
          if (!cell.overlaps(target) ||
              _high.any(
                (tile) =>
                    tile.page == page && tile.tier == tier && tile.area == cell,
              )) {
            continue;
          }
          return _TileRequest(
            page,
            tier,
            cell,
            (cell.width * scale).ceil().clamp(1, _stripWidthPixels),
            (cell.height * scale).ceil().clamp(1, _stripHeightPixels),
            ahead: ahead,
          );
        }
      }
    }
    return null;
  }

  Iterable<_TileRequest> _sharpTiles(int page, double tier, Rect area) sync* {
    final scale = tier * _density;
    final width = (area.width * scale).ceil();
    final height = (area.height * scale).ceil();
    var columns = math.max(1, (width + _tileSideLimit - 1) ~/ _tileSideLimit);
    var rows = math.max(1, (height + _tileSideLimit - 1) ~/ _tileSideLimit);
    int widthPerTile() => (width / columns).ceil();
    int heightPerTile() => (height / rows).ceil();
    while (widthPerTile() * heightPerTile() > _tilePixelLimit) {
      if (widthPerTile() > heightPerTile()) {
        columns++;
      } else {
        rows++;
      }
    }
    final cellWidth = area.width / columns;
    final cellHeight = area.height / rows;
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < columns; x++) {
        final cell = Rect.fromLTWH(
          area.left + x * cellWidth,
          area.top + y * cellHeight,
          cellWidth,
          cellHeight,
        );
        yield _TileRequest(
          page,
          tier,
          cell,
          math.max(1, widthPerTile()),
          math.max(1, heightPerTile()),
        );
      }
    }
  }

  _TileRequest _previewTile(int page, Rect area) {
    final fitted = math.min(
      0.8,
      math.min(
        1024 / math.max(area.width, area.height),
        math.sqrt(350000 / (area.width * area.height)),
      ),
    );
    return _TileRequest(
      page,
      0,
      area,
      math.max(1, (area.width * fitted).floor()),
      math.max(1, (area.height * fitted).floor()),
    );
  }

  Future<void> _jump() async {
    final parts = _engine!.parts;
    if (_sheet) {
      final selected = await showDialog<int>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: const Text('Go to sheet'),
          children: [
            for (final (index, part) in parts.indexed)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, index),
                child: Text(part.name),
              ),
          ],
        ),
      );
      if (mounted && selected != null) _goTo(selected);
      return;
    }
    final unit = _format.unit.toLowerCase();
    final controller = TextEditingController(text: '${_page + 1}');
    final page = await showDialog<int>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Go to $unit'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          autofocus: true,
          decoration: InputDecoration(
            labelText: '${_format.unit} (1–${parts.length})',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final target = int.tryParse(controller.text);
              if (target != null && target >= 1 && target <= parts.length) {
                Navigator.pop(dialog, target);
              }
            },
            child: const Text('Go'),
          ),
        ],
      ),
    );
    // The editor still uses the controller during the route's exit animation.
    Future<void>.delayed(const Duration(milliseconds: 350), controller.dispose);
    if (page != null && mounted) _goTo(page - 1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final navy = widget.custom && _customTheme;
    return Theme(
      data: navy
          ? theme.copyWith(
              colorScheme: const ColorScheme.dark(
                primary: Color(0xFF47E0C7),
                surface: Color(0xFF17243B),
                onSurface: Color(0xFFEDF5FC),
                onSurfaceVariant: Color(0xFFADBCD0),
                outlineVariant: Color(0xFF304A63),
              ),
              scaffoldBackgroundColor: const Color(0xFF0D1426),
            )
          : theme,
      child: Builder(
        builder: (context) {
          final colors = Theme.of(context).colorScheme;
          final canvas = navy
              ? const Color(0xFF0D1426)
              : colors.brightness == Brightness.dark
              ? const Color(0xFF252C37)
              : const Color(0xFFE9ECF1);
          return Scaffold(
            appBar: AppBar(
              title: Text(
                widget.input.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              leading: CloseButton(
                onPressed: () => Navigator.of(context).pop(),
              ),
              backgroundColor: colors.surface,
              actions: [
                if (widget.custom)
                  IconButton(
                    tooltip: 'Toggle preview theme',
                    icon: Icon(
                      navy
                          ? Icons.light_mode_outlined
                          : Icons.dark_mode_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _customTheme = !_customTheme),
                  ),
              ],
            ),
            body: SafeArea(
              top: false,
              child: _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!),
                      ),
                    )
                  : _engine == null
                  ? const Center(child: CircularProgressIndicator())
                  : Column(
                      children: [
                        Expanded(child: _buildViewport(canvas, colors)),
                        _buildControls(colors),
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildViewport(Color canvas, ColorScheme colors) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: _sheet ? _sheetInsets : EdgeInsets.zero,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final viewport = constraints.biggest;
              final density = MediaQuery.devicePixelRatioOf(context);
              if (viewport != _viewport ||
                  density != _density ||
                  _pages.isEmpty) {
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _setGeometry(viewport, density),
                );
              }
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: _onScaleStart,
                onScaleUpdate: _onScaleUpdate,
                onScaleEnd: _onScaleEnd,
                onDoubleTapDown: (details) =>
                    _zoomTo(_zoom > 1.01 ? 1 : 2, details.localPosition),
                child: CustomPaint(
                  painter: _DocumentPainter(
                    _pages,
                    [..._low, ..._high],
                    _offset,
                    _zoom,
                    _rasterTier,
                    canvas,
                  ),
                  size: Size.infinite,
                ),
              );
            },
          ),
        ),
        if (_sheet)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _SheetHeaderPainter(
                  tiles: List.of(_high),
                  offset: _offset,
                  zoom: _zoom,
                  tier: _rasterTier,
                  insets: _sheetInsets,
                  colors: colors,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildControls(ColorScheme colors) {
    final parts = _engine!.parts;
    final unit = _format.unit.toLowerCase();
    final position = '${_format.unit} ${_page + 1} of ${parts.length}';
    final zoom = TextButton(
      onPressed: _zoom == 1
          ? null
          : () => _zoomTo(1, _viewport.center(Offset.zero)),
      child: Text('${(_zoom * 100).round()}%'),
    );
    final navStyle = IconButton.styleFrom(
      foregroundColor: widget.custom ? colors.primary : colors.onSurface,
      disabledForegroundColor: colors.onSurface.withValues(alpha: .38),
      backgroundColor: widget.custom
          ? colors.primary.withValues(alpha: .12)
          : null,
    );
    return Material(
      color: colors.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: _sheet && !widget.custom
            ? Row(
                children: [
                  Expanded(child: _navigationStrip(colors)),
                  zoom,
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        style: navStyle,
                        tooltip: 'Previous $unit',
                        onPressed: _page == 0 ? null : () => _goTo(_page - 1),
                        icon: Icon(
                          widget.custom ? Icons.arrow_back : Icons.chevron_left,
                        ),
                      ),
                      Flexible(
                        child: TextButton(
                          onPressed: _pages.isEmpty ? null : _jump,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(position, maxLines: 1),
                              if (_sheet)
                                Text(
                                  parts[_page].name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        style: navStyle,
                        tooltip: 'Next $unit',
                        onPressed: _page + 1 >= parts.length
                            ? null
                            : () => _goTo(_page + 1),
                        icon: Icon(
                          widget.custom
                              ? Icons.arrow_forward
                              : Icons.chevron_right,
                        ),
                      ),
                      zoom,
                    ],
                  ),
                  if (_format == OfficeFormat.slides &&
                      !widget.custom &&
                      parts.length > 1)
                    _navigationStrip(colors),
                ],
              ),
      ),
    );
  }

  Widget _navigationStrip(ColorScheme colors) {
    final engine = _engine!;
    return SizedBox(
      height: _sheet ? 46 : 64,
      child: ListView.builder(
        controller: _navigationScroll,
        scrollDirection: Axis.horizontal,
        itemCount: engine.parts.length,
        itemExtent: _sheet ? 148 : 86,
        itemBuilder: (context, index) {
          final selected = index == _page;
          return Semantics(
            selected: selected,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: _sheet
                  ? TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: selected
                            ? colors.primary
                            : colors.onSurface,
                      ),
                      onPressed: () => _goTo(index),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: selected
                            ? BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: colors.primary,
                                    width: 2,
                                  ),
                                ),
                              )
                            : null,
                        child: Text(
                          engine.parts[index].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                  : OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.all(3),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(7),
                        ),
                        side: BorderSide(
                          color: selected
                              ? colors.primary
                              : colors.outlineVariant,
                        ),
                      ),
                      onPressed: () => _goTo(index),
                      child: Semantics(
                        label: 'Go to slide ${index + 1}',
                        excludeSemantics: true,
                        child: Column(
                          children: [
                            Expanded(
                              child: _pages.isNotEmpty
                                  ? _SlideThumbnail(
                                      key: ValueKey(index),
                                      engine: engine,
                                      part: engine.parts[index],
                                    )
                                  : const SizedBox.shrink(),
                            ),
                            Text(
                              '${index + 1}',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}

Future<ui.Image> _decodePixels(Uint8List bytes, int width, int height) {
  final result = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    bytes,
    width,
    height,
    ui.PixelFormat.rgba8888,
    result.complete,
  );
  return result.future;
}

class _SlideThumbnail extends StatefulWidget {
  const _SlideThumbnail({super.key, required this.engine, required this.part});

  final OfficeEngine engine;
  final OfficePart part;

  @override
  State<_SlideThumbnail> createState() => _SlideThumbnailState();
}

class _SlideThumbnailState extends State<_SlideThumbnail> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    unawaited(_render());
  }

  Future<void> _render() async {
    final part = widget.part;
    final scale = math.min(192 / part.width, 128 / part.height);
    final width = math.max(1, (part.width * scale).round());
    final height = math.max(1, (part.height * scale).round());
    final rendered = await widget.engine.render((
      part: part.nativeIndex,
      left: part.left,
      top: part.top,
      width: part.width,
      height: part.height,
      pixelWidth: width,
      pixelHeight: height,
    ));
    if (!mounted || rendered == null) return;
    final image = await _decodePixels(rendered.$1, width, height);
    if (!mounted) {
      image.dispose();
      return;
    }
    setState(() => _image = image);
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RawImage(image: _image, fit: BoxFit.contain);
}

class _TileRequest {
  const _TileRequest(
    this.page,
    this.tier,
    this.area,
    this.pixelWidth,
    this.pixelHeight, {
    this.ahead = false,
  });

  final int page, pixelWidth, pixelHeight;
  final bool ahead;
  final double tier;
  final Rect area;
}

class _Tile {
  const _Tile(this.page, this.tier, this.area, this.image, this.grid);

  final int page;
  final double tier;
  final Rect area;
  final ui.Image image;
  final (SheetGrid, OfficeRaster)? grid;
}

class _DocumentPainter extends CustomPainter {
  _DocumentPainter(
    this.pages,
    this.tiles,
    this.offset,
    this.zoom,
    this.tier,
    this.background,
  );

  final List<Rect> pages;
  final List<_Tile> tiles;
  final Offset offset;
  final double zoom;
  final double tier;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawColor(background, BlendMode.src);
    canvas.translate(-offset.dx, -offset.dy);
    canvas.scale(zoom);
    final visible = Rect.fromLTWH(
      offset.dx / zoom,
      offset.dy / zoom,
      size.width / zoom,
      size.height / zoom,
    );
    final paper = Paint()..color = Colors.white;
    final raster = Paint()..filterQuality = FilterQuality.medium;
    for (final page in pages) {
      if (page.overlaps(visible)) canvas.drawRect(page, paper);
    }
    // Available higher-detail pixels cover lower tiers before the current
    // raster tier is painted on top.
    final inView = tiles.where((tile) => tile.area.overlaps(visible)).toList();
    final tiers = {for (final tile in inView) tile.tier}.toList()..sort();
    if (tiers.remove(tier)) tiers.add(tier);
    for (final quality in tiers) {
      for (final tile in inView) {
        if (tile.tier != quality) continue;
        final pixels = Rect.fromLTWH(
          0,
          0,
          tile.image.width.toDouble(),
          tile.image.height.toDouble(),
        );
        canvas.drawImageRect(tile.image, pixels, tile.area, raster);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DocumentPainter oldDelegate) => true;
}

class _SheetHeaderPainter extends CustomPainter {
  _SheetHeaderPainter({
    required this.tiles,
    required this.offset,
    required this.zoom,
    required this.tier,
    required this.insets,
    required this.colors,
  });

  final List<_Tile> tiles;
  final Offset offset;
  final double zoom;
  final double tier;
  final EdgeInsets insets;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final left = insets.left;
    final top = insets.top;
    final columns = Rect.fromLTRB(left, 0, size.width, top);
    final rows = Rect.fromLTRB(0, top, left, size.height);
    final fill = Paint()..color = colors.surface;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, top), fill);
    canvas.drawRect(rows, fill);
    final border = Paint()..color = colors.outlineVariant;
    canvas.drawLine(Offset(0, top), Offset(size.width, top), border);
    canvas.drawLine(Offset(left, 0), Offset(left, size.height), border);

    for (final horizontal in [true, false]) {
      final strip = horizontal ? columns : rows;
      canvas.save();
      canvas.clipRect(strip);
      final labels = <String, Rect>{};
      for (final tile in tiles) {
        final metadata = tile.grid;
        if (metadata == null || tile.tier != tier) continue;
        final (grid, raster) = metadata;
        final nativePixels = horizontal
            ? raster.pixelWidth
            : raster.pixelHeight;
        final nativeExtent = horizontal ? raster.width : raster.height;
        final nativeStart = horizontal ? raster.left : raster.top;
        final logicalStart = horizontal ? tile.area.left : tile.area.top;
        final logicalExtent = horizontal ? tile.area.width : tile.area.height;
        final pointsPerPixel = logicalExtent * zoom / nativePixels;
        final tileStartPixel = (nativeStart * nativePixels / nativeExtent)
            .floor();
        final screenStart =
            (horizontal ? left - offset.dx : top - offset.dy) +
            logicalStart * zoom -
            tileStartPixel * pointsPerPixel;
        for (final label in horizontal ? grid.columns : grid.rows) {
          final start = screenStart + label.start * pointsPerPixel;
          final end = screenStart + label.end * pointsPerPixel;
          final cell = horizontal
              ? Rect.fromLTRB(start, 0, end, top)
              : Rect.fromLTRB(0, start, left, end);
          if (cell.overlaps(strip)) labels[label.text] = cell;
        }
      }
      for (final entry in labels.entries) {
        final cell = entry.value;
        canvas.drawLine(
          horizontal ? cell.topRight : cell.bottomLeft,
          cell.bottomRight,
          border,
        );
        final text = TextPainter(
          text: TextSpan(
            text: entry.key,
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final point = cell.center - Offset(text.width / 2, text.height / 2);
        if (cell.intersect(strip).contains(point) &&
            cell
                .intersect(strip)
                .contains(point + Offset(text.width, text.height))) {
          text.paint(canvas, point);
        }
        text.dispose();
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SheetHeaderPainter oldDelegate) => true;
}
