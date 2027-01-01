import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/utils/reader_sections.dart';
import 'package:open_parliament/widgets/party_scrubber.dart';

/// Rows of 1600 page pixels, so 100 each on the strip. The strip is 400 tall
/// and one row is on screen. Subjects start on rows 0 and 2, a vote on row 13.
class _Harness {
  _Harness({this.rows = 20});

  final int rows;
  final view = ValueNotifier<ScrubView>((top: 0, bottom: 1));
  final scrolling = ValueNotifier(false);
  final pageScrolls = ValueNotifier(0);
  late final starts = ValueNotifier<List<double>>([
    for (var i = 0; i <= rows; i++) i * 1600.0,
  ]);
  final scrubbed = <double>[];
  final jumped = <int>[];

  void read(double top) => view.value = (top: top, bottom: top + 1);

  Widget build() => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topRight,
        child: SizedBox(
          width: PartyScrubber.width,
          height: 400,
          child: ValueListenableBuilder<List<double>>(
            valueListenable: starts,
            builder:
                (context, value, _) => PartyScrubber(
                  colors: [
                    for (var i = 0; i < rows; i++)
                      i.isEven ? Colors.red : Colors.blue,
                  ],
                  starts: value,
                  sections: [
                    const ReaderSection(
                      row: 0,
                      title: 'Buses',
                      kind: SectionKind.heading,
                    ),
                    if (rows > 2)
                      const ReaderSection(
                        row: 2,
                        title: 'Trains',
                        kind: SectionKind.heading,
                      ),
                    if (rows > 13)
                      const ReaderSection(
                        row: 13,
                        title: 'Vote',
                        kind: SectionKind.division,
                      ),
                  ],
                  view: view,
                  scrolling: scrolling,
                  pageScrolls: pageScrolls,
                  detailFor: (row) => 'Speaker $row',
                  onScrub: (at) {
                    scrubbed.add(at);
                    read(at);
                  },
                  onJump: (row) {
                    jumped.add(row);
                    read(row.toDouble());
                  },
                ),
          ),
        ),
      ),
    ),
  );
}

Finder get _paint => find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is ScrubberPainter,
);

ScrubberPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(_paint).painter! as ScrubberPainter;

double _offset(WidgetTester tester) =>
    tester
        .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
        .controller!
        .offset;

Offset _at(WidgetTester tester, double y) =>
    tester.getTopLeft(find.byType(PartyScrubber)) + Offset(30, y);

Future<_Harness> _pump(WidgetTester tester, {int rows = 20}) async {
  final h = _Harness(rows: rows);
  await tester.pumpWidget(h.build());
  await tester.pumpAndSettle();
  return h;
}

/// Presses at [y] until the hold takes.
Future<TestGesture> _hold(WidgetTester tester, double y) async {
  final finger = await tester.startGesture(_at(tester, y));
  await tester.pump(PartyScrubber.hold + const Duration(milliseconds: 50));
  return finger;
}

void main() {
  testWidgets('is as long as the debate needs, never squeezed or stretched', (
    tester,
  ) async {
    await _pump(tester);
    expect(tester.getSize(_paint).height, 2000);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(tester, rows: 3);
    expect(tester.getSize(_paint).height, 300);
  });

  testWidgets('moves along by itself as the page is read', (tester) async {
    final h = await _pump(tester);
    h.read(0.1);
    await tester.pump();
    expect(_offset(tester), closeTo(10, 0.01));

    // A jump is glided over, not snapped to.
    h.read(8);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_offset(tester), inExclusiveRange(10, 800));
    await tester.pumpAndSettle();
    expect(_offset(tester), closeTo(800, 0.01));

    // At the end it stops, and the place being read moves down it instead.
    h.read(19);
    await tester.pumpAndSettle();
    expect(_offset(tester), 1600);
  });

  testWidgets('scrolls on its own until the page is scrolled again', (
    tester,
  ) async {
    final h = await _pump(tester);
    await tester.fling(
      find.byType(PartyScrubber),
      const Offset(0, -200),
      1500,
    );
    await tester.pumpAndSettle();
    final away = _offset(tester);
    expect(away, greaterThan(200));
    expect(h.scrubbed, isEmpty);
    expect(h.jumped, isEmpty);

    // The page settling its measurements does not call it back.
    h.read(0.05);
    await tester.pumpAndSettle();
    expect(_offset(tester), away);

    h.pageScrolls.value++;
    await tester.pumpAndSettle();
    expect(_offset(tester), closeTo(5, 0.01));
    h.read(3);
    await tester.pumpAndSettle();
    expect(_offset(tester), closeTo(300, 0.01));
  });

  testWidgets('a tap goes to the speech there, or to a mark beside it', (
    tester,
  ) async {
    final h = await _pump(tester);
    await tester.tapAt(_at(tester, 350));
    await tester.pumpAndSettle();
    expect(h.jumped, [3]);
    // It goes on following, so the speech tapped is now at the top.
    expect(_offset(tester), closeTo(300, 0.01));

    // 5 below the mark on row 2 would be the same; 6 above the next row.
    await tester.drag(find.byType(PartyScrubber), const Offset(0, 120));
    await tester.pumpAndSettle();
    await tester.tapAt(_at(tester, 205 - _offset(tester)));
    await tester.pumpAndSettle();
    expect(h.jumped, [3, 2]);
  });

  testWidgets('a tap that stops a flick does not jump', (tester) async {
    final h = await _pump(tester);
    await tester.fling(find.byType(PartyScrubber), const Offset(0, -200), 2000);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(_at(tester, 100));
    await tester.pumpAndSettle();
    expect(h.jumped, isEmpty);

    await tester.tapAt(_at(tester, 100));
    await tester.pumpAndSettle();
    expect(h.jumped, hasLength(1));
  });

  testWidgets('reads out what is under a finger', (tester) async {
    await _pump(tester);
    final finger = await tester.startGesture(_at(tester, 150));
    await tester.pump();
    expect(find.text('Buses'), findsOneWidget);
    expect(find.text('Speaker 1'), findsOneWidget);
    // The next mark, to aim at.
    expect(find.text('Trains'), findsOneWidget);
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.text('Speaker 1'), findsNothing);
  });

  testWidgets('press and hold takes the page, catching on marks', (
    tester,
  ) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    final h = await _pump(tester);
    final finger = await _hold(tester, 100);
    // Holding alone moves nothing.
    expect(h.scrubbed, isEmpty);

    await finger.moveTo(_at(tester, 150));
    await tester.pump();
    expect(h.scrubbed.last, closeTo(1.5, 0.001));
    // The strip stays still under the finger.
    expect(_offset(tester), 0);

    haptics.clear();
    await finger.moveTo(_at(tester, 196));
    await tester.pump();
    await finger.moveTo(_at(tester, 203));
    await tester.pump();
    expect(h.jumped, [2]);
    expect(haptics, ['HapticFeedbackType.selectionClick']);

    await finger.moveTo(_at(tester, 250));
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();
    // Let go, it follows again.
    expect(_offset(tester), closeTo(250, 0.01));
  });

  testWidgets('a hold without a drag keeps the place looked at', (
    tester,
  ) async {
    final h = await _pump(tester);
    await tester.drag(find.byType(PartyScrubber), const Offset(0, -300));
    await tester.pumpAndSettle();
    final away = _offset(tester);
    final finger = await _hold(tester, 200);
    await finger.up();
    await tester.pumpAndSettle();
    expect(_offset(tester), away);
    expect(h.scrubbed, isEmpty);
    expect(h.jumped, isEmpty);
  });

  testWidgets('a held finger near the end moves the strip along', (
    tester,
  ) async {
    final h = await _pump(tester);
    final finger = await _hold(tester, 200);
    await finger.moveTo(_at(tester, 395));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(_offset(tester), greaterThan(300));
    expect(h.scrubbed.last, greaterThan(7));
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('holds its layout while rows are being measured', (tester) async {
    final h = await _pump(tester);
    h.read(5);
    h.scrolling.value = true;
    await tester.pumpAndSettle();
    final before = h.starts.value;
    // The first row turns out to be twice the height guessed.
    h.starts.value = [0, for (var i = 1; i <= 20; i++) (i + 1) * 1600.0];
    await tester.pump();
    expect(_painter(tester).starts, before);
    expect(_offset(tester), closeTo(500, 0.01));

    h.scrolling.value = false;
    await tester.pump();
    expect(_painter(tester).starts, h.starts.value);
    // The place being read has not moved on screen.
    expect(_offset(tester), closeTo(600, 0.01));
  });

  testWidgets('keeps what was scrolled to still as rows are measured', (
    tester,
  ) async {
    final h = await _pump(tester);
    await tester.drag(find.byType(PartyScrubber), const Offset(0, -300));
    await tester.pumpAndSettle();
    final away = _offset(tester);
    h.starts.value = [0, for (var i = 1; i <= 20; i++) (i + 1) * 1600.0];
    await tester.pumpAndSettle();
    expect(_offset(tester), closeTo(away + 100, 0.01));
  });

  testWidgets('is slim at rest and grows while scrolling or touched', (
    tester,
  ) async {
    final h = await _pump(tester);
    expect(_painter(tester).barWidth, PartyScrubber.restWidth);
    h.scrolling.value = true;
    await tester.pumpAndSettle();
    expect(_painter(tester).barWidth, PartyScrubber.activeWidth);
    h.scrolling.value = false;
    await tester.pumpAndSettle();
    expect(_painter(tester).barWidth, PartyScrubber.restWidth);
    final finger = await tester.startGesture(_at(tester, 50));
    await tester.pumpAndSettle();
    expect(_painter(tester).barWidth, PartyScrubber.activeWidth);
    await finger.up();
    await tester.pumpAndSettle();
    expect(_painter(tester).barWidth, PartyScrubber.restWidth);
  });

  testWidgets('is absent when the whole debate fits', (tester) async {
    final h = _Harness()..view.value = (top: 0, bottom: 20);
    await tester.pumpWidget(h.build());
    expect(find.bySemanticsLabel('Position in debate'), findsNothing);
  });
}
