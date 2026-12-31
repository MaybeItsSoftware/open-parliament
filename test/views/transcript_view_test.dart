import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:open_parliament/services/parliamentary_data_service.dart';
import 'package:open_parliament/services/theme_service.dart';
import 'package:open_parliament/views/bill_view.dart';
import 'package:open_parliament/views/transcript_view.dart';

import '../support/transcript_fake_service.dart';

void main() {
  testWidgets('shows swipable bill tab when transcript debate relates to a bill', (tester) async {
    final fakeService = FakeTranscriptDataService(
      debateTitle: 'Renters (Reform) Bill: Second Reading',
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ThemeService()),
          Provider<ParliamentaryDataService>.value(value: fakeService),
        ],
        child: const MaterialApp(
          home: TranscriptView(
            date: '2024-11-04',
            displayDate: 'Monday, 4 November 2024',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify segmented bill tab bar is shown in the app bar
    expect(find.text('Transcript'), findsOneWidget);
    expect(find.text('Bill'), findsOneWidget);

    // Tap on the Bill Details tab to switch view to Page 1
    await tester.tap(find.text('Bill'));
    await tester.pumpAndSettle();

    // Verify BillDetailPane content is rendered
    expect(find.byType(BillDetailPane), findsOneWidget);
    expect(find.text('A Bill to reform renting laws.'), findsOneWidget);
  });

  testWidgets('does not show bill tab bar when debate has no related bill', (tester) async {
    final fakeService = FakeTranscriptDataService(
      debateTitle: 'Oral Answers to Questions: Foreign Affairs',
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ThemeService()),
          Provider<ParliamentaryDataService>.value(value: fakeService),
        ],
        child: const MaterialApp(
          home: TranscriptView(
            date: '2024-11-04',
            displayDate: 'Monday, 4 November 2024',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Transcript'), findsNothing);
    expect(find.byType(BillDetailPane), findsNothing);
  });

  testWidgets('initialSpeechId scrolls the transcript to that speech',
      (tester) async {
    final fakeService = FakeTranscriptDataService(
      debateTitle: 'Oral Answers to Questions: Foreign Affairs',
      extraSpeeches: 60,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ThemeService()),
          Provider<ParliamentaryDataService>.value(value: fakeService),
        ],
        child: const MaterialApp(
          home: TranscriptView(
            date: '2024-11-04',
            displayDate: 'Monday, 4 November 2024',
            initialSpeechId: 's50',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Numbered contribution 50.', findRichText: true),
        findsOneWidget);
    expect(find.textContaining('Numbered contribution 2.', findRichText: true),
        findsNothing);

    // Let the highlight timer run out so no timer is left pending.
    await tester.pump(const Duration(seconds: 5));
  });
}
