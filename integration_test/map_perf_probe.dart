// Frame timings for the national map: load, pan, zoom and tap. Not run in CI.
//
// A plain entrypoint rather than a widget test, so that errors the tile library
// throws while zooming are logged instead of ending the run:
//
//   flutter run --profile -d <device> -t integration_test/map_perf_probe.dart
//
// Results are printed as lines starting "PERF".
// ignore_for_file: avoid_print
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import 'package:open_parliament/services/parliamentary_data_service.dart';
import 'package:open_parliament/views/constituency_map_view.dart';

Future<void> _measure(String label, Future<void> Function() body) async {
  final frames = <FrameTiming>[];
  void add(List<FrameTiming> t) => frames.addAll(t);
  SchedulerBinding.instance.addTimingsCallback(add);
  await body();
  // Timings are delivered in batches, up to 100 ms late in profile mode.
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  SchedulerBinding.instance.removeTimingsCallback(add);
  if (frames.isEmpty) {
    print('PERF $label: no frames');
    return;
  }
  String stats(Duration Function(FrameTiming) of) {
    final ms = frames.map((f) => of(f).inMicroseconds / 1000).toList()..sort();
    final avg = ms.reduce((a, b) => a + b) / ms.length;
    double p(double q) => ms[(ms.length * q).floor().clamp(0, ms.length - 1)];
    return 'avg ${avg.toStringAsFixed(1)} p90 ${p(0.9).toStringAsFixed(1)} '
        'worst ${ms.last.toStringAsFixed(1)}';
  }

  final slow = frames
      .where((f) =>
          f.buildDuration.inMicroseconds > 16700 ||
          f.rasterDuration.inMicroseconds > 16700)
      .length;
  print('PERF $label: ${frames.length} frames, $slow over 16.7ms | '
      'ui ${stats((f) => f.buildDuration)} | '
      'raster ${stats((f) => f.rasterDuration)}');
}

Future<void> _waitForMap(LiveWidgetController tester) async {
  final sw = Stopwatch()..start();
  while (find.byType(FlutterMap).evaluate().isEmpty ||
      find.byType(CircularProgressIndicator).evaluate().isNotEmpty) {
    if (sw.elapsed > const Duration(minutes: 5)) throw StateError('map never loaded');
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _settle(LiveWidgetController tester, [int seconds = 6]) async {
  for (var i = 0; i < seconds * 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<void> _pan(LiveWidgetController tester) async {
  final map = find.byType(FlutterMap);
  for (var round = 0; round < 2; round++) {
    for (final move in const [
      Offset(-140, -90),
      Offset(120, 60),
      Offset(0, 140),
      Offset(-80, -120),
    ]) {
      await tester.timedDrag(map, move, const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

Future<void> _zoom(LiveWidgetController tester) async {
  final center = tester.getCenter(find.byType(FlutterMap));
  Future<void> pinch(double from, double to) async {
    final a = await tester.startGesture(center - Offset(from, 0), pointer: 7);
    final b = await tester.startGesture(center + Offset(from, 0), pointer: 8);
    for (var i = 1; i <= 60; i++) {
      final d = from + (to - from) * i / 60;
      await a.moveTo(center - Offset(d, 0));
      await b.moveTo(center + Offset(d, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pump(const Duration(milliseconds: 500));
  }

  await pinch(30, 150);
  await pinch(30, 150);
  await pinch(150, 30);
  await pinch(150, 30);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final service = ParliamentaryDataService();
  final loadWatch = Stopwatch()..start();
  runApp(
    Provider<ParliamentaryDataService>.value(
      value: service,
      child: const MaterialApp(home: ConstituencyMapView()),
    ),
  );
  final tester = LiveWidgetController(WidgetsBinding.instance);
  await WidgetsBinding.instance.endOfFrame;
  await _measure('load', () async {
    await _waitForMap(tester);
    print('PERF constituencies ready in ${loadWatch.elapsedMilliseconds}ms');
    await _settle(tester, 2);
  });
  await _settle(tester);

  await _measure('constituency pan', () => _pan(tester));
  await _settle(tester, 3);
  await _measure('constituency zoom', () => _zoom(tester));

  // Zoomed into London, where the seats are smallest and densest.
  final controller =
      tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
  controller.move(const LatLng(51.5, -0.12), 9.5);
  await _settle(tester);
  await _measure('london pan', () => _pan(tester));

  controller.move(const LatLng(54.6, -3.4), 5.3);
  await _settle(tester, 3);
  await _measure('tap to select', () async {
    await tester.tapAt(
        tester.getCenter(find.byType(FlutterMap)) + const Offset(30, 90));
    await _settle(tester, 2);
  });
  final close = find.byIcon(Icons.close);
  if (close.evaluate().isNotEmpty) await tester.tap(close.last);
  await _settle(tester, 2);

  final councilWatch = Stopwatch()..start();
  await _measure('council load', () async {
    await tester.tap(find.text('Councils'));
    await tester.pump(const Duration(milliseconds: 50));
    await _waitForMap(tester);
    print('PERF councils ready in ${councilWatch.elapsedMilliseconds}ms');
    await _settle(tester, 2);
  });
  controller.move(const LatLng(54.6, -3.4), 5.3);
  await _settle(tester);
  await _measure('council pan', () => _pan(tester));
  print('PERF done');
}
