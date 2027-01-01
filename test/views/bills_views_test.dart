import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/act.dart';
import 'package:open_parliament/models/amendment.dart';
import 'package:open_parliament/services/legislation_service.dart';
import 'package:open_parliament/theme/app_theme.dart';
import 'package:open_parliament/utils/bill_text.dart';
import 'package:open_parliament/viewmodels/bill_viewmodel.dart';
import 'package:open_parliament/views/act_view.dart';
import 'package:open_parliament/views/acts_tab.dart';
import 'package:open_parliament/views/amendment_in_bill_view.dart';
import 'package:open_parliament/views/bill_view.dart';

final armed = Act(
  year: 2026,
  number: 31,
  title: 'Armed Forces Act 2026',
  date: DateTime(2026, 12, 14),
  longTitle: 'An Act to continue the Armed Forces Act 2006.',
);

class _Legislation extends LegislationService {
  @override
  Future<({List<Act> acts, bool hasMore})> fetchActs({int page = 1}) async =>
      (acts: [armed], hasMore: false);

  @override
  Future<ActText> fetchActText(Act act) async => ActText(
        headings: [ActHeading('Armed forces covenant', Uri.parse('https://x'))],
        commencement: const [
          'This Act comes into force on the day on which it is passed.',
        ],
      );

  @override
  Future<List<PassageSitting>> fetchPassage(Act act) async => [
        PassageSitting(DateTime(2026, 1, 15), 'Commons'),
        PassageSitting(DateTime(2026, 6, 1), 'Lords'),
      ];
}

Widget _app(Widget home) => MaterialApp(theme: AppTheme.light, home: home);

void main() {
  testWidgets('Acts are grouped by month with one plain line', (tester) async {
    await tester.pumpWidget(
        _app(Scaffold(body: ActsTab(service: _Legislation()))));
    await tester.pumpAndSettle();
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('Armed Forces Act'), findsOneWidget);
    expect(find.text('Continues the Armed Forces Act 2006'), findsOneWidget);
  });

  testWidgets('Act page says what it covers, when and how long',
      (tester) async {
    await tester
        .pumpWidget(_app(ActView(act: armed, service: _Legislation())));
    await tester.pumpAndSettle();
    expect(find.text('Law since 14 December 2026'), findsOneWidget);
    expect(find.text('Armed forces covenant'), findsOneWidget);
    expect(find.text('All of it now'), findsOneWidget);
    expect(find.text('11 months to pass'), findsOneWidget);
    expect(find.text('Read the Act'), findsOneWidget);
  });

  testWidgets('shows a change in the bill and steps between changes',
      (tester) async {
    const lines = [
      BillLine(page: 3, line: 38, text: 'The Secretary may act.', clause: '4'),
    ];
    Amendment change(String word) => Amendment(
          amendmentId: word.length,
          number: '',
          kind: AmendmentKind.edit,
          decision: 'NoDecision',
          clause: 4,
          page: 3,
          line: 38,
          sponsors: const ['Baroness Merron'],
          leadParty: 'Labour',
          explanatoryText: '<p>Makes it a duty.</p>',
          lines: [
            AmendmentLine(
              text: 'Page 3, line 38, leave out “may” and insert “$word”',
            ),
          ],
        );
    await tester.pumpWidget(_app(AmendmentInBillView(
      billTitle: 'Health Bill',
      lines: lines,
      amendments: [change('must'), change('shall')],
      load: (a) async => a,
    )));
    await tester.pumpAndSettle();
    expect(find.text('Health Bill, clause 4'), findsOneWidget);
    expect(find.text('Labour, not yet decided'), findsOneWidget);
    expect(find.text('Makes it a duty.'), findsOneWidget);
    Finder line(String text) => find.text(text, findRichText: true);
    expect(line('The Secretary may must act.'), findsOneWidget);
    await tester.tap(find.text('Current text'));
    await tester.pump();
    expect(line('The Secretary may act.'), findsOneWidget);
    await tester.tap(find.text('If passed'));
    await tester.pump();
    expect(line('The Secretary  must act.'), findsOneWidget);
    await tester.tap(find.text('Next change'));
    await tester.pumpAndSettle();
    expect(line('The Secretary  shall act.'), findsOneWidget);
  });

  test('bill status is one plain sentence', () {
    final bill = Bill(
      id: 1,
      shortTitle: 'Health Bill',
      longTitle: '',
      currentHouse: 'Lords',
      originatingHouse: 'Commons',
      status: BillStatus.inProgress,
      sponsors: const [],
      currentStageDescription: 'Report stage',
      lastUpdate: DateTime(2026, 12, 24),
    );
    expect(billStatusSentence(bill),
        'At report stage in the Lords. Updated 24 Dec 2026.');
  });
}
