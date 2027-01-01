import 'package:sqflite/sqflite.dart';

import '../models/amendment.dart';
import '../models/boundary.dart';
import '../models/council.dart';
import '../models/councillor.dart';
import '../models/councillor_profile.dart';
import '../models/debate.dart';
import '../models/election_result.dart';
import '../models/member.dart';
import '../models/parliament_live_event.dart';
import '../models/recess_period.dart';
import '../models/speech.dart';
import '../utils/repeated_statement.dart';
import '../utils/speech_continuations.dart';
import '../utils/amendment_diff.dart';
import '../utils/amendment_ref.dart';
import '../utils/area_match.dart';
import '../utils/parliament_live.dart' as live_match;
import 'api_services.dart';
import 'boundary_service.dart';
import 'council_control_service.dart';
import 'councillor_enrichment_service.dart';
import 'councillor_service.dart';
import 'database_service.dart';

/// How long cached member profiles are considered fresh.
const Duration _membersCacheTtl = Duration(days: 30);
const Duration _billsListCacheTtl = Duration(minutes: 30);

/// How many bill detail requests to have in flight at once when resolving a
/// coming-up sittings page. Firing one per bill (sometimes 30+) all at once
/// shares bills-api.parliament.uk's connection budget across all of them, so
/// individual requests stall and start hitting the 20s timeout; modest
/// parallelism keeps throughput without starving requests.
const int _billDetailConcurrency = 5;

/// How many of a sitting day's debates to download at once. A busy day has
/// 60+ roots; fetching them one by one made the first open of a day slow.
const int _debateFetchConcurrency = 6;

/// Minimum gap between re-checks of a sitting that may still be publishing.
const Duration _recentSittingRecheck = Duration(minutes: 30);

/// The high-level service that coordinates API calls with local SQLite caches.
class ParliamentaryDataService {
  final DatabaseService _db;
  final MembersApiService _membersApi;
  final HansardApiService _hansardApi;
  final WhatsOnApiService _whatsOnApi;
  final ParliamentLiveApiService _liveApi;
  final BillsApiService _billsApi;
  final LordsVotesApiService _lordsVotesApi;
  final BoundaryService _boundaryService;
  final CouncilControlService _councilControlService;
  final CouncillorService _councillorService;
  final CouncillorEnrichmentService _councillorEnrichmentService;
  List<Map<String, dynamic>>? _recentBillsCache;
  DateTime? _recentBillsCachedAt;
  List<Map<String, dynamic>>? _comingUpBillsCache;
  DateTime? _comingUpBillsCachedAt;
  final Map<String, Future<List<Speech>>> _speechesInFlight = {};

  /// Members held in memory after the first read. The debates feed and every
  /// transcript ask for the full roster (~1,400 rows); re-reading it from
  /// SQLite each time meant a large platform-channel copy per screen.
  List<Member>? _membersMemo;
  Future<List<Member>>? _membersInFlight;

  ParliamentaryDataService({
    DatabaseService? databaseService,
    MembersApiService? membersApiService,
    HansardApiService? hansardApiService,
    WhatsOnApiService? whatsOnApiService,
    ParliamentLiveApiService? parliamentLiveApiService,
    BillsApiService? billsApiService,
    LordsVotesApiService? lordsVotesApiService,
    BoundaryService? boundaryService,
    CouncilControlService? councilControlService,
    CouncillorService? councillorService,
    CouncillorEnrichmentService? councillorEnrichmentService,
  })  : _db = databaseService ?? DatabaseService(),
        _membersApi = membersApiService ?? MembersApiService(),
        _hansardApi = hansardApiService ?? HansardApiService(),
        _whatsOnApi = whatsOnApiService ?? WhatsOnApiService(),
        _liveApi = parliamentLiveApiService ?? ParliamentLiveApiService(),
        _billsApi = billsApiService ?? BillsApiService(),
        _lordsVotesApi = lordsVotesApiService ?? LordsVotesApiService(),
        _boundaryService = boundaryService ?? BoundaryService(),
        _councilControlService =
            councilControlService ?? CouncilControlService(),
        _councillorService = councillorService ?? CouncillorService(),
        _councillorEnrichmentService =
            councillorEnrichmentService ?? CouncillorEnrichmentService();

  Future<Uri?> billPageUrl(String billTitle) async {
    final id = await _billsApi.findBillId(billTitle);
    if (id == null) return null;
    return Uri.parse('https://bills.parliament.uk/bills/$id');
  }

  Future<int?> findBillId(String billTitle) =>
      _billsApi.findBillId(billTitle);

  Future<List<Map<String, dynamic>>> fetchRecentBills({
    int skip = 0,
    int take = 40,
  }) async {
    if (skip == 0) {
      final cached = _recentBillsCache;
      final cachedAt = _recentBillsCachedAt;
      if (cached != null &&
          cachedAt != null &&
          DateTime.now().toUtc().difference(cachedAt) < _billsListCacheTtl) {
        return cached;
      }
    }
    final bills = await _billsApi.fetchRecentBills(skip: skip, take: take);
    if (skip == 0 && bills.isNotEmpty) {
      _recentBillsCache = bills;
      _recentBillsCachedAt = DateTime.now().toUtc();
    }
    return bills;
  }

  Future<List<Map<String, dynamic>>> fetchBillsTimeline({
    int skip = 0,
    int take = 40,
    bool ascending = false,
    String? house,
    bool actsOnly = true,
    String? searchTerm,
  }) {
    return _billsApi.fetchBillsTimeline(
      skip: skip,
      take: take,
      ascending: ascending,
      house: house,
      actsOnly: actsOnly,
      searchTerm: searchTerm,
    );
  }


  Future<List<Map<String, dynamic>>> fetchComingUpBills({int skip = 0, int take = 50}) async {
    if (skip == 0) {
      final cached = _comingUpBillsCache;
      final cachedAt = _comingUpBillsCachedAt;
      if (cached != null &&
          cachedAt != null &&
          DateTime.now().toUtc().difference(cachedAt) < _billsListCacheTtl) {
        return cached;
      }
    }

    final rawSittings = await _billsApi.fetchComingUpSittings(skip: skip, take: take);
    final sittings = List<Map<String, dynamic>>.from(rawSittings);

    sittings.sort((a, b) {
      final da = DateTime.tryParse(a["date"] ?? "") ?? DateTime(9999);
      final db = DateTime.tryParse(b["date"] ?? "") ?? DateTime(9999);
      return da.compareTo(db);
    });

    final billIds = <int>[];
    final nextSittingDateByBillId = <int, String?>{};
    for (final s in sittings) {
      final id = (s["billId"] as num?)?.toInt();
      if (id != null && !billIds.contains(id)) {
        billIds.add(id);
        nextSittingDateByBillId[id] = s["date"] as String?;
      }
    }

    // Fetch in concurrency-limited batches; billIds order is preserved since
    // each batch is awaited (and appended) before the next one starts.
    final details = <Map<String, dynamic>?>[];
    for (var i = 0; i < billIds.length; i += _billDetailConcurrency) {
      final batch = billIds.skip(i).take(_billDetailConcurrency);
      details.addAll(
        await Future.wait(batch.map((id) => _billsApi.fetchBillDetail(id))),
      );
    }

    final bills = <Map<String, dynamic>>[];
    for (var i = 0; i < billIds.length; i++) {
      final detail = details[i];
      if (detail != null) {
        detail["_nextSittingDate"] = nextSittingDateByBillId[billIds[i]];
        bills.add(detail);
      }
    }

    if (skip == 0 && bills.isNotEmpty) {
      _comingUpBillsCache = bills;
      _comingUpBillsCachedAt = DateTime.now().toUtc();
    }
    return bills;
  }

  Future<List<Map<String, dynamic>>> searchBills(
    String query, {
    int take = 20,
  }) =>
      _billsApi.searchBills(query, take: take);

  Future<List<Map<String, dynamic>>> fetchBillTypes() =>
      _billsApi.fetchBillTypes();

  Future<Map<String, dynamic>?> fetchBillDetail(int id) =>
      _billsApi.fetchBillDetail(id);

  Future<List<Map<String, dynamic>>> fetchBillStages(int id) =>
      _billsApi.fetchBillStages(id);

  Future<List<Map<String, dynamic>>> fetchBillNews(int id) =>
      _billsApi.fetchBillNews(id);

  Future<List<Map<String, dynamic>>> fetchBillPublications(int id) =>
      _billsApi.fetchBillPublications(id);

  /// Works out what a division was voting on and fetches the amendment text.
  ///
  /// Commons: the amendment number is parsed from [title] ("… Report Stage:
  /// New Clause 62"). Lords: the title is just the bill name, so the number
  /// comes from the division's motion notes, which are also returned as
  /// [DivisionAmendment.motionText]. The bill is then matched by title and
  /// confirmed by having a stage that sat in [house] on [date] — titles alone
  /// are ambiguous across sessions — and the amendment is looked up on that
  /// stage's amendment paper.
  Future<DivisionAmendment> fetchDivisionAmendment({
    required int divisionId,
    required int house,
    required String title,
    required DateTime date,
  }) async {
    String? motionText;
    AmendmentRef? ref;
    if (house == 2) {
      final division = await _lordsVotesApi.fetchDivision(divisionId);
      final notes = division?['amendmentMotionNotes'] as String?;
      if (notes != null && notes.trim().isNotEmpty) {
        motionText = cleanAmendmentHtml(notes)
            .replaceAll('\u0001', '')
            .replaceAll('\u0002', '');
        final number = parseLordsAmendmentNumber(motionText);
        if (number != null) {
          ref = AmendmentRef(billTitle: title, number: number);
        }
      }
    } else {
      ref = parseCommonsDivisionTitle(title);
    }

    if (ref == null || ref.number == null) {
      return DivisionAmendment(
        motionText: motionText,
        unavailableReason: motionText == null
            ? 'This division was not on a numbered amendment.'
            : null,
      );
    }

    final houseName = house == 2 ? 'Lords' : 'Commons';
    final candidates = await _billsApi.searchBills(
      ref.billTitle.replaceAll(RegExp(r'\[[^\]]*\]'), '').trim(),
    );
    final wanted = normaliseBillTitle(ref.billTitle);
    final billIds = [
      for (final c in candidates)
        if (normaliseBillTitle((c['shortTitle'] as String?) ?? '') == wanted)
          if (c['billId'] case final int id) id,
    ];

    // Fetched together: each Bills API call can take seconds, and a common
    // title usually matches only one or two bills.
    final stagesByBill = await Future.wait([
      for (final id in billIds) _billsApi.fetchBillStages(id, take: 60),
    ]);
    for (var i = 0; i < billIds.length; i++) {
      final billId = billIds[i];
      final stages = candidateStages(
        stagesByBill[i],
        house: houseName,
        date: date,
        stageHint: ref.stageHint,
      );
      if (stages.isEmpty) continue;
      if (ref.isLordsAmendment) {
        return DivisionAmendment(
          motionText: motionText,
          billId: billId,
          stageName: stages.first.$2,
          unavailableReason:
              'Lords Amendments are published as a separate paper that '
              "isn't available in structured form — open the bill to read it.",
        );
      }
      for (final (stageId, stageName) in stages) {
        final summary =
            await _billsApi.fetchStageAmendment(billId, stageId, ref.number!);
        if (summary == null) continue;
        final id = (summary['amendmentId'] as num?)?.toInt();
        final detail = id == null
            ? null
            : await _billsApi.fetchAmendmentDetail(billId, stageId, id);
        return DivisionAmendment(
          motionText: motionText,
          billId: billId,
          stageName: stageName,
          // Detail repeats most list fields but some come back null there.
          amendment: Amendment.fromJson({
            ...summary,
            ...?detail?.map((k, v) => MapEntry(k, v ?? summary[k])),
          }),
        );
      }
      return DivisionAmendment(
        motionText: motionText,
        billId: billId,
        stageName: stages.first.$2,
        unavailableReason:
            'Amendment ${ref.number} is not on the published amendment paper yet.',
      );
    }

    return DivisionAmendment(
      motionText: motionText,
      unavailableReason: "Couldn't match this division to a bill.",
    );
  }

  Future<List<BoundaryPolygon>> fetchConstituencyBoundaries() =>
      _boundaryService.loadBoundaries(BoundaryType.constituency);

  Future<List<BoundaryPolygon>> fetchCouncilBoundaries() =>
      _boundaryService.loadBoundaries(BoundaryType.council);

  /// Every GB local authority with its control string and seat composition.
  Future<List<Council>> fetchCouncils() =>
      _councilControlService.loadCouncils();

  /// The control/seat composition for a single council in a given [year], or
  /// null when that council isn't present in that year's table. Matched by
  /// normalised name so ONS / OpenCouncilData spelling differences still line
  /// up. Used to build a council's control history.
  Future<Council?> fetchCouncilForYear(String name, int year) async {
    final councils = await _councilControlService.loadCouncils(year: year);
    final target = normaliseCouncilName(name);
    for (final c in councils) {
      if (normaliseCouncilName(c.name) == target) return c;
    }
    return null;
  }

  /// Every UK councillor (name, ward, party), cached nationally.
  Future<List<Councillor>> fetchCouncillors() =>
      _councillorService.loadCouncillors();

  /// Democracy Club enrichment (photo, email, links, first elected) for a
  /// single councillor, or null when no match is found. Best-effort.
  Future<CouncillorProfile?> fetchCouncillorProfile(Councillor councillor) =>
      _councillorEnrichmentService.profileFor(councillor);

  Future<ParliamentLiveEvent?> findLiveEventForDebate({
    required String date,
    required String debateTitle,
    String? house,
  }) async {
    final events = await _liveApi.fetchEventsForDate(date);
    final title = debateTitle.trim();
    if (title.isNotEmpty) {
      final direct = live_match.bestParliamentLiveMatch(title, events);
      if (direct != null) return direct;
    }
    return live_match.fallbackParliamentLiveMatchForHouse(
      events: events,
      house: house,
    );
  }

  Future<List<Member>> getMembers() {
    final memo = _membersMemo;
    if (memo != null) return Future.value(memo);
    return _membersInFlight ??= _loadMembers().then((members) {
      if (members.isNotEmpty) _membersMemo = members;
      return members;
    }).whenComplete(() => _membersInFlight = null);
  }

  Future<List<Member>> _loadMembers() async {
    final db = await _db.openMembersDb();
    if (await _isMembersCacheFresh(db)) {
      return _loadMembersFromDb(db);
    }
    return _fetchAndCacheMembers(db);
  }

  Future<Member?> getMemberById(int memberId) async {
    final db = await _db.openMembersDb();
    final rows = await db.query(
      'members',
      where: 'id = ?',
      whereArgs: [memberId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Member.fromDb(rows.first);
  }

  Future<Map<String, int>> getSpeakerAliasMemberIds(
    Iterable<String> aliasKeys,
  ) async {
    final keys = aliasKeys.where((k) => k.trim().isNotEmpty).toSet().toList();
    if (keys.isEmpty) return const <String, int>{};

    final db = await _db.openMembersDb();
    final placeholders = List.filled(keys.length, '?').join(',');
    final rows = await db.query(
      'speaker_aliases',
      columns: ['alias_key', 'member_id'],
      where: 'alias_key IN ($placeholders)',
      whereArgs: keys,
    );

    return {
      for (final row in rows)
        (row['alias_key'] as String): (row['member_id'] as num).toInt(),
    };
  }

  Future<void> saveSpeakerAliasMemberIds(
      Map<String, int> aliasToMemberId) async {
    if (aliasToMemberId.isEmpty) return;

    final db = await _db.openMembersDb();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final batch = db.batch();
    for (final entry in aliasToMemberId.entries) {
      final key = entry.key.trim();
      if (key.isEmpty) continue;
      batch.insert(
        'speaker_aliases',
        {
          'alias_key': key,
          'member_id': entry.value,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  /// Who said [paragraph] in the Commons debate headed [title] on [date],
  /// for words since repeated in the Lords. Null unless the record matches.
  Future<Speech?> findRepeatedStatementSpeaker({
    required String date,
    required String title,
    required String paragraph,
  }) async {
    for (final id in await _hansardApi.findCommonsDebateIds(date, title)) {
      final speeches = await _hansardApi.fetchDebateSpeeches(id, title);
      final speaker =
          originalSpeaker(attributeContinuations(speeches), paragraph);
      if (speaker != null) return speaker;
    }
    return null;
  }

  /// Speeches for the sitting on [date] (YYYY-MM-DD), local-first.
  ///
  /// A cached day is served as-is unless it may have been cached before
  /// Hansard finished publishing it (see [_isSittingCacheStale]), in which
  /// case it is re-fetched, falling back to the cached rows when offline.
  /// Concurrent calls for the same date share one fetch.
  Future<List<Speech>> getSpeeches(String date) {
    final inflight = _speechesInFlight[date];
    if (inflight != null) return inflight;
    final future = _getSpeechesUncoalesced(date);
    _speechesInFlight[date] = future;
    return future.whenComplete(() => _speechesInFlight.remove(date));
  }

  Future<List<Speech>> _getSpeechesUncoalesced(String date) async {
    final alreadyCached = await _db.sittingDbExists(date);
    if (!alreadyCached) return _fetchAndCacheSitting(date);
    await _db.touchSitting(date);

    final cached = await _loadSpeechesFromDb(date);
    // Rows cached before root_debate_id existed can't be grouped by root
    // debate — re-fetch the day once to backfill.
    final isLegacy = cached.any(_isLegacyRow);
    if (!isLegacy && !await _isSittingCacheStale(date, cached)) return cached;
    try {
      return await _fetchAndCacheSitting(date);
    } catch (_) {
      if (cached.isEmpty) rethrow;
      return cached;
    }
  }

  /// The saved copy of [date]'s speeches without any network check, or
  /// `null` when there is no usable copy (not cached, or a legacy cache that
  /// [getSpeeches] would re-fetch anyway). Lets screens render instantly
  /// while [getSpeeches] re-checks a day that may still be publishing.
  Future<List<Speech>?> getCachedSpeeches(String date) async {
    if (!await _db.sittingDbExists(date)) return null;
    final cached = await _loadSpeechesFromDb(date);
    if (cached.any(_isLegacyRow)) return null;
    return cached;
  }

  /// Re-fetches [date] from Hansard regardless of cache state (pull to
  /// refresh). Throws on network failure, leaving the cache untouched.
  Future<void> refreshSitting(String date) async {
    await _speechesInFlight[date];
    await _fetchAndCacheSitting(date);
  }

  /// Hansard publishes a sitting progressively through the day and settles
  /// it by the following morning. A cache written before then may be partial
  /// (or empty, if the day was opened before anything was published), so it
  /// is re-checked — at most once per [_recentSittingRecheck].
  Future<bool> _isSittingCacheStale(String date, List<Speech> cached) async {
    final day = DateTime.tryParse(date);
    if (day == null) return false;
    final settledAt = DateTime(day.year, day.month, day.day + 1, 12);
    final fetchedAt = await _sittingFetchedAt(date);
    final now = DateTime.now();
    if (fetchedAt == null) {
      // Predates fetch tracking: only worth re-checking if it's recent or
      // came back empty.
      return cached.isEmpty || now.difference(day).inDays < 7;
    }
    if (!fetchedAt.isBefore(settledAt)) return false;
    return now.difference(fetchedAt) >= _recentSittingRecheck;
  }

  Future<DateTime?> _sittingFetchedAt(String date) async {
    final db = await _db.openSittingDb(date);
    final rows = await db.query(
      'meta',
      where: 'key = ?',
      whereArgs: ['fetched_at'],
    );
    if (rows.isEmpty) return null;
    final ms = int.tryParse(rows.first['value'] as String? ?? '');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<Map<String, dynamic>?> fetchMemberDetail(int id) =>
      _membersApi.fetchMemberDetail(id);

  Future<Map<String, dynamic>?> fetchMemberBiography(int id) =>
      _membersApi.fetchMemberBiography(id);

  /// One page of a member's spoken contributions, newest first, with the
  /// total on record.
  Future<({List<Map<String, dynamic>> items, int total})>
      fetchMemberContributions(int memberId, {int skip = 0, int take = 20}) =>
          _hansardApi.fetchMemberContributions(
            memberId,
            skip: skip,
            take: take,
          );

  Future<List<Map<String, dynamic>>> fetchMemberVoting(
    int memberId, {
    int house = 1,
    int page = 1,
  }) =>
      _membersApi.fetchMemberVoting(memberId, house: house, page: page);

  /// The boundary of one Westminster constituency, by name. Empty when the
  /// name doesn't match a 2024 seat or the boundary service is unreachable —
  /// callers simply omit the map.
  Future<List<BoundaryPolygon>> fetchConstituencyBoundary(
    String constituencyName,
  ) async {
    try {
      return await _boundaryService.loadConstituencyBoundary(constituencyName);
    } catch (_) {
      return const [];
    }
  }

  /// The latest general-election result for a constituency (by name), or null
  /// when the seat can't be resolved or has no published result.
  Future<ConstituencyElectionResult?> fetchConstituencyResult(
    String constituencyName,
  ) async {
    final id = await _membersApi.fetchConstituencyId(constituencyName);
    if (id == null) return null;
    return _membersApi.fetchLatestElectionResult(id);
  }

  Future<Member?> fetchAndCacheMemberById(int id) async {
    final detail = await _membersApi.fetchMemberDetail(id);
    if (detail == null) return null;
    try {
      final member = Member.fromApiJson({'value': detail});
      final db = await _db.openMembersDb();
      await db.insert(
        'members',
        member.toDb(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      final memo = _membersMemo;
      if (memo != null) {
        _membersMemo = [
          for (final m in memo)
            if (m.id != member.id) m,
          member,
        ];
      }
      return member;
    } catch (_) {
      return null;
    }
  }

  Future<List<Debate>> getDebatesForDate(String date) async {
    if (!await _db.sittingDbExists(date)) return const [];
    final db = await _db.openSittingDb(date);
    final rows = await db.query('debates', orderBy: 'order_idx ASC');
    return rows.map(Debate.fromDb).toList();
  }

  /// Searches locally cached debate titles for [query], newest sittings first.
  ///
  /// Returns maps with keys: debateId, title, house, section, date.
  Future<List<Map<String, dynamic>>> searchCachedDebates(
    String query, {
    int limit = 40,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final dates = await _db.cachedSittingDates();
    if (dates.isEmpty) return const [];
    final matches = <Map<String, dynamic>>[];
    final needle = trimmed.toLowerCase();
    for (final date in dates) {
      final db = await _db.openSittingDb(date);
      final rows = await db.query(
        'debates',
        columns: ['id', 'title', 'house', 'section', 'order_idx'],
        where: 'LOWER(title) LIKE ?',
        whereArgs: ['%$needle%'],
        orderBy: 'order_idx ASC',
      );
      for (final row in rows) {
        final title = (row['title'] as String?)?.trim() ?? '';
        if (title.isEmpty) continue;
        matches.add({
          'debateId': row['id'],
          'title': title,
          'house': row['house'],
          'section': row['section'],
          'date': date,
        });
        if (matches.length >= limit) return matches;
      }
    }
    return matches;
  }

  /// Searches debate titles across all of Hansard (not just cached days).
  Future<List<Map<String, dynamic>>> searchHansardDebates(
    String query, {
    int limit = 20,
  }) =>
      _hansardApi.searchDebates(query, take: limit);

  Future<bool> isSittingCached(String date) => _db.sittingDbExists(date);

  Future<bool> hasSittingData(String date) async {
    final alreadyCached = await _db.sittingDbExists(date);
    if (alreadyCached) {
      final cachedSpeeches = await _loadSpeechesFromDb(date);
      return cachedSpeeches.isNotEmpty;
    }

    final debates = await _hansardApi.fetchSittingDebates(date);
    return debates.isNotEmpty;
  }

  Future<DateTime?> getPreviousSittingDate(String date) async {
    final linked = await _hansardApi.fetchLinkedSittingDates(date);
    return linked.previousSittingDate;
  }

  Future<DateTime?> getNextSittingDate(String date) async {
    final linked = await _hansardApi.fetchLinkedSittingDates(date);
    return linked.nextSittingDate;
  }

  /// Returns the set of sitting dates (normalised to midnight) in [month] of
  /// [year] across both houses, fetched in one request per house via the
  /// Hansard calendar endpoint.
  Future<Set<DateTime>> getSittingDates(int year, int month) async {
    final perHouse = await Future.wait([
      for (final house in const ['Commons', 'Lords'])
        _hansardApi.fetchSittingCalendar(year, month, house),
    ]);
    return {for (final dates in perHouse) ...dates};
  }

  /// Returns the named non-sitting periods (recesses, holiday adjournments,
  /// dissolution) overlapping [month] of [year], across both houses, via the
  /// What's On API. Best-effort: an unreachable API yields an empty list.
  Future<List<RecessPeriod>> getRecessPeriods(int year, int month) async {
    final firstDay = _formatCalendarDate(DateTime(year, month, 1));
    final lastDay = _formatCalendarDate(DateTime(year, month + 1, 0));
    final perHouse = await Future.wait([
      for (final house in const ['Commons', 'Lords'])
        _whatsOnApi.fetchNonSittingPeriods(
          startDate: firstDay,
          endDate: lastDay,
          house: house,
        ),
    ]);
    return [for (final periods in perHouse) ...periods];
  }

  static String _formatCalendarDate(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  Future<bool> _isMembersCacheFresh(Database db) async {
    final rows = await db.query(
      'meta',
      where: 'key = ?',
      whereArgs: ['last_fetched'],
      limit: 1,
    );
    if (rows.isEmpty) return false;

    final ts = int.tryParse(rows.first['value'] as String? ?? '0') ?? 0;
    final lastFetched = DateTime.fromMillisecondsSinceEpoch(ts, isUtc: true);
    return DateTime.now().toUtc().difference(lastFetched) < _membersCacheTtl;
  }

  Future<List<Member>> _loadMembersFromDb(Database db) async {
    final rows = await db.query('members', orderBy: 'name ASC');
    return rows.map(Member.fromDb).toList();
  }

  Future<List<Member>> _fetchAndCacheMembers(Database db) async {
    final members = await _membersApi.fetchAllMembers();
    if (members.isEmpty) {
      return _loadMembersFromDb(db);
    }

    // One batch (a single transaction and platform-channel call) rather than
    // one awaited insert per member: on a phone each await is a round trip
    // to the native SQLite plugin, which made the first launch crawl.
    final batch = db.batch();
    batch.delete('members');
    for (final m in members) {
      batch.insert(
        'members',
        m.toDb(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    batch.insert(
      'meta',
      {
        'key': 'last_fetched',
        'value': DateTime.now().toUtc().millisecondsSinceEpoch.toString(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await batch.commit(noResult: true);

    return members;
  }

  Future<List<Speech>> _fetchAndCacheSitting(String date) async {
    final debates = await _hansardApi.fetchSittingDebates(date);

    // Download every root concurrently (bounded), then parse in document
    // order so the order index chains across roots exactly as before.
    final bodies = <Map<String, dynamic>?>[];
    for (var i = 0; i < debates.length; i += _debateFetchConcurrency) {
      final batch = debates.skip(i).take(_debateFetchConcurrency);
      bodies.addAll(
        await Future.wait(batch.map((d) => _hansardApi.fetchDebateJson(d.id))),
      );
    }

    final speeches = <Speech>[];
    var nextOrderIndex = 0;
    for (var i = 0; i < debates.length; i++) {
      final body = bodies[i];
      if (body == null) continue;
      final debate = debates[i];
      final debateSpeeches = _hansardApi.parseDebateSpeeches(
        body,
        debate.id,
        debate.title,
        startOrderIndex: nextOrderIndex,
      );
      if (debateSpeeches.isNotEmpty) {
        nextOrderIndex = debateSpeeches.last.orderIndex + 1;
      }
      speeches.addAll(debateSpeeches);
    }

    await _persistSitting(date, debates, speeches);
    return speeches;
  }

  Future<void> _persistSitting(
    String date,
    List<Debate> debates,
    List<Speech> speeches,
  ) async {
    final db = await _db.openSittingDb(date);
    // A busy day is thousands of speech rows. Committing them as one batch
    // (atomic, like the transaction it replaces) is a single native call
    // instead of one per row, which dominated first-open time on phones.
    final batch = db.batch();
    // A refresh re-persists the whole day; clear first so rows that no
    // longer exist upstream don't linger.
    batch.delete('speeches');
    batch.delete('debates');
    for (final d in debates) {
      batch.insert(
        'debates',
        d.toDb(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    for (final s in speeches) {
      batch.insert(
        'speeches',
        s.toDb(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    batch.insert(
      'meta',
      {
        'key': 'fetched_at',
        'value': '${DateTime.now().millisecondsSinceEpoch}',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await batch.commit(noResult: true);
  }

  Future<List<Speech>> _loadSpeechesFromDb(String date) async {
    final db = await _db.openSittingDb(date);
    // rowid preserves insertion (= fetch/document) order even for legacy
    // rows, whose order_idx restarts at 0 for every root debate and would
    // interleave the day's debates if sorted on.
    final rows = await db.query(
      'speeches',
      orderBy: 'rowid ASC',
    );
    return rows.map(Speech.fromDb).toList();
  }

  Future<int> wipeDebateCache() => _db.wipeDebateCache();

  /// Deletes the least recently opened sitting days beyond the on-disk cap
  /// (see [DatabaseService.evictSittings]). Days being fetched right now are
  /// left alone. Returns the number of days deleted.
  Future<int> evictOldSittings() =>
      _db.evictSittings(protect: _speechesInFlight.keys.toSet());

  /// Deletes cached map boundary geometry (constituencies + councils).

  /// Deletes cached council data: the councillor list and the control table.
  Future<int> clearCouncilData() async {
    final councillors = await _councillorService.clearCache();
    final control = await _councilControlService.clearCache();
    return councillors + control;
  }

  /// Clears cached MP profiles, forcing a re-fetch on next read.
  Future<int> clearCachedMembers() {
    _membersMemo = null;
    return _db.wipeMembersCache();
  }

  /// Clears cached bills and laws data. Returns the number of items cleared.
  int clearBillsCache() {
    _recentBillsCache = null;
    _recentBillsCachedAt = null;
    _comingUpBillsCache = null;
    _comingUpBillsCachedAt = null;
    return _billsApi.clearCache();
  }

  void dispose() {
    _membersApi.dispose();
    _hansardApi.dispose();
    _liveApi.dispose();
    _billsApi.dispose();
    _lordsVotesApi.dispose();
    _councilControlService.dispose();
    _councillorService.dispose();
    _councillorEnrichmentService.dispose();
  }

  /// Cached before something the reader needs was stored.
  static bool _isLegacyRow(Speech s) =>
      s.rootDebateId == null || (s.hrsTag == 'Question' && s.uin == null);
}
