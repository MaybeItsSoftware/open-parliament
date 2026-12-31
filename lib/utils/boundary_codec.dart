import 'dart:convert';
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

import '../models/boundary.dart';

/// The compact form the national boundaries ship in: names, then each ring as
/// zigzag-varint steps in units of 1e-5 degrees (about a metre). A tenth of the
/// size of the GeoJSON it is built from, and far quicker to read.
///
/// Built by `tool/build_boundaries.dart`.
const List<int> _magic = [0x4F, 0x50, 0x42, 0x31]; // "OPB1"
const double _unitsPerDegree = 1e5;

Uint8List encodeBoundaries(List<BoundaryPolygon> polygons) {
  final out = BytesBuilder();
  void unsigned(int value) {
    while (value >= 0x80) {
      out.addByte((value & 0x7F) | 0x80);
      value >>= 7;
    }
    out.addByte(value);
  }

  void signed(int value) => unsigned(value >= 0 ? value << 1 : (-value << 1) - 1);

  out.add(_magic);
  unsigned(polygons.length);
  for (final polygon in polygons) {
    final name = utf8.encode(polygon.name);
    unsigned(name.length);
    out.add(name);
    final rings = [polygon.outer, ...polygon.holes];
    unsigned(rings.length);
    for (final ring in rings) {
      unsigned(ring.length);
      var lat = 0, lon = 0;
      for (final point in ring) {
        final nextLon = (point.longitude * _unitsPerDegree).round();
        final nextLat = (point.latitude * _unitsPerDegree).round();
        signed(nextLon - lon);
        signed(nextLat - lat);
        lon = nextLon;
        lat = nextLat;
      }
    }
  }
  return out.takeBytes();
}

/// Top-level so it can run in a background isolate via `compute`.
List<BoundaryPolygon> decodeBoundaries(Uint8List bytes) {
  var at = 0;
  int unsigned() {
    var value = 0, shift = 0;
    while (true) {
      if (at >= bytes.length) {
        throw const FormatException('Boundary data is truncated.');
      }
      final byte = bytes[at++];
      value |= (byte & 0x7F) << shift;
      if (byte < 0x80) return value;
      shift += 7;
    }
  }

  int signed() {
    final value = unsigned();
    return value.isEven ? value >> 1 : -((value + 1) >> 1);
  }

  for (final byte in _magic) {
    if (at >= bytes.length || bytes[at++] != byte) {
      throw const FormatException('Not a boundary file.');
    }
  }
  return List.generate(unsigned(), (_) {
    final length = unsigned();
    final name = utf8.decode(Uint8List.sublistView(bytes, at, at + length));
    at += length;
    final rings = List.generate(unsigned(), (_) {
      var lat = 0, lon = 0;
      return List.generate(unsigned(), (_) {
        lon += signed();
        lat += signed();
        return LatLng(lat / _unitsPerDegree, lon / _unitsPerDegree);
      }, growable: false);
    });
    return BoundaryPolygon(
      name: name,
      outer: rings.first,
      holes: rings.sublist(1),
    );
  });
}
