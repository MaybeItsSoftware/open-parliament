import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/utils/seat_layout.dart';

void main() {
  test('a full Commons fits, government left of opposition', () {
    final plan = planChamber(
      government: 405,
      opposition: 244,
      width: 336,
      height: 524,
    );
    expect(plan.columns, 11);
    expect(plan.government, hasLength(405));
    expect(plan.opposition, hasLength(244));
    for (final p in plan.government) {
      expect(p.dx, greaterThanOrEqualTo(0));
      expect(p.dx + plan.seat, lessThan(168));
      expect(p.dy + plan.seat, lessThanOrEqualTo(524));
    }
    for (final p in plan.opposition) {
      expect(p.dx, greaterThan(168));
      expect(p.dx + plan.seat, lessThanOrEqualTo(336));
    }
    expect({...plan.government, ...plan.opposition}, hasLength(649));
  });

  test('crossbenchers sit below the two sides', () {
    final plan = planChamber(
      government: 200,
      opposition: 400,
      crossbench: 180,
      width: 336,
      height: 524,
    );
    final lowest = plan.opposition.last.dy;
    for (final p in plan.crossbench) {
      expect(p.dy, greaterThan(lowest));
      expect(p.dx, greaterThanOrEqualTo(0));
      expect(p.dy + plan.seat, lessThanOrEqualTo(524));
    }
  });

  test('an empty chamber has no seats', () {
    final plan = planChamber(
      government: 0,
      opposition: 0,
      width: 336,
      height: 524,
    );
    expect(plan.government, isEmpty);
    expect(plan.size.height, 0);
  });
}
