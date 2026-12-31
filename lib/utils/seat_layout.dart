import 'dart:math' as math;
import 'dart:ui';

/// Where every seat sits in a chamber drawn from above with the chair at the
/// top: government on the left, everyone else on the right, both filling row by
/// row out from the aisle, and crossbenchers (Lords) across the far end.
class ChamberPlan {
  /// The side of one seat including its gap.
  final double cell;
  final int columns;
  final Size size;

  /// Top left of each seat square, in the order the members were counted.
  final List<Offset> government;
  final List<Offset> opposition;
  final List<Offset> crossbench;

  const ChamberPlan({
    required this.cell,
    required this.columns,
    required this.size,
    required this.government,
    required this.opposition,
    required this.crossbench,
  });

  double get seat => cell * 6 / 7;
}

const chamberAisle = 30.0;

/// The plan with the largest seats that fits [width] by [height].
ChamberPlan planChamber({
  required int government,
  required int opposition,
  int crossbench = 0,
  required double width,
  required double height,
}) {
  var columns = 1;
  var cell = 0.0;
  for (var c = 4; c <= 30; c++) {
    final benches = math.max(
      (government / c).ceil(),
      (opposition / c).ceil(),
    );
    final cross = crossbench == 0 ? 0 : 1 + (crossbench / (2 * c)).ceil();
    final rows = math.max(1, benches + cross);
    final fit = math.min(
      16.0,
      math.min((width - chamberAisle) / (2 * c), height / rows),
    );
    if (fit > cell) {
      cell = fit;
      columns = c;
    }
  }

  final gap = cell / 7;
  // The aisle runs down the middle of [width].
  final leftEdge = (width - chamberAisle) / 2;
  final rightEdge = (width + chamberAisle) / 2;
  final benchRows = math.max(
    (government / columns).ceil(),
    (opposition / columns).ceil(),
  );

  Offset left(int i) => Offset(
    leftEdge - (i % columns + 1) * cell + gap,
    (i ~/ columns) * cell,
  );
  Offset right(int i) =>
      Offset(rightEdge + (i % columns) * cell, (i ~/ columns) * cell);
  final crossStart = width / 2 - columns * cell;
  Offset cross(int i) => Offset(
    crossStart + (i % (2 * columns)) * cell,
    (benchRows + 1 + i ~/ (2 * columns)) * cell,
  );

  final crossRows =
      crossbench == 0 ? 0 : 1 + (crossbench / (2 * columns)).ceil();
  return ChamberPlan(
    cell: cell,
    columns: columns,
    size: Size(width, (benchRows + crossRows) * cell),
    government: [for (var i = 0; i < government; i++) left(i)],
    opposition: [for (var i = 0; i < opposition; i++) right(i)],
    crossbench: [for (var i = 0; i < crossbench; i++) cross(i)],
  );
}
