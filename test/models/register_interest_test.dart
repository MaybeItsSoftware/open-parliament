import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:open_parliament/models/member.dart';
import 'package:open_parliament/models/register_interest.dart';
import 'package:open_parliament/services/interests_service.dart';
import 'package:open_parliament/utils/party_tokens.dart';
import 'package:open_parliament/views/member_money_view.dart';

Map<String, dynamic> field(String name, Object? value) => {
  'name': name,
  'value': value,
};

Map<String, dynamic> interest(
  int id,
  String category,
  List<Map<String, dynamic>> fields, {
  List<Map<String, dynamic>> children = const [],
}) => {
  'id': id,
  'summary': 'Summary $id',
  'category': {'number': category},
  'fields': fields,
  'childInterests': children,
};

final items = [
  interest(
    1,
    '1',
    [field('PayerName', 'GB News Ltd'), field('JobTitle', 'Presenter')],
    children: [
      interest(2, '1.1', [
        field('Value', '1000.00'),
        field('HoursWorked', '12.00'),
      ]),
      interest(3, '1.1', [
        field('Value', '500.50'),
        field('HoursWorked', '3.00'),
      ]),
    ],
  ),
  interest(4, '3', [
    field('DonorName', 'BBC'),
    field('PaymentDescription', 'Tickets'),
    field('Value', '390.00'),
    field('ReceivedDate', '2026-05-08'),
  ]),
  interest(5, '5', [
    field('DonorName', 'A Hero'),
    field('Value', '5000.00'),
    field('ReceivedDate', '2026-11-07'),
  ]),
  interest(6, '4', [
    {
      'name': 'VisitLocations',
      'values': [
        [field('Country', 'Italy')],
        [field('Country', 'Greece')],
      ],
    },
    {
      'name': 'Donors',
      'values': [
        [field('Name', 'News Corp'), field('Value', '8177.95')],
      ],
    },
    field('Purpose', 'Conference'),
    field('StartDate', '2026-03-06'),
  ]),
  interest(7, '7', [field('Value', '1')]),
];

http.Client client(List<Map<String, dynamic>> all) => MockClient((
  request,
) async {
  final skip = int.parse(request.url.queryParameters['Skip']!);
  return http.Response(
    jsonEncode({
      'totalResults': all.length,
      'items': all.skip(skip).take(2).toList(),
    }),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
});

void main() {
  test('splits the register into tabs and totals each', () {
    final register = MoneyRegister.fromApi(items);

    final job = register.entries(MoneyKind.earnings).single;
    expect(job.title, 'GB News Ltd');
    expect(job.detail, 'Presenter, 15 hours');
    expect(register.total(MoneyKind.earnings), 1500.50);

    expect(register.entries(MoneyKind.gifts).map((e) => e.title), [
      'A Hero',
      'BBC',
    ]);
    expect(register.total(MoneyKind.gifts), 5390);

    final visit = register.entries(MoneyKind.visits).single;
    expect(visit.title, 'Italy, Greece');
    expect(visit.detail, 'Conference\nPaid for by News Corp');
    expect(visit.amount, 8177.95);
    expect(register.entries(MoneyKind.donations), isEmpty);
  });

  test('knows the abbreviation the Members API uses for Reform', () {
    expect(canonicalPartyToken('RUK'), 'reform');
  });

  test('formats pounds', () {
    expect(formatPounds(564075.4), '£564,075');
    expect(formatPounds(0), '£0');
  });

  test('fetches every page', () async {
    final register = await InterestsService(
      client: client(items),
    ).fetchRegister(1);
    expect(register.entries(MoneyKind.visits), hasLength(1));
  });

  test('throws rather than total a partial register', () {
    final service = InterestsService(
      client: MockClient((_) async => http.Response('', 500)),
    );
    expect(service.fetchRegister(1), throwsA(isA<http.ClientException>()));
  });

  testWidgets('money tabs show totals and the ministers note', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MemberMoneyView(
          member: const Member(
            id: 1,
            name: 'A Member',
            party: 'Labour',
            partyAbbreviation: 'Lab',
          ),
          constituency: 'Wigan',
          service: InterestsService(client: client(items)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Labour, MP for Wigan'), findsOneWidget);
    expect(find.text('£1,501'), findsNWidgets(2));
    await tester.tap(find.text('Gifts'));
    await tester.pumpAndSettle();
    expect(find.text('£5,390'), findsOneWidget);
    expect(find.textContaining('Official gifts to ministers'), findsOneWidget);
    await tester.tap(find.text('Donations'));
    await tester.pumpAndSettle();
    expect(
      find.text('No donations on the current register.'),
      findsOneWidget,
    );
  });
}
