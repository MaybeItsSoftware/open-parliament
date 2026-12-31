// Tests for the debates day screen: the date bar and calendar, time-ordered
// rows and cards, chamber tabs, the recess note and the failed-load state.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show ClientException;
import 'package:provider/provider.dart';

import 'package:open_parliament/widgets/common/motion.dart';
import 'package:open_parliament/models/amendment.dart';
import 'package:open_parliament/models/boundary.dart';
import 'package:open_parliament/models/council.dart';
import 'package:open_parliament/models/councillor.dart';
import 'package:open_parliament/models/councillor_profile.dart';
import 'package:open_parliament/models/debate.dart';
import 'package:open_parliament/models/election_result.dart';
import 'package:open_parliament/models/member.dart';
import 'package:open_parliament/models/parliament_live_event.dart';
import 'package:open_parliament/models/recess_period.dart';
import 'package:open_parliament/models/speech.dart';
import 'package:open_parliament/services/parliamentary_data_service.dart';
import 'package:open_parliament/services/theme_service.dart';
import 'package:open_parliament/viewmodels/date_selector_viewmodel.dart';
import 'package:open_parliament/views/date_selector_view.dart';
import 'package:open_parliament/views/transcript_view.dart';
import 'package:open_parliament/widgets/sitting_day_calendar.dart';

const _longTitle =
    'Motion to Approve the Comprehensive Report on the Reform of '
    'Environmental, Social and Economic Policy Affecting Rural Communities '
    'and Coastal Infrastructure Bill';

/// A [ParliamentaryDataService] that serves a single, very short debate with
/// a long title for every date — enough to drive the debate feed without
/// hitting the network.
class _FakeParliamentaryDataService implements ParliamentaryDataService {
  @override
  Future<Speech?> findRepeatedStatementSpeaker({
    required String date,
    required String title,
    required String paragraph,
  }) async =>
      null;


  @override
  Future<List<Speech>?> getCachedSpeeches(String date) async => null;

  @override
  Future<void> refreshSitting(String date) async {}

  @override
  Future<List<Map<String, dynamic>>> searchHansardDebates(
    String query, {
    int limit = 20,
  }) async =>
      const [];
  @override
  Future<List<Member>> getMembers() async => const [];

  @override
  Future<Uri?> billPageUrl(String billTitle) async => null;

  @override
  Future<int?> findBillId(String billTitle) async => null;

  @override
  Future<List<Map<String, dynamic>>> fetchRecentBills({int skip = 0, int take = 40}) async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchBillsTimeline({
    int skip = 0,
    int take = 40,
    bool ascending = true,
    String? house,
    bool actsOnly = false,
    String? searchTerm,
  }) async =>
      const [];

  @override
  Future<List<Map<String, dynamic>>> fetchComingUpBills({int skip = 0, int take = 50}) async => const [];

  @override
  Future<List<Map<String, dynamic>>> searchBills(
    String query, {
    int take = 20,
  }) async =>
      const [];

  @override
  Future<List<Map<String, dynamic>>> fetchBillTypes() async => const [];

  @override
  Future<Map<String, dynamic>?> fetchBillDetail(int id) async => null;

  @override
  Future<List<Map<String, dynamic>>> fetchBillStages(int id) async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchBillNews(int id) async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchBillPublications(int id) async => const [];

  @override
  Future<List<BoundaryPolygon>> fetchConstituencyBoundaries() async => const [];

  @override
  Future<List<BoundaryPolygon>> fetchCouncilBoundaries() async => const [];

  @override
  Future<List<Council>> fetchCouncils() async => const [];

  @override
  Future<List<Councillor>> fetchCouncillors() async => const [];

  @override
  Future<CouncillorProfile?> fetchCouncillorProfile(
    Councillor councillor,
  ) async =>
      null;

  @override
  Future<Member?> getMemberById(int memberId) async => null;

  @override
  Future<Map<String, int>> getSpeakerAliasMemberIds(
    Iterable<String> aliasKeys,
  ) async =>
      const <String, int>{};

  @override
  Future<void> saveSpeakerAliasMemberIds(
    Map<String, int> aliasToMemberId,
  ) async {}

  @override
  Future<List<Speech>> getSpeeches(String date) async => const [];

  @override
  Future<Member?> fetchAndCacheMemberById(int id) async => null;

  @override
  Future<List<Debate>> getDebatesForDate(String date) async => const [
        Debate(
          id: 'debate-1',
          title: _longTitle,
          house: 'Commons',
          orderIndex: 0,
        ),
      ];

  @override
  Future<List<Map<String, dynamic>>> searchCachedDebates(
    String query, {
    int limit = 40,
  }) async =>
      const [];

  @override
  Future<bool> isSittingCached(String date) async => true;

  @override
  Future<bool> hasSittingData(String date) async => true;

  @override
  Future<DateTime?> getPreviousSittingDate(String date) async => null;

  @override
  Future<DateTime?> getNextSittingDate(String date) async => null;

  @override
  Future<Set<DateTime>> getSittingDates(int year, int month) async =>
      <DateTime>{};

  @override
  Future<List<RecessPeriod>> getRecessPeriods(int year, int month) async =>
      const [];

  @override
  Future<int> wipeDebateCache() async => 0;

  @override
  Future<int> evictOldSittings() async => 0;

  @override
  Future<int> clearMapBoundaries() async => 0;

  @override
  Future<int> clearCouncilData() async => 0;

  @override
  Future<int> clearCachedMembers() async => 0;

  @override
  Future<ParliamentLiveEvent?> findLiveEventForDebate({
    required String date,
    required String debateTitle,
    String? house,
  }) async =>
      null;

  @override
  Future<Map<String, dynamic>?> fetchMemberDetail(int id) async => null;

  @override
  Future<Map<String, dynamic>?> fetchMemberBiography(int id) async => null;

  @override
  Future<({List<Map<String, dynamic>> items, int total})>
      fetchMemberContributions(int memberId, {int skip = 0, int take = 20}) async =>
          (items: const <Map<String, dynamic>>[], total: 0);

  @override
  Future<DivisionAmendment> fetchDivisionAmendment({
    required int divisionId,
    required int house,
    required String title,
    required DateTime date,
  }) async =>
      const DivisionAmendment();

  @override
  Future<List<Map<String, dynamic>>> fetchMemberVoting(
    int memberId, {
    int house = 1,
    int page = 1,
  }) async =>
      const [];

  @override
  Future<List<BoundaryPolygon>> fetchConstituencyBoundary(
    String constituencyName,
  ) async =>
      const [];

  @override
  Future<ConstituencyElectionResult?> fetchConstituencyResult(
    String constituencyName,
  ) async =>
      null;

  @override
  Future<Council?> fetchCouncilForYear(String name, int year) async => null;

  @override
  int clearBillsCache() => 0;

  @override
  void dispose() {}
}

// The date bar's label, e.g. "Thu 17 Dec" (with a year when not this one).
final RegExp _dateLabelPattern = RegExp(
  r'^(Mon|Tue|Wed|Thu|Fri|Sat|Sun) \d{1,2} '
  r'(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)( \d{4})?$',
);

Future<void> _pumpDebateFeed(
  WidgetTester tester, [
  ParliamentaryDataService? service,
]) async {
  final fakeService = service ?? _FakeParliamentaryDataService();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: ThemeService()),
        Provider<ParliamentaryDataService>.value(value: fakeService),
      ],
      child: const MaterialApp(
        home: DateSelectorView(),
      ),
    ),
  );
  // Settle the async landing-day lookup and the debate feed's FutureBuilder.
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'tapping the date label opens the date picker, not a transcript',
    (tester) async {
      await _pumpDebateFeed(tester);

      final dateLabel = find.byWidgetPredicate(
        (widget) =>
            widget is Text && _dateLabelPattern.hasMatch(widget.data ?? ''),
      );
      expect(dateLabel, findsOneWidget);

      await tester.tap(dateLabel);
      await tester.pumpAndSettle();

      expect(find.byType(SittingDayCalendar), findsOneWidget);
      expect(find.byType(TranscriptView), findsNothing);
    },
  );

  testWidgets(
    'a long title is shown in full on a narrow phone, and tabs all fit',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;

      await _pumpDebateFeed(tester);

      expect(tester.widget<Text>(find.text(_longTitle)).maxLines, isNull);
      expect(tester.getRect(find.text('Committees')).right, lessThan(360));
      // No papers that day, so no Papers tab.
      expect(find.text('Papers'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the "All" filter mixes every chamber into one list with no venue '
    'headers, and day headers never render as cards',
    (tester) async {
      final fakeService = _FakeServiceWithTwoHouses();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: ThemeService()),
            Provider<ParliamentaryDataService>.value(value: fakeService),
          ],
          child: const MaterialApp(
            home: DateSelectorView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Every chamber is in one list, with no per-venue group headers.
      expect(find.text('House of Commons'), findsNothing);
      expect(find.text('House of Lords'), findsNothing);
      expect(find.text('Sat from 11:30'), findsNothing);
      expect(find.text('Sat from 15:00'), findsNothing);

      // The real debates still render…
      expect(find.text('Oral Answers to Questions'), findsOneWidget);
      expect(find.text('Social Security: Child Poverty'), findsOneWidget);
      // …while the preamble-only day-header roots contribute no card
      // content of their own.
      expect(find.text('Prayers'), findsNothing);

      // A chamber tab narrows the same time-ordered list.
      await tester.tap(find.text('Commons'));
      await tester.pumpAndSettle();
      expect(find.text('Oral Answers to Questions'), findsOneWidget);
      expect(find.text('Social Security: Child Poverty'), findsNothing);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'papers do not appear in the "All" section and instead have their own "Papers" tab',
    (tester) async {
      final fakeService = _FakeServiceWithPapers();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: ThemeService()),
            Provider<ParliamentaryDataService>.value(value: fakeService),
          ],
          child: const MaterialApp(
            home: DateSelectorView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Under the default "All" tab:
      // Spoken debate is visible
      expect(find.text('Oral Answers to Questions'), findsOneWidget);
      // Papers are NOT visible
      expect(find.text('Written Statements'), findsNothing);
      expect(find.text('Petitions'), findsNothing);
      expect(find.text('Rural Broadband Rollout'), findsNothing);
      expect(
        find.text('Animal Welfare (Import of Dogs, Cats and Ferrets) Bill'),
        findsNothing,
      );

      // Tap the "Papers" tab at the top
      final papersTab = find.text('Papers');
      expect(papersTab, findsOneWidget);
      await tester.tap(papersTab);
      await tester.pumpAndSettle();

      // Under the "Papers" tab:
      // Papers are visible, grouped by their category headers
      expect(find.text('Written Statements'), findsOneWidget);
      expect(find.text('Petitions'), findsOneWidget);
      expect(find.text('Rural Broadband Rollout'), findsOneWidget);
      expect(
        find.text('Animal Welfare (Import of Dogs, Cats and Ferrets) Bill'),
        findsOneWidget,
      );
      // Spoken debates are NOT visible
      expect(find.text('Oral Answers to Questions'), findsNothing);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a long debate is a section with up to three faces',
    (tester) async {
      await _pumpDebateFeed(tester, _FakeServiceWithSpeakers());

      expect(find.byType(Card), findsNothing);
      expect(find.text('Yvette Cooper'), findsOneWidget);
      expect(find.text('Priti Patel'), findsOneWidget);
      expect(find.text('Charlie Maynard'), findsOneWidget);
      expect(find.text('About 1 hour'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('PMQs names the Prime Minister and leaves out the chair', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;

    await _pumpDebateFeed(tester, _FakeServiceWithPmqs());

    expect(find.byType(Card), findsNothing);
    expect(find.text('Andy Burnham'), findsOneWidget);
    expect(find.text('Prime Minister'), findsOneWidget);
    expect(find.text('Kemi Badenoch'), findsOneWidget);
    expect(find.text('Lindsay Hoyle'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the date bar tucks away down the day and returns going up', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(360, 360);
    tester.view.devicePixelRatio = 1.0;

    await _pumpDebateFeed(tester, _FakeServiceWithALongDay());
    final bar = find.byType(CollapsingHeader);
    expect(tester.getSize(bar).height, greaterThan(40));

    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getSize(bar).height, 0);

    await tester.drag(find.byType(ListView), const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(tester.getSize(bar).height, greaterThan(40));
  });

  testWidgets('Try again really retries a day that failed to load', (
    tester,
  ) async {
    final service = _FlakyService();
    await _pumpDebateFeed(tester, service);

    expect(find.textContaining('Couldn’t load'), findsOneWidget);
    expect(find.text('Check your connection.'), findsOneWidget);

    service.online = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Couldn’t load'), findsNothing);
    expect(find.text(_longTitle), findsOneWidget);
  });

  testWidgets('an earlier day shown in a recess says so', (tester) async {
    final now = DateTime.now();
    final service = _FakeRecessService(DateTime(now.year, now.month, now.day));
    await _pumpDebateFeed(tester, service);

    expect(
      find.text('Parliament is in recess. This is the last sitting day.'),
      findsOneWidget,
    );
  });

  test('rows are in time order, untimed ones staying with their neighbour', () {
    DebateFeedItem item(String id, int order, [String? time]) =>
        DebateFeedItem(
          title: id,
          durationMinutes: 1,
          debateId: id,
          order: order,
          startTimecode: time,
        );

    final ordered = DateSelectorViewModel.inTimeOrder([
      item('late', 0, '15:00:00'),
      item('untimed', 1),
      item('early', 2, '09:30:00'),
    ]);

    expect([for (final i in ordered) i.debateId], ['early', 'late', 'untimed']);
  });

  test('lengths are written in words', () {
    String label(int minutes) =>
        DebateFeedItem(title: '', durationMinutes: minutes).lengthLabel;

    expect(label(0), '');
    expect(label(1), '1 minute');
    expect(label(40), '40 minutes');
    expect(label(65), 'about 1 hour');
    expect(label(80), 'over 1 hour');
    expect(label(230), 'nearly 4 hours');
  });
}

class _FakeServiceWithPmqs extends _FakeParliamentaryDataService {
  @override
  Future<List<Debate>> getDebatesForDate(String date) async => const [
        Debate(
          id: 'debate-1',
          title: "Prime Minister's Questions",
          house: 'Commons',
          orderIndex: 0,
        ),
      ];

  @override
  Future<List<Speech>> getSpeeches(String date) async {
    Speech speech(int id, String name, String attributed, int words) => Speech(
          id: 's$id',
          debateId: 'debate-1',
          debateTitle: "Prime Minister's Questions",
          memberId: id,
          memberName: name,
          attributedTo: attributed,
          speechText: 'Word ' * words,
          orderIndex: id,
        );
    return [
      speech(1, 'Lindsay Hoyle', 'Mr Speaker', 900),
      speech(2, 'Kemi Badenoch', 'Mrs Kemi Badenoch', 600),
      speech(3, 'Andy Burnham', 'The Prime Minister (Andy Burnham)', 500),
    ];
  }
}

class _FlakyService extends _FakeParliamentaryDataService {
  bool online = false;

  @override
  Future<List<Debate>> getDebatesForDate(String date) async {
    if (!online) throw ClientException('offline');
    return super.getDebatesForDate(date);
  }
}

/// Nothing today, which is in a recess; yesterday has a debate.
class _FakeRecessService extends _FakeParliamentaryDataService {
  final DateTime today;

  _FakeRecessService(this.today);

  DateTime get _yesterday =>
      DateTime(today.year, today.month, today.day - 1);

  @override
  Future<List<Debate>> getDebatesForDate(String date) async =>
      date == DateSelectorViewModel.formatDate(today)
          ? const []
          : super.getDebatesForDate(date);

  @override
  Future<DateTime?> getPreviousSittingDate(String date) async => _yesterday;

  @override
  Future<List<RecessPeriod>> getRecessPeriods(int year, int month) async => [
        RecessPeriod(
          description: 'Recess',
          startDate: today,
          endDate: today,
        ),
      ];
}

/// Serves a two-house day shaped like real Hansard data: each house opens
/// with a venue day-header root (date heading, "met at …" / timecode,
/// Prayers) followed by one real debate.
class _FakeServiceWithTwoHouses extends _FakeParliamentaryDataService {
  @override
  Future<List<Debate>> getDebatesForDate(String date) async => const [
        Debate(
          id: 'hoc',
          title: 'House of Commons',
          house: 'Commons',
          section: 'Debate',
          orderIndex: 0,
        ),
        Debate(
          id: 'oral',
          title: 'Oral Answers to Questions',
          house: 'Commons',
          section: 'Debate',
          orderIndex: 1,
        ),
        Debate(
          id: 'hol',
          title: 'House of Lords',
          house: 'Lords',
          section: 'Debate',
          orderIndex: 2,
        ),
        Debate(
          id: 'lq',
          title: 'Social Security: Child Poverty',
          house: 'Lords',
          section: 'Debate',
          orderIndex: 3,
        ),
      ];

  @override
  Future<List<Speech>> getSpeeches(String date) async => const [
        Speech(
          id: 'h1',
          debateId: 'hoc',
          debateTitle: 'House of Commons',
          rootDebateId: 'hoc',
          memberName: '',
          attributedTo: '',
          speechText: 'The House met at half-past Eleven o’clock',
          orderIndex: 0,
        ),
        Speech(
          id: 'h2',
          debateId: 'hoc',
          debateTitle: 'House of Commons',
          rootDebateId: 'hoc',
          memberName: '',
          attributedTo: '',
          speechText: 'Prayers',
          orderIndex: 1,
        ),
        Speech(
          id: 'c1',
          debateId: 'oral',
          debateTitle: 'Oral Answers to Questions',
          rootDebateId: 'oral',
          memberId: 1,
          memberName: 'Alice',
          attributedTo: 'Alice (Lab)',
          speechText: 'A real Commons contribution.',
          orderIndex: 2,
        ),
        Speech(
          id: 'l1',
          debateId: 'hol',
          debateTitle: 'House of Lords',
          rootDebateId: 'hol',
          hrsTag: 'hs_date',
          memberName: '',
          attributedTo: '',
          speechText: 'Wednesday 15 July 2026',
          orderIndex: 3,
        ),
        Speech(
          id: 'l2',
          debateId: 'hol',
          debateTitle: 'House of Lords',
          rootDebateId: 'hol',
          itemType: 'Timestamp',
          memberName: '',
          attributedTo: '',
          speechText: '15:00:00',
          timecode: '15:00:00',
          orderIndex: 4,
        ),
        Speech(
          id: 'l3',
          debateId: 'lq',
          debateTitle: 'Social Security: Child Poverty',
          rootDebateId: 'lq',
          memberId: 2,
          memberName: 'Baroness Example',
          attributedTo: 'Baroness Example',
          speechText: 'A real Lords contribution.',
          orderIndex: 5,
        ),
      ];
}

/// Serves a day with one real debate plus one written statement and one
/// petition, so the "All" filter's Papers section can be exercised without
/// needing any speeches (paper business has no meaningful spoken content).
class _FakeServiceWithPapers extends _FakeParliamentaryDataService {
  @override
  Future<List<Debate>> getDebatesForDate(String date) async => const [
        Debate(
          id: 'oral',
          title: 'Oral Answers to Questions',
          house: 'Commons',
          section: 'Debate',
          orderIndex: 0,
        ),
        Debate(
          id: 'wms1',
          title: 'Rural Broadband Rollout',
          house: 'Commons',
          section: 'wms',
          orderIndex: 1,
        ),
        Debate(
          id: 'pet1',
          title: 'Animal Welfare (Import of Dogs, Cats and Ferrets) Bill',
          house: 'Commons',
          section: 'Petitions',
          orderIndex: 2,
        ),
      ];
}

class _FakeServiceWithSpeakers extends _FakeParliamentaryDataService {
  @override
  Future<List<Speech>> getSpeeches(String date) async => [
        Speech(
          id: 'speech-1',
          debateId: 'debate-1',
          debateTitle: _longTitle,
          memberId: 1,
          memberName: 'Yvette Cooper',
          speechText: 'Word ' * 7000,
          attributedTo: 'Yvette Cooper',
          orderIndex: 0,
        ),
        Speech(
          id: 'speech-2',
          debateId: 'debate-1',
          debateTitle: _longTitle,
          memberId: 2,
          memberName: 'Priti Patel',
          speechText: 'Word ' * 600,
          attributedTo: 'Priti Patel',
          orderIndex: 1,
        ),
        Speech(
          id: 'speech-3',
          debateId: 'debate-1',
          debateTitle: _longTitle,
          memberId: 3,
          memberName: 'Charlie Maynard',
          speechText: 'Word ' * 200,
          attributedTo: 'Charlie Maynard',
          orderIndex: 2,
        ),
      ];

  @override
  Future<List<Member>> getMembers() async => const [
        Member(id: 1, name: 'Yvette Cooper', party: 'Labour', partyAbbreviation: 'Lab'),
        Member(id: 2, name: 'Priti Patel', party: 'Conservative', partyAbbreviation: 'Con'),
        Member(id: 3, name: 'Charlie Maynard', party: 'Lib Dem', partyAbbreviation: 'LD'),
      ];
}

class _FakeServiceWithALongDay extends _FakeParliamentaryDataService {
  @override
  Future<List<Debate>> getDebatesForDate(String date) async => [
        for (var i = 0; i < 30; i++)
          Debate(
            id: 'd$i',
            title: 'Debate number $i',
            house: 'Commons',
            section: 'Debate',
            orderIndex: i,
          ),
      ];

  @override
  Future<List<Speech>> getSpeeches(String date) async => [
        for (var i = 0; i < 30; i++)
          Speech(
            id: 's$i',
            debateId: 'd$i',
            debateTitle: 'Debate number $i',
            memberName: 'Alice',
            attributedTo: 'Alice (Lab)',
            speechText: 'I beg to move.',
            orderIndex: i,
          ),
      ];
}
