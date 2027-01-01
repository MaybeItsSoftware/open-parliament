import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/boundary.dart';

/// Projects [boundaries] into [size], keeping their real proportions, centred.
/// Each ring (outer edges and holes) becomes one list of points.
List<List<Offset>> projectBoundary(
  List<BoundaryPolygon> boundaries,
  Size size,
) {
  final rings = [
    for (final b in boundaries) ...[b.outer, ...b.holes],
  ].where((ring) => ring.isNotEmpty).toList();
  if (rings.isEmpty || size.isEmpty) return const [];
  final latitudes = [for (final r in rings) ...r.map((p) => p.latitude)];
  // A degree of longitude narrows towards the pole.
  final squash = math.cos(
    (latitudes.reduce(math.min) + latitudes.reduce(math.max)) /
        2 *
        math.pi /
        180,
  );
  final flat = [
    for (final r in rings)
      [for (final p in r) Offset(p.longitude * squash, -p.latitude)],
  ];
  final all = flat.expand((r) => r);
  final left = all.map((p) => p.dx).reduce(math.min);
  final right = all.map((p) => p.dx).reduce(math.max);
  final top = all.map((p) => p.dy).reduce(math.min);
  final bottom = all.map((p) => p.dy).reduce(math.max);
  if (right == left || bottom == top) return const [];
  final scale = math.min(
    size.width / (right - left),
    size.height / (bottom - top),
  );
  final shift = Offset(
    (size.width - (right - left) * scale) / 2,
    (size.height - (bottom - top) * scale) / 2,
  );
  return [
    for (final r in flat)
      [for (final p in r) (p - Offset(left, top)) * scale + shift],
  ];
}

/// The outline of a constituency, filled flat in [colour].
class ConstituencyShape extends StatelessWidget {
  final List<BoundaryPolygon> boundaries;
  final Color colour;

  const ConstituencyShape({
    super.key,
    required this.boundaries,
    required this.colour,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      painter: _ShapePainter(boundaries, colour),
    );
  }
}

class _ShapePainter extends CustomPainter {
  final List<BoundaryPolygon> boundaries;
  final Color colour;

  const _ShapePainter(this.boundaries, this.colour);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..fillType = PathFillType.evenOdd;
    for (final ring in projectBoundary(boundaries, size)) {
      path.addPolygon(ring, true);
    }
    canvas.drawPath(path, Paint()..color = colour);
  }

  @override
  bool shouldRepaint(_ShapePainter old) =>
      old.colour != colour || old.boundaries != boundaries;
}
