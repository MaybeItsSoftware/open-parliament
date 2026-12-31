// Rebuilds the boundary files bundled in assets/boundaries/ from the Office for
// National Statistics Open Geography Portal. Only needed after a boundary
// review:
//
//   dart run tool/build_boundaries.dart
//
// Pass two GeoJSON files (constituencies, councils) to skip the download.
// Source: Office for National Statistics, Open Government Licence v3.0.
// Contains OS data © Crown copyright and database right.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:open_parliament/models/boundary.dart';
import 'package:open_parliament/utils/boundary_codec.dart';
import 'package:open_parliament/utils/geojson_boundaries.dart';

const _gateway =
    'https://services1.arcgis.com/ESMARspQHYMw9BZ9/arcgis/rest/services';
const _constituencies =
    '$_gateway/Westminster_Parliamentary_Constituencies_July_2024_Boundaries_UK_BFE/FeatureServer/0';
const _councils =
    '$_gateway/Local_Authority_Districts_December_2024_Boundaries_UK_BFC/FeatureServer/0';

/// About 55 m and 110 m.
const _constituencyTolerance = 0.0005;
const _councilTolerance = 0.001;

/// Rings smaller than this (square degrees, roughly 100 m across) are skerries
/// that cannot be seen or tapped.
const _minimumRingArea = 1.5e-6;

Future<void> main(List<String> args) async {
  await _build(
    'assets/boundaries/constituencies.bin',
    args.length == 2
        ? await File(args[0]).readAsString()
        : await _download(_constituencies, 'PCON24CD,PCON24NM'),
    'PCON24NM',
    _constituencyTolerance,
  );
  await _build(
    'assets/boundaries/councils.bin',
    args.length == 2
        ? await File(args[1]).readAsString()
        : await _download(_councils, 'LAD24CD,LAD24NM'),
    'LAD24NM',
    _councilTolerance,
  );
}

Future<void> _build(
  String path,
  String geoJson,
  String nameKey,
  double tolerance,
) async {
  final all = parseGeoJsonString(
    GeoJsonParseRequest(geoJson, nameKey, simplifyTolerance: tolerance),
  );
  // An area never loses its largest piece, however small.
  final largest = <String, BoundaryPolygon>{};
  for (final polygon in all) {
    final best = largest[polygon.name];
    if (best == null || _area(polygon) > _area(best)) {
      largest[polygon.name] = polygon;
    }
  }
  final kept = [
    for (final polygon in all)
      if (_area(polygon) >= _minimumRingArea ||
          identical(largest[polygon.name], polygon))
        polygon,
  ];
  final bytes = encodeBoundaries(kept);
  await File(path).create(recursive: true);
  await File(path).writeAsBytes(bytes);
  final points = kept.fold(0, (sum, p) => sum + p.outer.length);
  print('$path: ${largest.length} areas, ${kept.length} polygons, '
      '$points outline points, ${bytes.length ~/ 1024} KB');
}

double _area(BoundaryPolygon polygon) {
  final ring = polygon.outer;
  var sum = 0.0;
  for (var i = 0; i < ring.length; i++) {
    final a = ring[i], b = ring[(i + 1) % ring.length];
    sum += a.longitude * b.latitude - b.longitude * a.latitude;
  }
  return sum.abs() / 2;
}

/// Pages through a layer. Island-heavy seats take the server a while.
Future<String> _download(String layer, String fields) async {
  final features = <dynamic>[];
  while (true) {
    final uri = Uri.parse('$layer/query').replace(queryParameters: {
      'where': '1=1',
      'outFields': fields,
      'orderByFields': fields.split(',').first,
      'resultOffset': '${features.length}',
      'resultRecordCount': '50',
      'maxAllowableOffset': '$_constituencyTolerance',
      'geometryPrecision': '5',
      'outSR': '4326',
      'f': 'geojson',
    });
    final response = await http.get(uri).timeout(const Duration(minutes: 3));
    if (response.statusCode != 200) {
      throw HttpException('${response.statusCode}', uri: uri);
    }
    final page = (jsonDecode(response.body) as Map)['features'] as List;
    if (page.isEmpty) break;
    features.addAll(page);
    print('${features.length} features');
  }
  return jsonEncode({'type': 'FeatureCollection', 'features': features});
}
