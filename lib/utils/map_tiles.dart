import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

/// OpenStreetMap data served by OpenFreeMap (no API key), in its light
/// "positron" style.
const String mapStyleUrl = 'https://tiles.openfreemap.org/styles/positron';

/// The style split so boundary fills can sit between the ground and the names.
class _MapStyle {
  final Style style;
  final vtr.Theme all;
  final vtr.Theme ground;
  final vtr.Theme labels;
  final TileProviders providers;

  _MapStyle(this.style)
    // Vector tiles only: the style's low-zoom relief imagery adds nothing
    // here, and one failed image fetch would blank the whole tile.
    : providers = TileProviders({
        for (final e in style.providers.tileProviderBySource.entries)
          if (e.value.type == TileProviderType.vector) e.key: e.value,
      }),
      all = _only(style.theme, 'all', (_) => true),
      ground = _only(style.theme, 'ground', (l) => !_isLabel(l)),
      labels = _only(style.theme, 'labels', _isLabel);

  static bool _isLabel(vtr.ThemeLayer layer) =>
      layer.type == vtr.ThemeLayerType.symbol;

  static bool _isRaster(vtr.ThemeLayer layer) =>
      layer.type == vtr.ThemeLayerType.raster;

  static vtr.Theme _only(
    vtr.Theme theme,
    String name,
    bool Function(vtr.ThemeLayer) keep,
  ) => vtr.Theme(
    id: '${theme.id}-$name',
    version: theme.version,
    layers: theme.layers
        .where((l) => !_isRaster(l) && keep(l))
        .toList(growable: false),
  );
}

/// Removes the tiles the previous map library left behind on upgraded installs.
Future<void> deleteOldTileCache() async {
  try {
    final support = await getApplicationSupportDirectory();
    final old = Directory('${support.path}/fmtc');
    if (old.existsSync()) await old.delete(recursive: true);
  } catch (_) {
    // Only reclaims space; nothing depends on it.
  }
}

enum _Part { all, ground, labels }

Future<_MapStyle>? _styleFuture;

/// Read once per launch. A failed read (offline) is retried.
Future<_MapStyle> _loadStyle() =>
    _styleFuture ??= StyleReader(
      uri: mapStyleUrl,
    ).read().then(_MapStyle.new).onError((Object error, StackTrace stack) {
      _styleFuture = null;
      Error.throwWithStackTrace(error, stack);
    });

class _OsmLayer extends StatefulWidget {
  final _Part part;

  const _OsmLayer(this.part);

  @override
  State<_OsmLayer> createState() => _OsmLayerState();
}

class _OsmLayerState extends State<_OsmLayer> {
  _MapStyle? _map;
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // The map tab stays mounted, so a map opened offline has to ask again.
  Future<void> _load() async {
    try {
      final map = await _loadStyle();
      if (mounted) setState(() => _map = map);
    } catch (_) {
      if (mounted) _retry = Timer(const Duration(seconds: 10), _load);
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final map = _map;
    // Boundaries still draw while the basemap loads, or if it never does.
    if (map == null) return const SizedBox.shrink();
    return VectorTileLayer(
      theme: switch (widget.part) {
        _Part.all => map.all,
        _Part.ground => map.ground,
        _Part.labels => map.labels,
      },
      sprites: widget.part == _Part.ground ? null : map.style.sprites,
      tileProviders: map.providers,
      // OpenFreeMap tiles stop at zoom 14; closer zooms scale them up.
      maximumZoom: 18,
    );
  }
}

/// Labelled basemap, used by the small detail maps.
Widget buildMapTileLayer() => const _OsmLayer(_Part.all);

/// Label-free basemap, so coloured boundary fills read cleanly. Pair with
/// [buildMapLabelsLayer] placed *above* the polygon layer.
Widget buildMapGroundLayer() => const _OsmLayer(_Part.ground);

/// Names only, drawn on top of the boundary fills.
Widget buildMapLabelsLayer() => const _OsmLayer(_Part.labels);

/// The credit OpenStreetMap's licence requires on the map itself.
class MapCredit extends StatelessWidget {
  const MapCredit({super.key});

  @override
  Widget build(BuildContext context) => const Align(
    alignment: Alignment.bottomRight,
    child: ColoredBox(
      color: Color(0xD9FFFFFF),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: Text(
          'OpenFreeMap © OpenMapTiles, data © OpenStreetMap contributors\n'
          'Boundaries: ONS, OGL v3. Contains OS data © Crown copyright',
          textAlign: TextAlign.right,
          style: TextStyle(fontSize: 9, color: Color(0xFF333333)),
        ),
      ),
    ),
  );
}
