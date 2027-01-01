import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:open_parliament/utils/standing_order_helpers.dart';
import 'package:open_parliament/utils/standing_orders_data.dart';
import 'package:open_parliament/views/standing_orders_view.dart';

void main() {
  group('StandingOrdersData', () {
    test('holds the official numbering of both Houses', () {
      // The hand-written table this replaced had these wrong.
      expect(StandingOrdersData.find('1')!.title,
          'Election of the Speaker: Member presiding');
      expect(StandingOrdersData.find('9')!.title, 'Sittings of the House');
      expect(StandingOrdersData.find('SO 24')!.title, 'Emergency debates');
      expect(StandingOrdersData.find('46', house: 'Lords')!.title,
          'Consistency of amendments');
      expect(StandingOrdersData.find('999'), isNull);
    });

    test('every order has a title and its own page', () {
      const orders = StandingOrdersData.allOrders;
      expect(orders.where((o) => o.title.isEmpty), isEmpty);
      expect(orders.map((o) => o.url).toSet(), hasLength(orders.length));
    });
  });

  test('search by number takes in lettered orders, words match titles', () {
    expect(
      searchStandingOrders('so 24', 'Commons').map((o) => o.number),
      containsAllInOrder(['24', '24A', '24B']),
    );
    expect(
      searchStandingOrders('24', 'Commons').map((o) => o.number),
      isNot(contains('124')),
    );
    expect(
      searchStandingOrders('debates emergency', 'Commons').single.number,
      '24',
    );
  });

  group('StandingOrderHelpers', () {
    test('detects references, in the right House', () {
      const text =
          'Debate under Standing Order No. 14 and Standing Order No. 46.';
      expect(StandingOrderHelpers.detectStandingOrders(text), hasLength(2));
      expect(
        StandingOrderHelpers.detectStandingOrders(text, house: 'Lords')
            .last
            .title,
        'Consistency of amendments',
      );
      expect(StandingOrderHelpers.detectStandingOrders('No rules here.'),
          isEmpty);
    });
  });

  testWidgets('the page switches House and filters as you type', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: StandingOrdersView()));
    expect(find.text('Election of the Speaker: Member presiding'),
        findsOneWidget);
    await tester.tap(find.text('Lords'));
    await tester.pumpAndSettle();
    expect(find.text('Arrangements when His Majesty present'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'proxies');
    await tester.pumpAndSettle();
    expect(find.text('Proxies not to be revived'), findsOneWidget);
    expect(find.text('Arrangements when His Majesty present'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
