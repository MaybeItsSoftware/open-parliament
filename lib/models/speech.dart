import '../utils/speech_timecodes.dart';

/// A single speech contribution made by a Member during a Parliamentary sitting.
class Speech {
  final String id;

  /// Hansard's public id for this contribution, used to link to it. Empty on
  /// rows cached before it was stored.
  final String externalId;

  /// A question's reference number, which Hansard prints beside it. Empty when
  /// there is none; `null` on rows cached before it was stored.
  final String? uin;
  final String debateId;
  final String debateTitle;

  /// The top-level Hansard section root this speech was fetched under.
  ///
  /// [debateId] identifies the innermost (possibly nested) debate node, which
  /// is often not itself a root of the day's section tree — e.g. a topical
  /// question under "Oral Answers to Questions". This field records the root,
  /// so speeches can be grouped per root debate without relying on document
  /// order. `null` on rows cached before the column existed.
  final String? rootDebateId;
  final String itemType;
  final String hrsTag;
  final int? memberId;
  final String memberName;
  final String attributedTo;
  final String speechText;
  final String? timecode;
  final int orderIndex;

  /// A further paragraph of the speech in the row above, which needs no name
  /// of its own. Worked out on read, never stored.
  final bool isContinuation;

  /// Given back to its speaker by position, so it is part of the speech that
  /// started above, even if someone interrupted in between. Never stored.
  final bool isFollowOn;

  /// Words repeated from the other House, printed without naming anyone.
  /// Worked out on read, never stored.
  final bool isQuotedText;

  /// On repeated words, who first said them in the Commons, as Hansard names
  /// them there. Looked up when the debate is opened, never stored.
  final String quotedFrom;

  const Speech({
    required this.id,
    this.externalId = '',
    this.uin,
    required this.debateId,
    required this.debateTitle,
    this.rootDebateId,
    this.itemType = 'Contribution',
    this.hrsTag = '',
    this.memberId,
    required this.memberName,
    required this.attributedTo,
    required this.speechText,
    this.timecode,
    required this.orderIndex,
    this.isContinuation = false,
    this.isQuotedText = false,
    this.isFollowOn = false,
    this.quotedFrom = '',
  });

  /// This paragraph as part of [speaker]'s speech.
  Speech attributedAs(Speech speaker, {required bool isContinuation}) => Speech(
        id: id,
        externalId: externalId,
        uin: uin,
        debateId: debateId,
        debateTitle: debateTitle,
        rootDebateId: rootDebateId,
        itemType: itemType,
        hrsTag: hrsTag,
        memberId: speaker.memberId,
        memberName: speaker.memberName,
        attributedTo: speaker.attributedTo,
        speechText: speechText,
        timecode: timecode,
        orderIndex: orderIndex,
        isContinuation: isContinuation,
        isFollowOn: true,
      );

  Speech withText(String text, {required String hrsTag}) => Speech(
        id: id,
        externalId: externalId,
        uin: uin,
        debateId: debateId,
        debateTitle: debateTitle,
        rootDebateId: rootDebateId,
        itemType: itemType,
        hrsTag: hrsTag,
        memberName: memberName,
        attributedTo: attributedTo,
        speechText: text,
        timecode: timecode,
        orderIndex: orderIndex,
      );

  Speech asQuotedText({String from = ''}) => Speech(
        id: id,
        externalId: externalId,
        uin: uin,
        debateId: debateId,
        debateTitle: debateTitle,
        rootDebateId: rootDebateId,
        itemType: itemType,
        hrsTag: hrsTag,
        memberName: memberName,
        attributedTo: attributedTo,
        speechText: speechText,
        timecode: timecode,
        orderIndex: orderIndex,
        isQuotedText: true,
        quotedFrom: from,
      );

  /// Parses a speech from the Hansard debates API JSON response.
  ///
  /// The `Value` field may contain HTML markup which is stripped to plain text.
  factory Speech.fromApiJson(
    Map<String, dynamic> json, {
    required String debateId,
    required String debateTitle,
    required int orderIndex,
    String? rootDebateId,
  }) {
    final itemType = _asString(json['ItemType']) ??
        _asString(json['itemType']) ??
        'Contribution';
    final hrsTag = _asString(json['HRSTag']) ?? _asString(json['hrsTag']) ?? '';
    final attribution = _asString(json['AttributedTo']) ??
        _asString(json['attributedTo']) ??
        '';
    final memberName = _asString(json['MemberName']) ??
        _asString(json['memberName']) ??
        attribution.split('(').first.trim();
    final rawMemberId = json['MemberId'] ?? json['memberId'];
    final rawText = _asString(json['Value']) ?? _asString(json['value']) ?? '';
    final parsedMemberId = _asInt(rawMemberId);
    final strippedText = _stripHtml(rawText);
    final rawTimecode =
        _asString(json['Timecode']) ?? _asString(json['timecode']);
    final effectiveTimecode = rawTimecode ??
        ((itemType.toLowerCase() == 'timestamp' && _isClockTime(strippedText))
            ? strippedText
            : null);

    return Speech(
      id: _asString(json['ItemId']) ??
          _asString(json['id']) ??
          '${debateId}_$orderIndex',
      externalId: _asString(json['ExternalId']) ?? '',
      uin: _asString(json['UIN']) ?? '',
      debateId: debateId,
      debateTitle: debateTitle,
      rootDebateId: rootDebateId,
      itemType: itemType,
      hrsTag: hrsTag,
      memberId: parsedMemberId,
      memberName: memberName,
      attributedTo: attribution,
      speechText: strippedText,
      timecode: effectiveTimecode,
      orderIndex: orderIndex,
    );
  }

  /// Restores a [Speech] from a SQLite row map.
  factory Speech.fromDb(Map<String, dynamic> row) {
    return Speech(
      id: (row['id'] as String?) ?? '',
      externalId: (row['external_id'] as String?) ?? '',
      uin: row['uin'] as String?,
      debateId: (row['debate_id'] as String?) ?? '',
      debateTitle: (row['debate_title'] as String?) ?? '',
      rootDebateId: row['root_debate_id'] as String?,
      itemType: (row['item_type'] as String?) ?? 'Contribution',
      hrsTag: (row['hrs_tag'] as String?) ?? '',
      memberId: row['member_id'] as int?,
      memberName: (row['member_name'] as String?) ?? '',
      attributedTo: (row['attributed_to'] as String?) ?? '',
      speechText: (row['speech_text'] as String?) ?? '',
      timecode: row['timecode'] as String?,
      orderIndex: (row['order_idx'] as int?) ?? 0,
    );
  }

  /// Serialises this speech for insertion into SQLite.
  Map<String, dynamic> toDb() => {
        'id': id,
        'external_id': externalId,
        'uin': uin,
        'debate_id': debateId,
        'debate_title': debateTitle,
        'root_debate_id': rootDebateId,
        'item_type': itemType,
        'hrs_tag': hrsTag,
        'member_id': memberId,
        'member_name': memberName,
        'attributed_to': attributedTo,
        'speech_text': speechText,
        'timecode': timecode,
        'order_idx': orderIndex,
      };

  /// True when the speech is attributed to a collective/anonymous entity
  /// rather than a named individual.
  bool get isCollectiveSpeaker {
    final a = attributedTo.trim();
    if (a.isEmpty) return false;
    return a == 'Hon. Members' ||
        a == 'Opposition Members' ||
        a == 'Government Members' ||
        a == 'Noble Lords' ||
        a.startsWith('An hon. Member') ||
        a.startsWith('Several hon. Members') ||
        a.startsWith('A noble Lord') ||
        a.startsWith('Noble Lords');
  }

  /// True when this is a Prayers debate entry (title is "Prayers").
  bool get isPrayers => debateTitle.trim().toLowerCase() == 'prayers';

  /// True when the text marks a procedural event or decision outcome (verbal vote outcome,
  /// question put, bill stage result, amendment disposition, etc.) without being a spoken speech.
  bool get isEventTag {
    if (isQuotedText) return false;
    if (hasNamedSpeaker && !isCollectiveSpeaker) return false;
    final t = speechText.trim();
    if (t.isEmpty) return false;

    if (hrsTag.toLowerCase() == 'hs_procedure') return true;

    if (t.startsWith('Question put') ||
        t.startsWith('Question agreed') ||
        t.startsWith('Question negatived') ||
        t.startsWith('Motion made') ||
        t.startsWith('Bill read') ||
        t.startsWith('Bill committed') ||
        t.startsWith('Bill reported') ||
        t.startsWith('Ordered,') ||
        t.startsWith('Resolved,')) {
      return true;
    }

    // How a decision line ends is also how a sentence in a speech or a clause
    // of a bill can end, so those are ruled out first.
    if (_decisionEnding.hasMatch(t) &&
        !_quotationOrSubsection.hasMatch(t) &&
        !_firstPerson.hasMatch(t)) {
      return true;
    }

    return (t.startsWith('The ') && t.endsWith('was asked—'));
  }

  /// Extracts the name from a "[Name in the Chair]" procedural line, or null.
  String? get inChairName {
    final match =
        RegExp(r'^\[(.+?)\s+in\s+the\s+[Cc]hair\]$').firstMatch(speechText.trim());
    return match?.group(1)?.trim();
  }

  /// True when the speech text is a stage direction / action (e.g. "rose—").
  ///
  /// These are attributed to a member but describe a physical action rather
  /// than spoken words. A broken-off sentence ("I think that—") and a clause
  /// leading into its subsections also end in an em-dash, so only the
  /// directions Hansard actually prints count.
  bool get isAction =>
      hasNamedSpeaker && _stageDirection.hasMatch(speechText.trim());

  /// A passing interruption that leaves the person speaking on their feet.
  bool get isInterjection => isCollectiveSpeaker || isAction;

  /// True when the speech text is a division (vote) result line.
  ///
  /// Format from the API: `index|time|ayes|noes|description|result||...`
  bool get isDivision {
    final t = speechText.trim();
    // Deferred divisions have no time and print "0" in its place.
    return RegExp(r'^\d+\|(\d{1,2}:\d{2}|0)\|\d+\|\d+\|').hasMatch(t) ||
        RegExp(r'^\d+\|\d{1,2}:\d{2}').hasMatch(t);
  }

  bool get hasNamedSpeaker {
    if (memberId != null) return true;
    if (memberName.trim().isNotEmpty) return true;
    if (attributedTo.trim().isNotEmpty) return true;
    return false;
  }

  bool get isTimestamp {
    if (itemType.toLowerCase() == 'timestamp') return true;
    return !hasNamedSpeaker && _isClockTime(speechText);
  }

  bool get isDateHeading => hrsTag.toLowerCase().contains('date');
  bool get isQuote => hrsTag.toLowerCase() == 'hs_quote';
  bool get isTabledBy => hrsTag.toLowerCase() == 'hs_tabledby';
  bool get isProcedureOutcome => hrsTag.toLowerCase() == 'hs_procedure';

  bool get isProceduralText =>
      !isTimestamp && !hasNamedSpeaker && !isQuotedText;

  /// True for the boilerplate "The House met at …" / "The Committee met at …"
  /// procedural opener that normally fills its own one-speech debate.
  bool get isSittingStartAnnouncement {
    final lower = speechText.trim().toLowerCase();
    if (lower.length > 200) return false;
    if (!lower.startsWith('the ')) return false;
    if (!lower.contains(' met at ')) return false;
    return RegExp(r'^the\s+(house|lords|committee|grand\s+committee)\b')
        .hasMatch(lower);
  }

  /// Parses the clock time embedded in a sitting-start announcement and
  /// returns it as seconds-since-midnight.
  int? get sittingStartSeconds {
    if (!isSittingStartAnnouncement) return null;
    final lower = speechText.trim().toLowerCase();
    final numericMatch = RegExp(
            r'(\d{1,2})[.:](\d{2})\s*(a\.?m\.?|p\.?m\.?)?')
        .firstMatch(lower);
    if (numericMatch != null) {
      var hour = int.parse(numericMatch.group(1)!);
      final minute = int.parse(numericMatch.group(2)!);
      final ampm = numericMatch.group(3)?.replaceAll('.', '');
      if (ampm != null) {
        final pm = ampm.startsWith('p');
        if (pm && hour < 12) hour += 12;
        if (!pm && hour == 12) hour = 0;
      }
      if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
      return hour * 3600 + minute * 60;
    }

    return _parseWordClockTime(lower);
  }

  int? _parseWordClockTime(String lower) {
    final normalized = lower.replaceAll('\u2019', "'");

    if (RegExp(r'\b(noon|midday)\b').hasMatch(normalized)) {
      return 12 * 3600;
    }
    if (RegExp(r'\bmidnight\b').hasMatch(normalized)) {
      return 0;
    }

    final halfPast = RegExp(r'\bhalf[-\s]past\s+([a-z]+)\b')
        .firstMatch(normalized);
    if (halfPast != null) {
      final hour = _wordToHour(halfPast.group(1));
      if (hour != null) return hour * 3600 + 30 * 60;
    }

    final quarterPast =
        RegExp(r'\bquarter\s+past\s+([a-z]+)\b').firstMatch(normalized);
    if (quarterPast != null) {
      final hour = _wordToHour(quarterPast.group(1));
      if (hour != null) return hour * 3600 + 15 * 60;
    }

    final quarterTo =
        RegExp(r'\bquarter\s+to\s+([a-z]+)\b').firstMatch(normalized);
    if (quarterTo != null) {
      final hour = _wordToHour(quarterTo.group(1));
      if (hour != null) {
        final adjusted = (hour + 23) % 24;
        return adjusted * 3600 + 45 * 60;
      }
    }

    final oclock =
        RegExp(r"\b([a-z]+)\s+o'?clock\b").firstMatch(normalized);
    if (oclock != null) {
      final hour = _wordToHour(oclock.group(1));
      if (hour != null) return hour * 3600;
    }

    final wordAmPm = RegExp(r'\b([a-z]+)\s*(a\.?m\.?|p\.?m\.?)\b')
        .firstMatch(normalized);
    if (wordAmPm != null) {
      var hour = _wordToHour(wordAmPm.group(1));
      if (hour != null) {
        final ampm = wordAmPm.group(2)?.replaceAll('.', '');
        if (ampm != null) {
          final pm = ampm.startsWith('p');
          if (pm && hour < 12) hour += 12;
          if (!pm && hour == 12) hour = 0;
        }
        return hour * 3600;
      }
    }

    return null;
  }

  int? _wordToHour(String? word) {
    if (word == null) return null;
    final key = word.replaceAll(RegExp(r'[^a-z]'), '');
    const hours = <String, int>{
      'one': 1,
      'two': 2,
      'three': 3,
      'four': 4,
      'five': 5,
      'six': 6,
      'seven': 7,
      'eight': 8,
      'nine': 9,
      'ten': 10,
      'eleven': 11,
      'twelve': 12,
    };
    return hours[key];
  }

  String? get displayTime {
    final source = (timecode ?? speechText).trim();
    final seconds = parseTimecodeToSeconds(source);
    if (seconds == null) return null;
    final h = (seconds ~/ 3600).toString().padLeft(2, '0');
    final m = ((seconds % 3600) ~/ 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  static final _decisionEnding = RegExp(
    r'(agreed to|negatived|withdrawn|read a Second time|read the Third time|'
    r'added to the Bill|stand part of the Bill)\.$',
  );
  static final _quotationOrSubsection = RegExp('^["“‘(\']');
  static final _firstPerson = RegExp(r'\b(I|we|We|my|My|our|Our|you|You)\b');
  static final _stageDirection = RegExp(
    r'^(rose|indicated\b[^—]{0,40}|signified\b[^—]{0,40})\s*—$',
  );

  /// Strips basic HTML tags and decodes common HTML entities to plain text.
  static String _stripHtml(String html) {
    final text = html
        .replaceAll(
          RegExp(
            r'<span[^>]*class\s*=\s*"column-number"[^>]*>.*?</span>',
            caseSensitive: false,
            dotAll: true,
          ),
          '',
        )
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&mdash;', '—')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return text;
  }

  static String? _asString(dynamic value) {
    if (value == null) return null;
    if (value is String) return value;
    return value.toString();
  }

  static int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  static bool _isClockTime(String value) =>
      RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$').hasMatch(value.trim());

  @override
  bool operator ==(Object other) => other is Speech && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Speech($id, $memberName)';
}
