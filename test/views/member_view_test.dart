import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:open_parliament/models/boundary.dart';
import 'package:open_parliament/models/member.dart';
import 'package:open_parliament/models/member_contribution.dart';
import 'package:open_parliament/services/parliamentary_data_service.dart';
import 'package:open_parliament/viewmodels/member_viewmodel.dart';
import 'package:open_parliament/views/member_view.dart';
import 'package:open_parliament/widgets/constituency_shape.dart';
import 'package:provider/provider.dart';

MemberContribution speech(String id, String debate, int day) =>
    MemberContribution(
      speechId: id,
      debateTitle: debate,
      debateSectionId: debate,
      sittingDate: DateTime(2026, 12, day),
      house: 'Commons',
      section: 'Commons Chamber',
      text: 'Words',
    );

class _Service extends Fake implements ParliamentaryDataService {
  @override
  Future<Map<String, dynamic>?> fetchMemberDetail(int id) async => {
    'latestHouseMembership': {
      'membershipFrom': 'Wigan',
      'house': 1,
      'membershipStartDate': '2010-05-06T00:00:00',
    },
  };

  @override
  Future<Map<String, dynamic>?> fetchMemberBiography(int id) async => {
    'governmentPosts': [
      {'name': 'Secretary of State', 'startDate': '2026-05-01'},
      {
        'name': 'Older post',
        'startDate': '2024-07-05',
        'endDate': '2026-05-01',
      },
    ],
  };

  @override
  Future<({List<Map<String, dynamic>> items, int total})>
  fetchMemberContributions(int memberId, {int skip = 0, int take = 20}) async =>
      (
        items: [
          for (var i = 0; i < 2; i++)
            {
              'ItemId': 'a$i',
              'DebateSection': 'Topical Questions',
              'DebateSectionExtId': 'x',
              'SittingDate': '2026-12-17T00:00:00',
            },
        ],
        total: 2,
      );

  @override
  Future<List<Map<String, dynamic>>> fetchMemberVoting(
    int memberId, {
    int house = 1,
    int page = 1,
  }) async => const [];

  @override
  Future<List<BoundaryPolygon>> fetchConstituencyBoundary(String name) async =>
      const [
        BoundaryPolygon(
          outer: [LatLng(53.5, -2.7), LatLng(53.6, -2.6), LatLng(53.5, -2.5)],
        ),
      ];
}

void main() {
  test('groups speeches by debate and drops a cut-off last group', () {
    final list = [
      speech('1', 'A', 17),
      speech('2', 'A', 17),
      speech('3', 'B', 9),
    ];
    expect(groupByDebate(list).map((g) => g.speeches.length), [2, 1]);
    expect(groupByDebate(list, truncated: true).map((g) => g.title), ['A']);
    expect(
      groupByDebate([speech('1', 'A', 17)], truncated: true),
      hasLength(1),
    );
  });

  test('projects a boundary into the box, keeping its proportions', () {
    final rings = projectBoundary(const [
      BoundaryPolygon(
        outer: [LatLng(0, 0), LatLng(0, 2), LatLng(1, 2), LatLng(1, 0)],
      ),
    ], const Size(100, 100));
    final xs = rings.single.map((p) => p.dx);
    final ys = rings.single.map((p) => p.dy);
    expect(xs.reduce((a, b) => a < b ? a : b), closeTo(0, 0.01));
    expect(xs.reduce((a, b) => a > b ? a : b), closeTo(100, 0.01));
    expect(ys.reduce((a, b) => a < b ? a : b), closeTo(25, 0.1));
    // North is up.
    expect(rings.single.last.dy, lessThan(rings.single.first.dy));
    expect(projectBoundary(const [], const Size(100, 100)), isEmpty);
  });

  testWidgets('member page shows the seat, current post and debates', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Provider<ParliamentaryDataService>.value(
        value: _Service(),
        child: const MaterialApp(
          home: MemberView(
            member: Member(
              id: -1,
              name: 'Lisa Nandy',
              party: 'Labour',
              partyAbbreviation: 'Lab',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Labour MP for Wigan since 2010'), findsOneWidget);
    expect(find.text('Wigan constituency'), findsOneWidget);
    expect(find.text('Earnings and gifts'), findsOneWidget);
    expect(find.byType(ConstituencyShape), findsOneWidget);
    expect(find.text('17 Dec 2026, 2 speeches'), findsOneWidget);
    expect(find.text('Older post'), findsNothing);
    await tester.tap(find.text('Show 1 earlier post'));
    await tester.pump();
    expect(find.text('Older post'), findsOneWidget);
  });
}
