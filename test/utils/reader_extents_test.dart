import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/utils/reader_extents.dart';

void main() {
  test('finds the row and the depth into it', () {
    final extents = ReaderExtents([100, 1000, 50]);
    expect(extents.total, 1150);
    expect(extents.locate(0), (0, 0.0));
    expect(extents.locate(600), (1, 500.0));
    expect(extents.locate(1100), (2, 0.0));
  });

  test('measured heights replace estimates and correct the rest', () {
    final extents = ReaderExtents([100, 100, 100]);
    extents.measure(0, 200);
    expect(extents.starts, [0, 200, 400, 600]);
    extents.measure(1, 200);
    extents.measure(2, 50);
    expect(extents.starts, [0, 200, 400, 450]);
  });

  test('turns row positions into fractions of the height and back', () {
    const starts = <double>[0, 100, 400, 500];
    expect(fractionOfRow(starts, 1.5), 0.5);
    expect(rowAtFraction(starts, 0.5), 1.5);
    expect(fractionOfRow(starts, 3), 1);
    expect(rowAtFraction(starts, 1), 3);
  });
}
