import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_earcut/dart_earcut.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../../utils/geojson_boundaries.dart';
import '../../viewmodels/constituency_map_viewmodel.dart';

/// The national boundary fills and borders.
///
/// flutter_map's `PolygonLayer` re-projects every point and rebuilds every path
/// on each frame the camera moves, which is far too slow for a quarter of a
/// million points. This layer does that work once, in fixed "world" units: the
/// areas are split into grid cells, each cell is triangulated into a single
/// vertex buffer at a level of detail to suit the zoom, and moving the camera
/// is then only a canvas transform.
class BoundaryLayer extends StatefulWidget {
  final List<MapArea> areas;

  /// Name of the area to pick out, if any.
  final String? selected;

  const BoundaryLayer({super.key, required this.areas, this.selected});

  @override
  State<BoundaryLayer> createState() => _BoundaryLayerState();
}

class _BoundaryLayerState extends State<BoundaryLayer> {
  late BoundaryGeometry _geometry = BoundaryGeometry(widget.areas);

  @override
  void didUpdateWidget(BoundaryLayer old) {
    super.didUpdateWidget(old);
    if (!identical(old.areas, widget.areas)) {
      _geometry.dispose();
      _geometry = BoundaryGeometry(widget.areas);
    }
  }

  @override
  void dispose() {
    _geometry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return MobileLayerTransformer(
      child: CustomPaint(
        size: Size(camera.size.x, camera.size.y),
        painter: _BoundaryPainter(_geometry, camera, widget.selected),
      ),
    );
  }
}

/// World units are Web Mercator pixels at this zoom, measured from [_origin].
const double _referenceZoom = 10;
const LatLng _origin = LatLng(54.6, -3.4);

/// Detail levels: the highest zoom each is good for, and how far (in world
/// units) a point may sit from the outline before it matters there.
const List<(double, double)> _levels = [
  (6.5, 8),
  (8.5, 2),
  (10.5, 0.6),
  (double.infinity, 0),
];

/// Which level of detail to draw at [zoom].
@visibleForTesting
int detailLevelFor(double zoom) =>
    _levels.indexWhere((level) => zoom <= level.$1);

/// Edge of a grid cell in world units.
const double _cellSize = 1500;

/// The most vertices one `drawVertices` call can index.
const int _maxVertices = 65535;

class BoundaryGeometry {
  final List<_Cell> _cells = [];
  final Map<String, List<_Shape>> _byName = {};

  BoundaryGeometry(List<MapArea> areas) {
    const crs = Epsg3857();
    final origin = crs.latLngToPoint(_origin, _referenceZoom);
    Float32List project(List<LatLng> ring) {
      final out = Float32List(ring.length * 2);
      for (var i = 0; i < ring.length; i++) {
        final point = crs.latLngToPoint(ring[i], _referenceZoom);
        out[i * 2] = point.x - origin.x;
        out[i * 2 + 1] = point.y - origin.y;
      }
      return out;
    }

    final cells = <(int, int), _Cell>{};
    for (final area in areas) {
      final shape = _Shape(
        [
          project(area.polygon.outer),
          for (final hole in area.polygon.holes) project(hole),
        ],
        area.fill,
        area.border,
      );
      final centre = shape.bounds.center;
      final cell = cells.putIfAbsent(
        ((centre.dx / _cellSize).floor(), (centre.dy / _cellSize).floor()),
        _Cell.new,
      );
      cell.add(shape);
      (_byName[area.name] ??= []).add(shape);
    }
    _cells.addAll(cells.values);
  }

  void dispose() {
    for (final cell in _cells) {
      cell.dispose();
    }
  }
}

/// One polygon in world units: the outline first, then any holes.
class _Shape {
  final List<Float32List> rings;
  final Color fill;
  final Color border;
  late final Rect bounds = _boundsOf(rings.first);

  _Shape(this.rings, this.fill, this.border);

  static Rect _boundsOf(Float32List ring) {
    var left = ring[0], right = ring[0], top = ring[1], bottom = ring[1];
    for (var i = 2; i < ring.length; i += 2) {
      left = math.min(left, ring[i]);
      right = math.max(right, ring[i]);
      top = math.min(top, ring[i + 1]);
      bottom = math.max(bottom, ring[i + 1]);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  /// The rings at [level]; a ring too small to show there comes back empty.
  List<Float32List> at(int level) {
    final tolerance = _levels[level].$2;
    if (tolerance == 0) return rings;
    return [
      for (final ring in rings) _simplify(ring, tolerance),
    ];
  }

  static Float32List _simplify(Float32List ring, double tolerance) {
    final kept = simplifyFlatRing(ring, tolerance);
    return kept.length < 6 ? Float32List(0) : kept;
  }
}

void _addRing(Path path, Float32List ring) {
  path.moveTo(ring[0], ring[1]);
  for (var i = 2; i < ring.length; i += 2) {
    path.lineTo(ring[i], ring[i + 1]);
  }
  path.close();
}

/// Everything a grid cell draws at one level of detail.
class _Mesh {
  final List<ui.Vertices> fills;
  final Map<Color, Path> borders;

  _Mesh(this.fills, this.borders);
}

class _Cell {
  final List<_Shape> shapes = [];
  Rect bounds = Rect.zero;
  final Map<int, _Mesh> _meshes = {};

  void add(_Shape shape) {
    bounds = shapes.isEmpty
        ? shape.bounds
        : bounds.expandToInclude(shape.bounds);
    shapes.add(shape);
  }

  _Mesh mesh(int level) => _meshes[level] ??= _build(level);

  _Mesh _build(int level) {
    final fills = <ui.Vertices>[];
    final positions = <double>[];
    final colors = <int>[];
    final indices = <int>[];
    final borders = <Color, Path>{};

    void flush() {
      if (indices.isEmpty) return;
      fills.add(ui.Vertices.raw(
        VertexMode.triangles,
        Float32List.fromList(positions),
        colors: Int32List.fromList(colors),
        indices: Uint16List.fromList(indices),
      ));
      positions.clear();
      colors.clear();
      indices.clear();
    }

    for (final shape in shapes) {
      final rings = shape.at(level);
      if (rings.first.isEmpty) continue;

      final flat = <double>[];
      final holes = <int>[];
      for (var r = 0; r < rings.length; r++) {
        final ring = rings[r];
        if (ring.isEmpty) continue;
        if (r > 0) holes.add(flat.length ~/ 2);
        flat.addAll(ring);
        _addRing(borders[shape.border] ??= Path(), ring);
      }

      final count = flat.length ~/ 2;
      // A single outline with more points than one buffer can index is still
      // outlined, just not filled; none of the bundled rings come close.
      if (count > _maxVertices) continue;
      if (positions.length ~/ 2 + count > _maxVertices) flush();
      final base = positions.length ~/ 2;
      positions.addAll(flat);
      colors.addAll(List.filled(count, shape.fill.toARGB32()));
      for (final index in Earcut.triangulateRaw(
        flat,
        holeIndices: holes.isEmpty ? null : holes,
      )) {
        indices.add(base + index);
      }
    }
    flush();

    return _Mesh(fills, borders);
  }

  void dispose() {
    for (final mesh in _meshes.values) {
      for (final fill in mesh.fills) {
        fill.dispose();
      }
    }
    _meshes.clear();
  }
}

class _BoundaryPainter extends CustomPainter {
  final BoundaryGeometry geometry;
  final MapCamera camera;
  final String? selected;

  _BoundaryPainter(this.geometry, this.camera, this.selected);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.pow(2, camera.zoom - _referenceZoom).toDouble();
    final topLeft = camera.project(camera.center) - camera.size / 2;
    final origin = camera.project(_origin) - topLeft;
    final visible = Rect.fromLTWH(
      -origin.x / scale,
      -origin.y / scale,
      size.width / scale,
      size.height / scale,
    );
    final level = detailLevelFor(camera.zoom);

    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(origin.x, origin.y)
      ..scale(scale);

    final fill = Paint()..color = const Color(0xFFFFFFFF);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6 / scale;
    final meshes = [
      for (final cell in geometry._cells)
        if (cell.bounds.overlaps(visible)) cell.mesh(level),
    ];
    // All the fills first, so no fill covers a neighbour's border.
    for (final mesh in meshes) {
      for (final vertices in mesh.fills) {
        // BlendMode.dst: take the colour from the vertices.
        canvas.drawVertices(vertices, BlendMode.dst, fill);
      }
    }
    for (final mesh in meshes) {
      mesh.borders.forEach((color, path) {
        // Paths, not drawRawPoints: under Impeller each raw line segment costs
        // far more on the raster thread.
        canvas.drawPath(path, line..color = color.withValues(alpha: 0.85));
      });
    }

    // A council can span several islands; pick out all of them.
    for (final shape in geometry._byName[selected] ?? const <_Shape>[]) {
      final path = Path()..fillType = PathFillType.evenOdd;
      for (final ring in shape.rings) {
        _addRing(path, ring);
      }
      canvas
        ..drawPath(path, Paint()..color = shape.border.withValues(alpha: 0.45))
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 2.5 / scale
            ..color = shape.border,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BoundaryPainter old) =>
      old.geometry != geometry ||
      old.camera != camera ||
      old.selected != selected;
}
