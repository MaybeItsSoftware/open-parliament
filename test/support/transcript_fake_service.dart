// A [ParliamentaryDataService] serving one debate, shared by transcript tests.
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

class FakeTranscriptDataService implements ParliamentaryDataService {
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
  final String debateTitle;
  int? billIdToReturn = 1234;

  /// Further named speeches (ids `s2`…) appended after the first.
  final int extraSpeeches;

  FakeTranscriptDataService({
    this.debateTitle = 'Renters (Reform) Bill: Second Reading',
    this.extraSpeeches = 0,
  });

  @override
  Future<List<Speech>> getSpeeches(String date) async => [
        for (var i = 2; i < 2 + extraSpeeches; i++)
          Speech(
            id: 's$i',
            debateId: 'd1',
            debateTitle: debateTitle,
            memberId: 1,
            memberName: 'Alice',
            attributedTo: 'Alice (Lab)',
            speechText: 'Numbered contribution $i. ${'Words ' * 40}',
            orderIndex: i,
          ),
        Speech(
          id: 's1',
          debateId: 'd1',
          debateTitle: debateTitle,
          memberId: 1,
          memberName: 'Alice',
          attributedTo: 'Alice (Lab)',
          speechText: 'I move that the Bill be now read a Second time.',
          orderIndex: 0,
        ),
      ];

  @override
  Future<List<Debate>> getDebatesForDate(String date) async => [
        Debate(
          id: 'd1',
          title: debateTitle,
          house: 'Commons',
          orderIndex: 0,
        ),
      ];

  @override
  Future<int?> findBillId(String billTitle) async => billIdToReturn;

  @override
  Future<Map<String, dynamic>?> fetchBillDetail(int id) async => {
        'billId': id,
        'shortTitle': 'Renters (Reform) Bill',
        'longTitle': 'A Bill to reform renting laws.',
        'currentHouse': 'Commons',
        'originatingHouse': 'Commons',
        'isAct': false,
        'sponsors': [],
      };

  @override
  Future<List<Map<String, dynamic>>> fetchBillStages(int id) async => [
        {
          'id': 1,
          'description': '2nd reading',
          'house': 'Commons',
        },
      ];

  @override
  Future<List<Map<String, dynamic>>> fetchBillNews(int id) async => [];

  @override
  Future<List<Map<String, dynamic>>> fetchBillPublications(int id) async => [];

  @override
  Future<List<Map<String, dynamic>>> fetchBillTypes() async => [];

  @override
  Future<List<Member>> getMembers() async => const [];

  @override
  Future<Uri?> billPageUrl(String billTitle) async => null;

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
  Future<List<BoundaryPolygon>> fetchConstituencyBoundaries() async => const [];

  @override
  Future<List<BoundaryPolygon>> fetchCouncilBoundaries() async => const [];

  @override
  Future<List<Council>> fetchCouncils() async => const [];

  @override
  Future<List<Councillor>> fetchCouncillors() async => const [];

  @override
  Future<CouncillorProfile?> fetchCouncillorProfile(Councillor councillor) async => null;

  @override
  Future<Member?> getMemberById(int memberId) async => null;

  @override
  Future<Map<String, int>> getSpeakerAliasMemberIds(Iterable<String> aliasKeys) async => {};

  @override
  Future<void> saveSpeakerAliasMemberIds(Map<String, int> aliasToMemberId) async {}

  @override
  Future<Member?> fetchAndCacheMemberById(int id) async => null;

  @override
  Future<List<Map<String, dynamic>>> searchCachedDebates(String query, {int limit = 40}) async => const [];

  @override
  Future<bool> isSittingCached(String date) async => true;

  @override
  Future<bool> hasSittingData(String date) async => true;

  @override
  Future<DateTime?> getPreviousSittingDate(String date) async => null;

  @override
  Future<DateTime?> getNextSittingDate(String date) async => null;

  @override
  Future<Set<DateTime>> getSittingDates(int year, int month) async => <DateTime>{};

  @override
  Future<List<RecessPeriod>> getRecessPeriods(int year, int month) async => const [];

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
  Future<List<Map<String, dynamic>>> fetchMemberVoting(int memberId, {int house = 1, int page = 1}) async => const [];

  @override
  Future<List<BoundaryPolygon>> fetchConstituencyBoundary(
    String constituencyName,
  ) async =>
      const [];

  @override
  Future<ConstituencyElectionResult?> fetchConstituencyResult(String constituencyName) async => null;

  @override
  Future<Council?> fetchCouncilForYear(String name, int year) async => null;

  @override
  int clearBillsCache() => 0;

  @override
  void dispose() {}
}
