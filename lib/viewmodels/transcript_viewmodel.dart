import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/debate.dart';
import '../models/member.dart';
import '../models/parliament_live_event.dart';
import '../models/speech.dart';
import '../services/parliamentary_data_service.dart';
import '../utils/repeated_statement.dart';
import '../utils/bill_helpers.dart';
import '../utils/member_lookup_index.dart';
import '../utils/parliament_live.dart' as live_url;
import '../utils/party_tokens.dart';
import '../utils/speaker_identity.dart';
import '../utils/speech_normaliser.dart';
import '../utils/speech_share.dart';
import '../utils/speech_timecodes.dart';

/// The launch URL (always) and optional inline player URL for embedding a
/// parliamentlive.tv video for the current transcript.
class ParliamentLiveTarget {
  final Uri launchUrl;
  final Uri? inlineUrl;
  final String title;
  final bool hasDirectEvent;

  const ParliamentLiveTarget({
    required this.launchUrl,
    required this.inlineUrl,
    required this.title,
    required this.hasDirectEvent,
  });
}

/// Represents a unique speaker and the index of their first speech in the
/// current transcript list (used for Jump-to-Member scrolling).
class SpeakerEntry {
  final String name;
  final int? memberId;
  final int firstSpeechIndex;

  const SpeakerEntry({
    required this.name,
    required this.memberId,
    required this.firstSpeechIndex,
  });
}

/// How much one person said during Prime Minister's Questions.
class FloorSpeaker {
  final int? memberId;
  final String name;
  final Member? member;

  /// Party as Hansard printed it, else the member's current party.
  final String party;
  final bool isPrimeMinister;
  final int words;

  const FloorSpeaker({
    required this.memberId,
    required this.name,
    required this.member,
    required this.party,
    required this.isPrimeMinister,
    required this.words,
  });
}

/// View-model for the transcript screen.
///
/// Loads speeches for a given sitting date, and exposes:
///  - the full ordered list of [Speech] objects for the SliverList.
///  - a deduplicated [speakers] list for the Jump-to-Member drawer.
///  - per-member profile data (portrait URL, party) from the local members DB.
class TranscriptViewModel extends ChangeNotifier {
  final ParliamentaryDataService _service;
  final String date;

  /// When set, only speeches belonging to this root debate are shown.
  final String? initialDebateId;

  TranscriptViewModel(this._service,
      {required this.date, this.initialDebateId});

  List<Speech> _speeches = [];
  final Map<int, Member> _memberCache = {};
  final Map<String, Member> _speechMemberCache = {};
  List<SpeakerEntry> _speakers = [];
  List<TimeAnchor> _timeAnchors = const [];
  int? _sittingStartSeconds;
  String? _primaryDebateTitle;
  String _metBody = 'House';
  int? _pmqsStartIndex;
  List<FloorSpeaker> _floor = const [];
  String? _relatedBillTitle;
  int? _relatedBillId;

  /// "Commons", "Lords", "Commons & Lords", or null if unknown.
  String? _primaryHouse;
  String? _primarySection;
  bool _isLoading = false;
  String? _error;
  bool _isDisposed = false;

  List<Speech> get speeches => List.unmodifiable(_speeches);

  /// The page for [speech] on the Hansard website.
  String hansardUrlFor(Speech speech) => hansardUrl(
        house: _houseByDebateId[speech.rootDebateId] ??
            _houseByDebateId[speech.debateId] ??
            _primaryHouse ??
            '',
        date: date,
        debateId: speech.debateId,
        debateTitle: speech.debateTitle,
        contributionId: speech.externalId,
      );
  Map<String, String> _houseByDebateId = const {};
  Map<int, Member> get memberCache => Map.unmodifiable(_memberCache);
  List<SpeakerEntry> get speakers => List.unmodifiable(_speakers);
  String? get primaryDebateTitle => _primaryDebateTitle;
  String? get relatedBillTitle => _relatedBillTitle;
  int? get relatedBillId => _relatedBillId;
  bool get hasRelatedBill => _relatedBillTitle != null;
  String? get primaryHouse => _primaryHouse;
  String? get primarySection => _primarySection;
  String? get sittingStartTimeLabel => _sittingStartSeconds != null
      ? formatSecondsAsClockMinute(_sittingStartSeconds!)
      : null;
  String? get sittingStartTimecode => _sittingStartSeconds != null
      ? formatSecondsAsTimecode(_sittingStartSeconds!)
      : null;
  /// Who [sittingStartTimeLabel] is about: "House" or "Committee".
  String get metBody => _metBody;

  /// True when the loaded debate is Prime Minister's Questions. Hansard can
  /// file it under the same root as the questions before it, so it counts
  /// when PMQs is most of what is shown.
  bool get isPmqs => _pmqsStartIndex != null;

  /// Index of the first PMQs speech in [speeches].
  int? get pmqsStartIndex => _pmqsStartIndex;

  /// Everyone who spoke at PMQs, the Prime Minister first and then by words.
  /// The Speaker is left out.
  List<FloorSpeaker> get pmqsFloor => _floor;

  /// Time the debate on screen began.
  String? get debateStartTimeLabel {
    final seconds = interpolateSecondsAtPosition(
      _timeAnchors,
      (_pmqsStartIndex ?? 0).toDouble(),
    );
    return seconds == null ? null : formatSecondsAsClockMinute(seconds);
  }

  bool get isLoading => _isLoading;
  String? get error => _error;

  /// Loads speeches for [date].
  ///
  /// A saved copy is shown straight away; the data service then re-checks
  /// the day if it may still have been publishing when saved, and the
  /// transcript updates in place only if that brought new rows. The bill
  /// lookup behind the "Bill" tab runs afterwards so it never holds up the
  /// transcript (it is a network call, and offline it would wait out the
  /// timeout).
  Future<void> loadSpeeches() async {
    _isLoading = true;
    _error = null;
    if (!_isDisposed) notifyListeners();

    try {
      final cached = await _service.getCachedSpeeches(date);
      if (cached != null && cached.isNotEmpty) {
        await _applySpeeches(cached);
        _isLoading = false;
        if (!_isDisposed) notifyListeners();
        List<Speech>? fresh;
        try {
          fresh = await _service.getSpeeches(date);
        } catch (_) {
          fresh = null; // Offline: the saved copy stands.
        }
        if (fresh != null && !_sameSpeeches(cached, fresh)) {
          await _applySpeeches(fresh);
        }
      } else {
        await _applySpeeches(await _service.getSpeeches(date));
      }
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      if (!_isDisposed) notifyListeners();
    }
    await _resolveRelatedBillId();
  }

  Future<void> _applySpeeches(List<Speech> allRawSpeeches) async {
    final debates = await _service.getDebatesForDate(date);
    final rootIds = debates.map((d) => d.id).toSet();
    _houseByDebateId = {for (final d in debates) d.id: d.house};

    final rawSpeeches = initialDebateId != null
        ? _speechesForRootDebate(allRawSpeeches, rootIds, initialDebateId!)
        : allRawSpeeches;

    final announcement =
        _findSittingStart(allRawSpeeches, rawSpeeches, debates);
    _sittingStartSeconds = announcement?.sittingStartSeconds;
    _metBody = (announcement?.speechText.toLowerCase().contains('committee') ??
            false)
        ? 'Committee'
        : 'House';

    final normalised = normaliseSpeeches(raw: rawSpeeches, date: date);
    _speeches = normalised.speeches;
    _timeAnchors =
        _sectionAnchors(allRawSpeeches, rootIds) ?? normalised.anchors;
    _primaryDebateTitle = _computePrimaryDebateTitle(_speeches);
    _pmqsStartIndex = _findPmqsStart(_speeches);
    // A root made of several parts is named after the root, not whichever
    // part happens to have the most speeches.
    if (_speeches.map((s) => s.debateTitle.trim()).toSet().length > 1) {
      for (final debate in debates) {
        if (debate.id == initialDebateId && debate.title.trim().isNotEmpty) {
          _primaryDebateTitle = debate.title.trim();
        }
      }
    }
    if (_pmqsStartIndex != null) {
      _primaryDebateTitle = "Prime Minister's Questions";
    }
    _primaryHouse = _computePrimaryHouseFromDebates(debates);
    _primarySection = _computePrimarySectionFromDebates(debates);
    _relatedBillTitle = detectBillTitle(_primaryDebateTitle ?? '');
    await _loadMemberProfiles();
    _buildSpeakersIndex();
    _floor = _buildFloor();
    unawaited(_nameRepeatedStatements(_speeches));
  }

  /// Puts a name to words repeated from the Commons. It needs that day's
  /// record, so it happens after the debate is on screen, and the words stay
  /// unnamed if it can't be matched.
  Future<void> _nameRepeatedStatements(List<Speech> speeches) async {
    var changed = false;
    final named = [...speeches];
    for (var i = 1; i < named.length; i++) {
      if (!named[i].isQuotedText || named[i - 1].isQuotedText) continue;
      final cited = citedSittingDate(named[i - 1].speechText, date);
      if (cited == null) continue;
      Speech? speaker;
      try {
        speaker = await _service.findRepeatedStatementSpeaker(
          date: cited,
          title: named[i].debateTitle,
          paragraph: named[i].speechText,
        );
      } catch (_) {
        // Offline, or Hansard unwell: the words still read without a name.
      }
      if (speaker == null) continue;
      for (var j = i; j < named.length && named[j].isQuotedText; j++) {
        named[j] = named[j].asQuotedText(from: speaker.attributedTo);
        changed = true;
      }
    }
    if (!changed || _isDisposed || !identical(speeches, _speeches)) return;
    _speeches = named;
    notifyListeners();
  }

  /// For a part of a debate (one question, say), times are read off the whole
  /// debate's timeline: the part on its own often starts with no timecode, or
  /// with a stale one. Null when the view is not showing a part.
  List<TimeAnchor>? _sectionAnchors(List<Speech> all, Set<String> rootIds) {
    final wanted = initialDebateId;
    if (wanted == null || rootIds.contains(wanted) || _speeches.isEmpty) {
      return null;
    }
    final root = _speeches.first.rootDebateId;
    if (root == null) return null;
    final whole = normaliseSpeeches(
      raw: _speechesForRootDebate(all, rootIds, root),
      date: date,
    );
    final offset = whole.speeches.indexWhere((s) => s.id == _speeches.first.id);
    if (offset < 0) return null;
    return [
      for (final a in whole.anchors)
        TimeAnchor(
          index: a.index - offset,
          secondsSinceMidnight: a.secondsSinceMidnight,
        ),
    ];
  }

  /// The "met at" announcement for the place the shown debate was held. The
  /// day's speeches also cover Westminster Hall, committees and the Lords,
  /// which all sit at their own times.
  static Speech? _findSittingStart(
    List<Speech> all,
    List<Speech> shown,
    List<Debate> debates,
  ) {
    final venues = {for (final d in debates) d.id: '${d.house}|${d.section}'};
    String? venueOf(Speech s) => venues[s.rootDebateId] ?? venues[s.debateId];

    String? venue;
    for (final speech in shown) {
      venue = venueOf(speech);
      if (venue != null) break;
    }
    for (final speech in all) {
      if (!speech.isSittingStartAnnouncement) continue;
      if (speech.sittingStartSeconds == null) continue;
      if (venue == null || venueOf(speech) == venue) return speech;
    }
    return null;
  }

  static const _pmqsTitles = {'engagements', "prime minister's questions"};

  int? _findPmqsStart(List<Speech> speeches) {
    if (initialDebateId == null) return null;
    final start = speeches.indexWhere(
      (s) => _pmqsTitles.contains(
        s.debateTitle.trim().toLowerCase().replaceAll('\u2019', "'"),
      ),
    );
    if (start < 0 || (speeches.length - start) * 2 <= speeches.length) {
      return null;
    }
    return start;
  }

  List<FloorSpeaker> _buildFloor() {
    final start = _pmqsStartIndex;
    if (start == null) return const [];
    final words = <Object, int>{};
    final first = <Object, FloorSpeaker>{};
    final primeMinisters = <Object>{};
    for (final speech in _speeches.skip(start)) {
      if (!speech.hasNamedSpeaker ||
          speech.isCollectiveSpeaker ||
          speech.isAction ||
          speech.isDivision) {
        continue;
      }
      final member = memberForSpeech(speech);
      final identity = speakerIdentityFor(speech, member);
      if (isSpeakerRole(identity)) continue;
      final id = speech.memberId ?? member?.id;
      final Object key = id ?? identity.name;
      if (identity.title.toLowerCase() == 'the prime minister') {
        primeMinisters.add(key);
      }
      words[key] = (words[key] ?? 0) +
          speech.speechText
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .length;
      first.putIfAbsent(
        key,
        () => FloorSpeaker(
          memberId: id,
          name: identity.name,
          member: member,
          party: identity.partyFromAttribution.isNotEmpty
              ? identity.partyFromAttribution
              : (member?.party ?? ''),
          isPrimeMinister: false,
          words: 0,
        ),
      );
    }
    final floor = [
      for (final entry in first.entries)
        FloorSpeaker(
          memberId: entry.value.memberId,
          name: entry.value.name,
          member: entry.value.member,
          party: entry.value.party,
          isPrimeMinister: primeMinisters.contains(entry.key),
          words: words[entry.key]!,
        ),
    ];
    floor.sort((a, b) {
      if (a.isPrimeMinister != b.isPrimeMinister) {
        return a.isPrimeMinister ? -1 : 1;
      }
      return b.words.compareTo(a.words);
    });
    return floor;
  }

  static bool _sameSpeeches(List<Speech> a, List<Speech> b) =>
      a.length == b.length &&
      (a.isEmpty || (a.first.id == b.first.id && a.last.id == b.last.id));

  Future<void> _resolveRelatedBillId() async {
    final title = _relatedBillTitle;
    if (title == null) {
      _relatedBillId = null;
      return;
    }
    try {
      _relatedBillId = await _service.findBillId(title);
    } catch (_) {
      _relatedBillId = null;
    }
    if (!_isDisposed) notifyListeners();
  }

  /// Returns the index of the first speech belonging to [debateId], or null.
  int? firstIndexForDebate(String debateId) {
    for (int i = 0; i < _speeches.length; i++) {
      if (_speeches[i].debateId == debateId) return i;
    }
    return null;
  }

  /// Returns the [Member] associated with [memberId], or `null` if unknown.
  Member? memberFor(int? memberId) {
    if (memberId == null) return null;
    return _memberCache[memberId];
  }

  /// Returns a member profile for a speech, including name-match fallback.
  Member? memberForSpeech(Speech speech) {
    if (speech.memberId != null) {
      return _memberCache[speech.memberId!];
    }
    return _speechMemberCache[speech.id];
  }

  /// Returns an interpolated `HH:MM` time estimate for transcript position.
  ///
  /// [position] is typically the top visible speech index, optionally including
  /// a fractional part within that item (e.g. `12.4`).
  String? estimatedTimeAtPosition(double position) {
    final seconds = interpolateSecondsAtPosition(_timeAnchors, position);
    if (seconds == null) return null;
    return formatSecondsAsClockMinute(seconds);
  }

  /// Returns an interpolated `HH:MM` estimate for a specific speech index.
  String? estimatedTimeForSpeechIndex(int index) {
    return estimatedTimeAtPosition(index.toDouble());
  }

  /// Hansard timecode (`HH:MM:SS`) for deep-linking the currently loaded
  /// transcript to parliamentlive.tv: the cleaned timeline's time at its
  /// first speech. Raw per-speech `Timecode`s are not read directly — they
  /// can be stale — but feed that timeline (see `cleanTimeAnchors`).
  String? get parliamentLiveStartTimecode {
    final anchoredSeconds = interpolateSecondsAtPosition(_timeAnchors, 0);
    if (anchoredSeconds == null) return null;
    return formatSecondsAsTimecode(anchoredSeconds);
  }

  /// Debate-specific Hansard timecode (`HH:MM:SS`) for parliamentlive deep-linking.
  ///
  /// When [debateTitle] is provided, this scopes lookup to that debate's first
  /// speech in the loaded transcript so chamber-wide videos shared by
  /// multiple debates start at the right point.
  String? parliamentLiveStartTimecodeForDebateTitle(String? debateTitle) {
    final target = debateTitle?.trim();
    if (target == null || target.isEmpty) return parliamentLiveStartTimecode;

    final firstMatchIndex =
        _speeches.indexWhere((s) => s.debateTitle.trim() == target);
    if (firstMatchIndex < 0) return parliamentLiveStartTimecode;
    final anchoredSeconds =
        interpolateSecondsAtPosition(_timeAnchors, firstMatchIndex.toDouble());
    if (anchoredSeconds == null) return null;
    return formatSecondsAsTimecode(anchoredSeconds);
  }

  /// Human-readable HH:MM label for the parliamentlive deep-link start time
  /// of [debateTitle]. Returns `null` when no anchored time is available.
  String? parliamentLiveStartLabelForDebateTitle(String? debateTitle) {
    final timecode = parliamentLiveStartTimecodeForDebateTitle(debateTitle);
    if (timecode == null) return null;
    final seconds = parseTimecodeToSeconds(timecode);
    if (seconds == null) return null;
    return formatSecondsAsClockMinute(seconds);
  }

  Future<ParliamentLiveTarget>? _liveTargetFuture;
  String? _liveTargetCacheKey;

  /// Resolves a parliamentlive.tv video for the loaded debate. Memoized for
  /// the lifetime of this view-model so repeated rebuilds don't refetch.
  Future<ParliamentLiveTarget> parliamentLiveTarget() {
    final debateTitle = (primaryDebateTitle ?? '').trim();
    final seekTimecode =
        parliamentLiveStartTimecodeForDebateTitle(debateTitle) ??
            sittingStartTimecode;
    final key =
        '$date|$debateTitle|${primaryHouse ?? ''}|${seekTimecode ?? ''}';
    if (_liveTargetFuture != null && _liveTargetCacheKey == key) {
      return _liveTargetFuture!;
    }
    _liveTargetCacheKey = key;
    _liveTargetFuture = _resolveParliamentLiveTarget(
      debateTitle: debateTitle,
      seekTimecode: seekTimecode,
    );
    return _liveTargetFuture!;
  }

  Future<ParliamentLiveEvent?>? _liveEventFuture;
  String? _liveEventCacheKey;

  /// Memoised parliamentlive.tv event lookup for [debateTitle]. Shared by the
  /// debate-level target and every per-speech target so the day's event list
  /// is fetched once, however many speeches are deep-linked.
  Future<ParliamentLiveEvent?> _liveEventForDebate(String debateTitle) {
    final key = '$date|$debateTitle|${primaryHouse ?? ''}';
    if (_liveEventFuture != null && _liveEventCacheKey == key) {
      return _liveEventFuture!;
    }
    _liveEventCacheKey = key;
    _liveEventFuture = _service.findLiveEventForDebate(
      date: date,
      debateTitle: debateTitle,
      house: primaryHouse,
    );
    return _liveEventFuture!;
  }

  /// Best available Hansard timecode (`HH:MM:SS`) for the speech at [index]
  /// in [speeches], used to deep-link that speech into parliamentlive.tv.
  ///
  /// Read off the cleaned timeline — exact where the speech's own timecode
  /// survived cleaning, interpolated otherwise — so it always matches the
  /// time label shown beside the speech. Returns `null` when [index] is out
  /// of range or no time can be derived.
  String? parliamentLiveTimecodeForSpeechIndex(int index) {
    if (index < 0 || index >= _speeches.length) return null;
    final anchoredSeconds =
        interpolateSecondsAtPosition(_timeAnchors, index.toDouble());
    if (anchoredSeconds == null) return null;
    return formatSecondsAsTimecode(anchoredSeconds);
  }

  /// Human-readable `HH:MM` label for [parliamentLiveTimecodeForSpeechIndex].
  String? parliamentLiveClockLabelForSpeechIndex(int index) {
    final timecode = parliamentLiveTimecodeForSpeechIndex(index);
    if (timecode == null) return null;
    final seconds = parseTimecodeToSeconds(timecode);
    if (seconds == null) return null;
    return formatSecondsAsClockMinute(seconds);
  }

  /// Resolves a parliamentlive.tv target that starts at the speech at
  /// [index]. Uses the same (memoised) event lookup as
  /// [parliamentLiveTarget]; only the `?in=` seek differs. Returns `null` when
  /// no timecode is available for the speech.
  ///
  /// When no direct event matches, the result is the day-search URL with
  /// [ParliamentLiveTarget.hasDirectEvent] false — callers should say so
  /// rather than implying the video starts at this speech.
  Future<ParliamentLiveTarget?> parliamentLiveTargetForSpeech(int index) async {
    final timecode = parliamentLiveTimecodeForSpeechIndex(index);
    if (timecode == null) return null;
    return _resolveParliamentLiveTarget(
      debateTitle: (primaryDebateTitle ?? '').trim(),
      seekTimecode: timecode,
    );
  }

  Future<ParliamentLiveTarget> _resolveParliamentLiveTarget({
    required String debateTitle,
    required String? seekTimecode,
  }) async {
    final event = await _liveEventForDebate(debateTitle);
    if (event != null) {
      final launchUrl = live_url.parliamentLiveEventUrl(
        event.guid,
        timecode: seekTimecode,
      );
      return ParliamentLiveTarget(
        launchUrl: launchUrl,
        inlineUrl: _inlineParliamentLiveUrl(launchUrl),
        title: event.title,
        hasDirectEvent: true,
      );
    }
    final launchUrl = live_url.parliamentLiveSearchUrl(
      date: date,
      house: primaryHouse,
    );
    return ParliamentLiveTarget(
      launchUrl: launchUrl,
      inlineUrl: null,
      title: date,
      hasDirectEvent: false,
    );
  }

  Uri? _inlineParliamentLiveUrl(Uri launchUrl) {
    if (!_supportsInlineWebView) return null;
    final guid = _eventGuidFromEventUrl(launchUrl);
    if (guid == null) return null;
    // Always embed the standalone player so the tray shows just the video and
    // its media controls — never the scrollable event page. Any `?in=` seek is
    // forwarded (both as a player query and via the parent URL) so the video
    // still starts at the debate's timecode where the player honours it.
    final timecode = launchUrl.queryParameters['in'];
    return live_url.parliamentLivePlayerUrl(
      guid,
      parentUrl: launchUrl,
      timecode: timecode == null
          ? null
          : live_url.parliamentLiveInstant(date, timecode),
    );
  }

  static bool get _supportsInlineWebView {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  static final RegExp _guidPattern = RegExp(
    r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$',
  );

  static String? _eventGuidFromEventUrl(Uri url) {
    if (url.host.toLowerCase() != 'parliamentlive.tv') return null;
    final segments = url.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length < 3) return null;
    if (segments[0].toLowerCase() != 'event' ||
        segments[1].toLowerCase() != 'index') {
      return null;
    }
    final guid = segments[2].toLowerCase();
    if (!_guidPattern.hasMatch(guid)) return null;
    return guid;
  }

  // ─── Private helpers ──────────────────────────────────────────────────────

  /// Builds the sorted [_speakers] list from [_speeches].
  void _buildSpeakersIndex() {
    final seen = <String>{};
    final result = <SpeakerEntry>[];

    for (int i = 0; i < _speeches.length; i++) {
      final s = _speeches[i];
      final key = s.memberName.isNotEmpty ? s.memberName : s.attributedTo;
      if (key.isNotEmpty && !seen.contains(key)) {
        seen.add(key);
        final matchedMemberId = s.memberId ?? _speechMemberCache[s.id]?.id;
        result.add(
          SpeakerEntry(
            name: key,
            memberId: matchedMemberId,
            firstSpeechIndex: i,
          ),
        );
      }
    }

    // Sort alphabetically for the drawer list.
    result.sort((a, b) => a.name.compareTo(b.name));
    _speakers = result;
  }

  /// Pre-fetches [Member] records for all member IDs in [_speeches].
  Future<void> _loadMemberProfiles() async {
    final ids = _speeches.map((s) => s.memberId).whereType<int>().toSet();

    for (final id in ids) {
      if (!_memberCache.containsKey(id)) {
        var member = await _service.getMemberById(id);
        member ??= await _service.fetchAndCacheMemberById(id);
        if (member != null) {
          _memberCache[id] = member;
        }
      }
    }

    final allMembers = await _service.getMembers();
    if (allMembers.isEmpty) return;
    final lookup = MemberLookupIndex(allMembers);
    final aliasKeys = <String>{};
    final aliasUpdates = <String, int>{};

    for (final speech in _speeches) {
      aliasKeys.addAll(_aliasKeysForSpeech(speech));
      if (speech.memberId != null) {
        final direct = _memberCache[speech.memberId!] ??
            lookup.memberById(speech.memberId!);
        if (direct != null) {
          for (final key in _aliasKeysForSpeech(speech)) {
            aliasUpdates[key] = direct.id;
          }
        }
      }
    }

    // Resolve "in the Chair" procedural speeches by name matching.
    for (final speech in _speeches) {
      final chairName = speech.inChairName;
      if (chairName == null) continue;
      final match =
          lookup.matchExact([chairName]) ?? lookup.matchFuzzy([chairName]);
      if (match != null) {
        _speechMemberCache[speech.id] = match;
        _memberCache[match.id] = match;
      }
    }

    final cachedAliases = await _service.getSpeakerAliasMemberIds(aliasKeys);

    for (final speech in _speeches) {
      final hasDirectMatch =
          speech.memberId != null && _memberCache.containsKey(speech.memberId!);
      if (hasDirectMatch || !speech.hasNamedSpeaker) continue;

      final partyHint = _partyHintForSpeech(speech);
      final keysForSpeech = _aliasKeysForSpeech(speech);

      Member? match;

      for (final key in keysForSpeech) {
        final memberId = cachedAliases[key];
        if (memberId == null) continue;
        match = _memberCache[memberId] ?? lookup.memberById(memberId);
        if (match != null) break;
      }

      match ??= lookup.matchExact(
        _personNameCandidatesForSpeech(speech),
        partyHint: partyHint,
      );

      match ??= lookup.matchFuzzy(
        _nameCandidatesForSpeech(speech),
        partyHint: partyHint,
      );

      if (match == null) continue;
      _speechMemberCache[speech.id] = match;
      _memberCache[match.id] = match;
      for (final key in keysForSpeech) {
        aliasUpdates[key] = match.id;
      }
    }

    await _service.saveSpeakerAliasMemberIds(aliasUpdates);
  }

  String _computePrimaryDebateTitle(List<Speech> speeches) {
    final counts = <String, int>{};
    final firstSeen = <String, int>{};
    int seq = 0;
    for (final speech in speeches) {
      final title = speech.debateTitle.trim();
      if (title.isEmpty) continue;
      counts[title] = (counts[title] ?? 0) + 1;
      firstSeen.putIfAbsent(title, () => seq++);
    }
    if (counts.isEmpty) return '';
    final sorted = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        if (byCount != 0) return byCount;
        return (firstSeen[a.key] ?? 0).compareTo(firstSeen[b.key] ?? 0);
      });
    return sorted.first.key;
  }

  /// Filters [speeches] (in order) to only those belonging to [rootDebateId].
  ///
  /// Speeches record their root directly ([Speech.rootDebateId]); legacy
  /// cache rows predating that column fall back to inheriting the most
  /// recently seen root debate in document order.
  static List<Speech> _speechesForRootDebate(
    List<Speech> speeches,
    Set<String> rootIds,
    String rootDebateId,
  ) {
    // Hansard search can link to a sub-debate (e.g. one question within
    // Oral Answers) rather than a root: show just that section's speeches.
    if (!rootIds.contains(rootDebateId)) {
      final wanted = rootDebateId.toUpperCase();
      final section = [
        for (final s in speeches)
          if (s.debateId.toUpperCase() == wanted) s,
      ];
      if (section.isNotEmpty) return section;
    }
    final result = <Speech>[];
    String? currentRoot;
    for (final speech in speeches) {
      if (rootIds.contains(speech.debateId)) {
        currentRoot = speech.debateId;
      }
      final recorded = speech.rootDebateId;
      final root = recorded != null && rootIds.contains(recorded)
          ? recorded
          : currentRoot;
      if (root == rootDebateId) {
        result.add(speech);
      }
    }
    return result;
  }

  String? _computePrimaryHouseFromDebates(List<Debate> debates) {
    if (debates.isEmpty) return null;
    final houseByDebateId = {for (final d in debates) d.id: d.house};

    // Count speeches per house to find the dominant one.
    final houseCounts = <String, int>{};
    for (final speech in _speeches) {
      final house = houseByDebateId[speech.debateId];
      if (house != null && house.isNotEmpty) {
        houseCounts[house] = (houseCounts[house] ?? 0) + 1;
      }
    }

    if (houseCounts.isEmpty) {
      // Fall back to distinct house values from debates.
      final houses = debates.map((d) => d.house).toSet();
      return houses.length == 1 ? houses.first : null;
    }
    if (houseCounts.length == 1) return houseCounts.keys.first;

    final total = houseCounts.values.fold(0, (a, b) => a + b);
    for (final entry in houseCounts.entries) {
      if (entry.value / total > 0.7) return entry.key;
    }
    return 'Commons & Lords';
  }

  String? _computePrimarySectionFromDebates(List<Debate> debates) {
    if (debates.isEmpty) return null;
    final sectionByDebateId = {for (final d in debates) d.id: d.section};

    if (initialDebateId != null) {
      // A single question isn't a root: it shares its root's section.
      final direct = sectionByDebateId[initialDebateId!] ??
          (_speeches.isEmpty
              ? null
              : sectionByDebateId[_speeches.first.rootDebateId]);
      return (direct == null || direct.trim().isEmpty) ? null : direct;
    }

    final rootIds = debates.map((d) => d.id).toSet();
    final sectionCounts = <String, int>{};
    String? currentRoot;

    for (final speech in _speeches) {
      if (rootIds.contains(speech.debateId)) {
        currentRoot = speech.debateId;
      }
      final root = speech.rootDebateId != null &&
              rootIds.contains(speech.rootDebateId)
          ? speech.rootDebateId
          : currentRoot;
      final section = sectionByDebateId[root ?? speech.debateId];
      if (section != null && section.trim().isNotEmpty) {
        sectionCounts[section] = (sectionCounts[section] ?? 0) + 1;
      }
    }

    if (sectionCounts.isEmpty) {
      final sections = debates
          .map((d) => d.section)
          .whereType<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toSet();
      return sections.length == 1 ? sections.first : null;
    }

    if (sectionCounts.length == 1) return sectionCounts.keys.first;
    final total = sectionCounts.values.fold(0, (a, b) => a + b);
    for (final entry in sectionCounts.entries) {
      if (entry.value / total > 0.7) return entry.key;
    }
    return null;
  }

  List<String> _nameCandidatesForSpeech(Speech speech) {
    final candidates = <String>[];
    final directName = speech.memberName.trim();
    if (directName.isNotEmpty && !_looksLikeOfficeTitle(directName)) {
      candidates.add(directName);
    }

    final attribution = speech.attributedTo.trim();
    if (attribution.isNotEmpty) {
      final lead = attribution.split('(').first.trim();
      if (lead.isNotEmpty && !_looksLikeOfficeTitle(lead)) candidates.add(lead);
      for (final match in RegExp(r'\(([^)]+)\)').allMatches(attribution)) {
        final bracketed = (match.group(1) ?? '').trim();
        if (bracketed.isEmpty) continue;
        if (canonicalPartyToken(bracketed) != null) continue;
        candidates.add(bracketed);
      }
    }
    return candidates.toSet().toList();
  }

  List<String> _personNameCandidatesForSpeech(Speech speech) {
    final candidates = <String>[];
    final directName = speech.memberName.trim();
    if (directName.isNotEmpty && !_looksLikeOfficeTitle(directName)) {
      candidates.add(directName);
    }

    final attribution = speech.attributedTo.trim();
    for (final match in RegExp(r'\(([^)]+)\)').allMatches(attribution)) {
      final bracketed = (match.group(1) ?? '').trim();
      if (bracketed.isEmpty) continue;
      if (canonicalPartyToken(bracketed) != null) continue;
      candidates.add(bracketed);
    }

    final lead = attribution.split('(').first.trim();
    if (lead.isNotEmpty && !_looksLikeOfficeTitle(lead)) {
      candidates.add(lead);
    }
    return candidates.toSet().toList();
  }

  List<String> _aliasKeysForSpeech(Speech speech) {
    final keys = <String>{};
    final attribution = speech.attributedTo.trim();
    if (attribution.isNotEmpty) {
      keys.add('attr:${_normalizeAliasKey(attribution)}');
      final lead = attribution.split('(').first.trim();
      if (lead.isNotEmpty && _looksLikeOfficeTitle(lead)) {
        keys.add('office:$date:${_normalizeAliasKey(lead)}');
      }
    }

    final name = speech.memberName.trim();
    if (name.isNotEmpty) {
      keys.add('name:${_normalizeAliasKey(name)}');
    }
    return keys.toList();
  }

  String _normalizeAliasKey(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  bool _looksLikeOfficeTitle(String value) {
    final v = value.toLowerCase().trim();
    if (v.startsWith('the ')) return true;
    return v.contains('secretary') ||
        v.contains('minister') ||
        v.contains('chancellor') ||
        v.contains('whip') ||
        v.contains('spokesperson') ||
        v.contains('attorney') ||
        v.contains('advocate') ||
        v.contains('commissioner') ||
        v.contains('speaker') ||
        v.contains('captain of') ||
        v.contains('comptroller') ||
        v.contains('adjutant') ||
        v.contains('treasurer of');
  }

  String? _partyHintForSpeech(Speech speech) {
    for (final match
        in RegExp(r'\(([^)]+)\)').allMatches(speech.attributedTo)) {
      final candidate = (match.group(1) ?? '').trim();
      final token = canonicalPartyToken(candidate);
      if (token != null) return token;
    }
    return null;
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
