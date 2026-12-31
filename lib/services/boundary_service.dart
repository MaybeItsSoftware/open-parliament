import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/boundary.dart';
import '../utils/boundary_codec.dart';

enum BoundaryType { constituency, council }

/// The boundary polygons bundled with the app. They only change at a boundary
/// review, so there is nothing to download and the map works offline; rebuild
/// them with `tool/build_boundaries.dart`.
class BoundaryService {
  final AssetBundle? _bundle;
  final Map<BoundaryType, Future<List<BoundaryPolygon>>> _loaded = {};

  BoundaryService({AssetBundle? bundle}) : _bundle = bundle;

  Future<List<BoundaryPolygon>> loadBoundaries(BoundaryType type) {
    return _loaded[type] ??= _read(type).onError((Object error, StackTrace s) {
      _loaded.remove(type);
      Error.throwWithStackTrace(error, s);
    });
  }

  Future<List<BoundaryPolygon>> _read(BoundaryType type) async {
    final data = await (_bundle ?? rootBundle).load(switch (type) {
      BoundaryType.constituency => 'assets/boundaries/constituencies.bin',
      BoundaryType.council => 'assets/boundaries/councils.bin',
    });
    // Off the UI isolate: a few hundred thousand points.
    return compute(
      decodeBoundaries,
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }

  /// The outline of the constituency named [name]; empty if none matches.
  Future<List<BoundaryPolygon>> loadConstituencyBoundary(String name) async {
    final key = name.trim().toLowerCase();
    final all = await loadBoundaries(BoundaryType.constituency);
    return [
      for (final polygon in all)
        if (polygon.name.toLowerCase() == key) polygon,
    ];
  }

  /// Removes the downloaded GeoJSON that earlier versions kept (tens of MB).
  static Future<void> deleteOldCache() async {
    try {
      final support = await getApplicationSupportDirectory();
      final old = Directory(p.join(support.path, 'boundary_cache'));
      if (old.existsSync()) await old.delete(recursive: true);
    } catch (_) {
      // Only reclaims space; nothing depends on it.
    }
  }
}
