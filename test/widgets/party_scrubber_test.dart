import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/utils/reader_sections.dart';
import 'package:open_parliament/widgets/party_scrubber.dart';

/// Four equal rows on a 400 tall bar, a quarter of them on screen. Subjects
/// start on rows 0 and 2, a vote on row 3.
class _Harness {
  final view = ValueNotifier<ScrubView>((top: 0, bottom: 1));
  final scrolling = ValueNotifier(false);
  final starts = ValueNotifier<List<double>>([0, 1, 2, 3, 4]);
  final scrubbed = <double>[];
  final jumped = <int>[];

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
                  colors: const [
                    Colors.red,
                    Colors.blue,
                    Colors.red,
                    Colors.blue,
                  ],
                  starts: value,
                  sections: const [
                    ReaderSection(
                      row: 0,
                      title: 'Buses',
                      kind: SectionKind.heading,
                    ),
                    ReaderSection(
                      row: 2,
                      title: 'Trains',
                      kind: SectionKind.heading,
                    ),
                    ReaderSection(
                      row: 3,
                      title: 'Vote',
                      kind: SectionKind.division,
                    ),
                  ],
                  view: view,
                  scrolling: scrolling,
                  detailFor: (row) => 'Speaker $row, 11:0$row',
                  onScrub: (at) {
                    scrubbed.add(at);
                    view.value = (top: at, bottom: at + 1);
                  },
                  onJump: (row) {
                    jumped.add(row);
                    view.value = (top: row + 0.0, bottom: row + 1.0);
                  },
                ),
          ),
        ),
      ),
    ),
  );
}

ScrubberPainter _painter(WidgetTester tester) =>
    tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<ScrubberPainter>()
        .single;

Offset _at(WidgetTester tester, double y) =>
    tester.getTopLeft(find.byType(PartyScrubber)) + Offset(22, y);

void main() {
  testWidgets('moves freely and reads out the section and its neighbours', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.build());
    // Handle is 100 tall; taken by its middle and pulled 130 down.
    final drag = await tester.startGesture(_at(tester, 50));
    await drag.moveBy(const Offset(0, 30));
    await drag.moveBy(const Offset(0, 100));
    await tester.pump();
    expect(h.scrubbed.last, closeTo(1.3, 0.001));
    expect(find.text('Buses'), findsOneWidget);
    expect(find.text('Speaker 1, 11:01'), findsOneWidget);
    // The next mark, to aim at.
    expect(find.text('Trains'), findsOneWidget);
    await drag.up();
    await tester.pump();
    expect(find.text('Speaker 1, 11:01'), findsNothing);
  });

  testWidgets('catches on a mark with one light tap, then lets go', (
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
    final h = _Harness();
    await tester.pumpWidget(h.build());
    final drag = await tester.startGesture(_at(tester, 50));
    await drag.moveBy(const Offset(0, 30));
    // 4 short of the mark half way down.
    await drag.moveBy(const Offset(0, 166));
    await tester.pump();
    expect(h.jumped, [2]);
    await drag.moveBy(const Offset(0, 6));
    await tester.pump();
    expect(h.jumped, [2]);
    expect(haptics, ['HapticFeedbackType.selectionClick']);
    await drag.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(h.scrubbed.last, closeTo(2.22, 0.001));
    await drag.up();
  });

  testWidgets('a tap near a mark goes to its start', (tester) async {
    final h = _Harness();
    await tester.pumpWidget(h.build());
    await tester.tapAt(_at(tester, 312));
    await tester.pump();
    expect(h.jumped, [3]);
    expect(h.scrubbed, isEmpty);
  });

  testWidgets('holds its layout while rows are being measured', (tester) async {
    final h = _Harness();
    await tester.pumpWidget(h.build());
    h.scrolling.value = true;
    await tester.pump();
    h.starts.value = [0, 5, 6, 7, 8];
    await tester.pump();
    expect(_painter(tester).starts, [0, 1, 2, 3, 4]);
    h.scrolling.value = false;
    await tester.pumpAndSettle();
    expect(_painter(tester).starts, [0, 5, 6, 7, 8]);
  });

  testWidgets('is slim at rest and grows while scrolling or touched', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.build());
    expect(_painter(tester).barWidth, PartyScrubber.restWidth);
    h.scrolling.value = true;
    await tester.pumpAndSettle();
    expect(_painter(tester).barWidth, PartyScrubber.activeWidth);
    h.scrolling.value = false;
    await tester.pumpAndSettle();
    expect(_painter(tester).barWidth, PartyScrubber.restWidth);
    final drag = await tester.startGesture(_at(tester, 50));
    await drag.moveBy(const Offset(0, 40));
    await tester.pumpAndSettle();
    expect(_painter(tester).barWidth, PartyScrubber.activeWidth);
    await drag.up();
  });

  testWidgets('is absent when the whole debate fits', (tester) async {
    final h = _Harness()..view.value = (top: 0, bottom: 4);
    await tester.pumpWidget(h.build());
    expect(find.bySemanticsLabel('Position in debate'), findsNothing);
  });
}
