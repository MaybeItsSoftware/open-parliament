import '../models/speech.dart';

/// Reading the line that introduces words repeated in the Lords, and finding
/// who first said them in the Commons. Everything here prefers no answer to a
/// guess.

/// The Commons sitting the introduction points at, as YYYY-MM-DD, or null if
/// it doesn't say. [sittingDate] is the day of the repeat.
String? citedSittingDate(String intro, String sittingDate) {
  final repeated = DateTime.tryParse(sittingDate);
  if (repeated == null || !intro.contains('House of Commons')) return null;
  String iso(DateTime d) => d.toIso8601String().substring(0, 10);

  final named = RegExp(
    r'\b(\d{1,2}) (January|February|March|April|May|June|July|August|'
    r'September|October|November|December)\b',
  ).firstMatch(intro);
  if (named != null) {
    final month = _months.indexOf(named.group(2)!) + 1;
    final day = int.parse(named.group(1)!);
    final sameYear = DateTime.utc(repeated.year, month, day);
    // A December statement repeated in January.
    final cited = sameYear.isAfter(
      DateTime.utc(repeated.year, repeated.month, repeated.day),
    )
        ? DateTime.utc(repeated.year - 1, month, day)
        : sameYear;
    return iso(cited);
  }
  if (intro.contains('earlier today')) return iso(repeated);
  return null;
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// The one person in [commons] whose words contain the repeated [paragraph]
/// exactly. Null when nobody does, when two people do, or when the paragraph
/// is too short to identify anything.
Speech? originalSpeaker(List<Speech> commons, String paragraph) {
  final wanted = _plain(paragraph);
  if (wanted.length < 80) return null;
  Speech? found;
  for (final speech in commons) {
    if (!speech.hasNamedSpeaker || !_plain(speech.speechText).contains(wanted)) {
      continue;
    }
    if (found != null && found.attributedTo != speech.attributedTo) return null;
    found ??= speech;
  }
  return found;
}

String _plain(String text) => text
    .replaceAll(RegExp('[“”"‘’\']'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .toLowerCase();
