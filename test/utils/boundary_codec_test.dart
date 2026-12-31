import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:open_parliament/models/boundary.dart';
import 'package:open_parliament/utils/boundary_codec.dart';
import 'package:open_parliament/utils/geojson_boundaries.dart';

void main() {
  test('round-trips names, holes and negative coordinates', () {
    final decoded = decodeBoundaries(encodeBoundaries(const [
      BoundaryPolygon(
        name: 'Ynys Môn',
        outer: [LatLng(53.1, -4.5), LatLng(53.4, -4.2), LatLng(53.2, -4.0)],
        holes: [
          [LatLng(53.2, -4.3), LatLng(53.25, -4.25), LatLng(53.2, -4.2)],
        ],
      ),
    ])).single;

    expect(decoded.name, 'Ynys Môn');
    expect(decoded.outer.first, const LatLng(53.1, -4.5));
    expect(decoded.outer.last, const LatLng(53.2, -4.0));
    expect(decoded.holes.single[1], const LatLng(53.25, -4.25));
  });

  test('rejects a file that is not boundary data', () {
    expect(
      () => decodeBoundaries(Uint8List.fromList([1, 2, 3, 4])),
      throwsFormatException,
    );
  });

  // Guards the shipped assets: every seat and council must still be there.
  test('bundled files hold every constituency and council', () {
    Set<String> names(String file) => {
          for (final p in decodeBoundaries(
              File('assets/boundaries/$file.bin').readAsBytesSync()))
            p.name,
        };
    expect(names('constituencies'), hasLength(650));
    expect(names('councils'), hasLength(361));
  });

  test('flat simplification drops points on a straight edge', () {
    final ring = Float32List.fromList(
        [0, 0, 50, 0.1, 100, 0, 100, 100, 0, 100, 0, 0]);
    expect(simplifyFlatRing(ring, 1), [0, 0, 100, 0, 100, 100, 0, 100, 0, 0]);
  });
}
