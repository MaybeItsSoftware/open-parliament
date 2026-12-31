import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/services/division_service.dart';
import 'package:open_parliament/theme/app_theme.dart';
import 'package:open_parliament/views/division_view.dart';

Division _division(int ayes, int noes) => Division(
  lords: false,
  id: 1,
  title: 'Highways (Financing) Bill: Amendment 6',
  date: DateTime(2026, 12, 14),
  ayeCount: ayes,
  noCount: noes,
  ayes: [
    for (var i = 0; i < ayes; i++) Voter(memberId: i, party: 'Conservative'),
  ],
  noes: [
    for (var i = 0; i < noes; i++) Voter(memberId: ayes + i, party: 'Labour'),
  ],
);

Widget _view(DivisionLoader loader, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? AppTheme.light,
  home: DivisionView(
    lords: false,
    date: '2026-12-14',
    number: 167,
    loader: loader,
  ),
);

void main() {
  testWidgets('shows the result with the winning side first', (tester) async {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      await tester.pumpWidget(
        _view(() async => _division(155, 302), theme: theme),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Defeated on 14 December'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('302')).dy,
        lessThan(tester.getTopLeft(find.text('155')).dy),
      );
      expect(find.textContaining('Your MP'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a failed load can be retried', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _view(() async {
        if (calls++ == 0) throw Exception('offline');
        return _division(3, 1);
      }),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Passed on'), findsOneWidget);
  });

  test('keeps each party together, the largest first', () {
    final sorted = DivisionView.byParty(const [
      Voter(memberId: 1, party: 'Green'),
      Voter(memberId: 2, party: 'Labour'),
      Voter(memberId: 3, party: 'Green'),
      Voter(memberId: 4, party: 'Labour'),
      Voter(memberId: 5, party: 'Labour'),
    ]);
    expect([for (final v in sorted) v.party], [
      'Labour',
      'Labour',
      'Labour',
      'Green',
      'Green',
    ]);
  });

  test('names the year of an older vote', () {
    expect(
      DivisionView.resultLine(_division(2, 2), now: DateTime(2027)),
      'Tied on 14 December 2026',
    );
  });
}
