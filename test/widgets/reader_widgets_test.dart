import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:open_parliament/models/speech.dart';
import 'package:open_parliament/services/parliamentary_data_service.dart';
import 'package:open_parliament/services/theme_service.dart';
import 'package:open_parliament/utils/speech_normaliser.dart';
import 'package:open_parliament/views/transcript_view.dart';
import 'package:open_parliament/widgets/party_scrubber.dart';
import 'package:open_parliament/widgets/pmqs.dart';
import 'package:open_parliament/widgets/speech_block.dart';
import 'package:open_parliament/widgets/speech_block/order_row.dart';
import 'package:open_parliament/widgets/speech_block/procedural_card.dart';

import '../support/reader_fake_service.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('a deferred division renders as a vote with a button', (
    tester,
  ) async {
    int? asked;
    final division = speechOf(
      'v',
      'd',
      text: '162|0|104|357|Regulations be approved.|'
          'Question accordingly negatived.||0|0',
      itemType: 'Division',
    );
    expect(division.isDivision, isTrue);
    await tester.pumpWidget(
      _host(SpeechBlock(speech: division, onSeeVotes: (n) => asked = n)),
    );
    expect(find.text('The House voted: defeated'), findsOneWidget);
    expect(find.text('Ayes 104'), findsOneWidget);
    expect(find.text('Noes 357'), findsOneWidget);
    await tester.tap(find.text('See how MPs voted'));
    expect(asked, 162);
  });

  testWidgets('the Speaker calling order is a compact row', (tester) async {
    final order = speechOf(
      'o',
      'd',
      name: 'Mr Speaker',
      text: 'Order. That applies to both sides.',
    );
    await tester.pumpWidget(_host(SpeechBlock(speech: order)));
    expect(find.byType(OrderRow), findsOneWidget);

    final other = speechOf('p', 'd', name: 'A Member', text: 'Order. No.');
    expect(OrderRow.matches(other, null), isFalse);
  });

  testWidgets('a follow-on paragraph repeats no name and is not a notice',
      (tester) async {
    final first = speechOf('a', 'd', name: 'A Member', text: 'First point.');
    final next = speechOf('b', 'd', name: '', text: 'Second point.')
        .attributedAs(first, isContinuation: true);
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            SpeechBlock(speech: first, continuesBelow: true),
            SpeechBlock(speech: next),
          ],
        ),
      ),
    );
    expect(find.text('A Member'), findsOneWidget);
    expect(find.text('Second point.'), findsOneWidget);
    expect(find.byType(ProceduralCard), findsNothing);
    expect(
      tester.getTopLeft(find.text('Second point.')).dx,
      tester.getTopLeft(find.text('First point.')).dx,
    );
  });

  testWidgets('"Asked by" is not prefixed with "Moved by"', (tester) async {
    const row = Speech(
      id: 'q',
      debateId: 'd',
      debateTitle: 'A question',
      hrsTag: 'hs_TabledBy',
      memberName: '',
      attributedTo: '',
      speechText: 'Asked by',
      orderIndex: 0,
    );
    await tester.pumpWidget(_host(const SpeechBlock(speech: row)));
    expect(find.text('Asked by'), findsOneWidget);
  });

  testWidgets('the scrubber moves in proportion and names the speaker', (
    tester,
  ) async {
    final asked = <double>[];
    final view = ValueNotifier<ScrubView>((top: 0, extent: 0.2));
    await tester.pumpWidget(
      _host(
        Align(
          alignment: Alignment.topRight,
          child: SizedBox(
            width: PartyScrubber.width,
            height: 400,
            child: PartyScrubber(
              colors: const [Colors.red, Colors.blue],
              weights: const [3, 1],
              view: view,
              labelFor: (i) => 'Speaker $i',
              onScrub: (top) {
                asked.add(top);
                view.value = (top: top, extent: 0.2);
              },
            ),
          ),
        ),
      ),
    );
    final top = tester.getTopLeft(find.byType(PartyScrubber));
    // The handle is 80 of 400 tall. Taken by its middle and pulled half the
    // remaining 320, the screen is halfway down the 0.8 that can scroll.
    final drag = await tester.startGesture(top + const Offset(22, 40));
    await drag.moveBy(const Offset(0, 30));
    await drag.moveBy(const Offset(0, 130));
    await tester.pump();
    expect(asked.last, closeTo(0.4, 0.001));
    expect(find.text('Speaker 0'), findsOneWidget);
    await drag.moveBy(const Offset(0, 300));
    await tester.pump();
    expect(asked.last, closeTo(0.8, 0.001));
    expect(find.text('Speaker 1'), findsOneWidget);
    await drag.up();
    await tester.pump();
    expect(find.text('Speaker 1'), findsNothing);
  });

  testWidgets('PMQs opens face to face, then reads the exchange', (
    tester,
  ) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ThemeService()),
          Provider<ParliamentaryDataService>.value(value: pmqsService()),
        ],
        child: const MaterialApp(
          home: TranscriptView(
            date: '2026-12-09',
            displayDate: 'Wednesday, 9 December 2026',
            initialDebateId: 'oral',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Who got the floor'), findsOneWidget);
    expect(find.text('Wed 9 December'), findsOneWidget);
    expect(find.text('6 words'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Read the exchange'), 200);
    await tester.ensureVisible(find.text('Read the exchange'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read the exchange'));
    await tester.pumpAndSettle();
    expect(find.text("Prime Minister's Questions"), findsOneWidget);
    expect(find.text('Who got the floor'), findsNothing);
    // The panel sits above the first PMQs speech, past the Welsh question.
    expect(find.byType(PmqsHeader), findsOneWidget);

    // Back returns to the opener rather than leaving.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Who got the floor'), findsOneWidget);
  });

  test('a printed time beats the stale stamp beside it', () {
    final result = normaliseSpeeches(
      date: '2026-12-09',
      raw: [
        speechOf('chair', 'd', text: '[X in the Chair]', time: '14:38:11'),
        speechOf('t', 'd',
            text: '16:00:00', itemType: 'Timestamp', time: '14:38:11'),
        speechOf('a', 'd', name: 'Tom Collins', time: '14:38:11'),
        speechOf('b', 'd', name: 'Tom Collins', time: '16:02:57'),
      ],
    );
    expect(result.anchors.first.secondsSinceMidnight, 16 * 3600);
  });
}
