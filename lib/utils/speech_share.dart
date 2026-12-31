/// The words that travel with anything shared from a transcript. Whatever the
/// form, it says who spoke, in which debate, when, and where it was recorded.
library;

/// The speaker, debate and date, then Hansard as the source with its link.
///
///     Jane Smith, Debate title, 25 May 2026
///     Source: Hansard https://hansard.parliament.uk/…
String buildSpeechAttribution({
  required String speakerName,
  required String debateTitle,
  required String displayDate,
  String sourceUrl = '',
}) {
  final who = [speakerName, debateTitle, displayDate]
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .join(', ');
  final source =
      sourceUrl.isEmpty ? 'Source: Hansard' : 'Source: Hansard $sourceUrl';
  return [if (who.isNotEmpty) who, source].join('\n');
}

/// A speech, or part of one, as plain text for the clipboard or share sheet.
String buildSpeechShareText({
  required String speakerName,
  required String speechText,
  required String debateTitle,
  required String displayDate,
  String sourceUrl = '',
}) {
  final attribution = buildSpeechAttribution(
    speakerName: speakerName,
    debateTitle: debateTitle,
    displayDate: displayDate,
    sourceUrl: sourceUrl,
  );
  return '“${speechText.trim()}”\n\n$attribution';
}

/// The highlighted part of [text], marked with an ellipsis at any end that
/// cuts into a sentence. Empty when nothing but space is selected.
String excerptOf(String text, int start, int end) {
  final picked = text.substring(start, end).trim();
  if (picked.isEmpty) return '';
  final before = text.substring(0, start).trimRight();
  final opensSentence = before.isEmpty || _sentenceEnd.hasMatch(before);
  final closesSentence =
      text.substring(end).trim().isEmpty || _sentenceEnd.hasMatch(picked);
  return '${opensSentence ? '' : '…'}$picked${closesSentence ? '' : '…'}';
}

final _sentenceEnd = RegExp(r'''[.?!]["”’')\]]?$''');

/// The page for a debate on the Hansard website, at the speech itself when
/// its public id is known. Empty without a debate to point at.
String hansardUrl({
  required String house,
  required String date,
  required String debateId,
  required String debateTitle,
  String contributionId = '',
}) {
  // Real debates are identified by a GUID; anything else would 404.
  if (!_guid.hasMatch(debateId)) return '';
  final slug = debateTitle
      .split(RegExp(r'[^A-Za-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1))
      .join();
  final chamber = house.toLowerCase().contains('lords') ||
          house.toLowerCase().contains('grand')
      ? 'Lords'
      : 'Commons';
  final anchor =
      contributionId.isEmpty ? '' : '#contribution-$contributionId';
  return 'https://hansard.parliament.uk/$chamber/$date/debates/$debateId/'
      '${slug.isEmpty ? 'Debate' : slug}$anchor';
}

final _guid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);
