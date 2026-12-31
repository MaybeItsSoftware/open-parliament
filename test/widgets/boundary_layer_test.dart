import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:open_parliament/models/boundary.dart';
import 'package:open_parliament/viewmodels/constituency_map_viewmodel.dart';
import 'package:open_parliament/widgets/map/boundary_layer.dart';

void main() {
  test('detail rises with zoom', () {
    expect(detailLevelFor(5.3), 0);
    expect(detailLevelFor(8), 1);
    expect(detailLevelFor(10), 2);
    expect(detailLevelFor(15), 3);
  });

  testWidgets('draws and selects areas with holes at every zoom',
      (tester) async {
    const areas = [
      MapArea(
        polygon: BoundaryPolygon(
          name: 'Testshire',
          outer: [
            LatLng(53, -3),
            LatLng(56, -3),
            LatLng(56, 0),
            LatLng(53, 0),
            LatLng(53, -3),
          ],
          holes: [
            [
              LatLng(54, -2),
              LatLng(55, -2),
              LatLng(55, -1),
              LatLng(54, -2),
            ],
          ],
        ),
        fill: Color(0x88FF0000),
        border: Color(0xFFFF0000),
        name: 'Testshire',
        controller: 'Labour',
      ),
    ];
    final controller = MapController();
    await tester.pumpWidget(MaterialApp(
      home: FlutterMap(
        mapController: controller,
        options: const MapOptions(
          initialCenter: LatLng(54.6, -1.5),
          initialZoom: 5.3,
        ),
        children: const [BoundaryLayer(areas: areas, selected: 'Testshire')],
      ),
    ));
    expect(
      find.byType(BoundaryLayer),
      paints..something((method, _) => method == #drawVertices),
    );
    for (final zoom in [8.0, 10.0, 15.0]) {
      controller.move(const LatLng(54.6, -1.5), zoom);
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });
}
