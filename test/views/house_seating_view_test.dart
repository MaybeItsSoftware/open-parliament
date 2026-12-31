import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/member.dart';
import 'package:open_parliament/services/parliamentary_data_service.dart';
import 'package:open_parliament/theme/app_theme.dart';
import 'package:open_parliament/views/house_seating_view.dart';
import 'package:provider/provider.dart';

import '../support/reader_fake_service.dart';

class _Service extends ReaderFakeService {
  _Service(List<Member> members)
    : super(debates: const [], speeches: const [], members: members);

  @override
  Future<Map<String, dynamic>?> fetchMemberBiography(int id) async => {
    'governmentPosts': [
      {'name': 'Culture Secretary', 'endDate': null},
    ],
  };
}

List<Member> _commons() => [
  for (var i = 0; i < 650; i++)
    Member(
      id: i,
      name: 'Member $i',
      party:
          i < 405
              ? 'Labour'
              : i < 523
              ? 'Conservative'
              : i < 595
              ? 'Liberal Democrat'
              : 'Reform UK',
      partyAbbreviation: '',
      constituency: 'Seat $i',
    ),
];

void main() {
  testWidgets('a party can be picked out and a seat opens its member', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final theme in [AppTheme.light, AppTheme.dark]) {
      await tester.pumpWidget(
        Provider<ParliamentaryDataService>.value(
          value: _Service(_commons()),
          child: MaterialApp(
            key: UniqueKey(),
            theme: theme,
            home: HouseSeatingView(
              frontBench:
                  () async => (primeMinister: null, opposition: null),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final text in ['405', '118', '72', '55', 'Lib Dem', 'Others']) {
        expect(find.text(text), findsOneWidget);
      }
      await tester.tap(find.text('Lib Dem'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    // The first government seat is beside the aisle, at the top.
    final chamber = tester.getRect(find.byKey(const ValueKey('chamber')));
    await tester.tapAt(chamber.topCenter + const Offset(-21, 6));
    await tester.pumpAndSettle();
    expect(find.text('Labour MP for Seat 0'), findsOneWidget);
    expect(find.text('Culture Secretary'), findsOneWidget);
    expect(find.text('Open profile'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
