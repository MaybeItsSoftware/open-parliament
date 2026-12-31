import '../models/speech.dart';

/// Gives Hansard's follow-on paragraphs back to the person speaking.
///
/// Hansard splits a long speech into one item per paragraph and names the
/// speaker on the first only; the rest arrive with no `MemberId` and no
/// `AttributedTo`, which is also how headings and procedural notices arrive.
/// The two are told apart by the item's style tag and its place in the
/// running order: a body paragraph that follows a speech in the same debate,
/// with no heading, outcome or vote in between, is part of that speech.
///
/// A statement repeated in the other House is printed the same way but names
/// nobody, so its paragraphs are marked [Speech.isQuotedText] instead.
///
/// Runs on every read, so debates saved before this rule existed are fixed
/// without being downloaded again.
List<Speech> attributeContinuations(List<Speech> raw) {
  final result = <Speech>[];
  Speech? speaker;
  var quoting = false;
  // Whether the row shown just above is this speaker's own words.
  var unbroken = false;

  for (final speech in raw) {
    // Printed times and column markers sit inside speeches.
    if (speech.isTimestamp ||
        (speech.speechText.trim().isEmpty && !speech.hasNamedSpeaker)) {
      result.add(speech);
      continue;
    }

    if (speaker != null && speech.debateId != speaker.debateId) speaker = null;

    final tag = speech.hrsTag.toLowerCase();

    if (speech.hasNamedSpeaker) {
      quoting = false;
      // "Hon. Members: More!" and "rose—" interrupt without taking over.
      if (speech.isInterjection) {
        unbroken = false;
      } else if (speech.speechText.trim().isEmpty ||
          tag == 'hs_tabledby' ||
          tag.startsWith('hs_cl')) {
        speaker = null;
      } else {
        speaker = speech;
        unbroken = true;
      }
      result.add(speech);
      continue;
    }

    if (_opensQuotedStatement(speech.speechText)) {
      speaker = null;
      quoting = true;
      result.add(speech);
      continue;
    }

    if (_bodyTags.contains(tag) && !_isNotice(speech.speechText)) {
      if (speaker != null) {
        result.add(speech.attributedAs(speaker, isContinuation: unbroken));
        unbroken = true;
        continue;
      }
      if (quoting) {
        result.add(speech.asQuotedText());
        continue;
      }
    } else {
      speaker = null;
      quoting = false;
    }
    result.add(speech);
  }
  return result;
}

/// The styles Hansard sets running prose and the quotations within it in.
/// Headings, clauses, amendments and procedure lines all have their own.
const _bodyTags = {
  'hs_para',
  'hs_parafo',
  'hs_quote',
  'hs_quotefo',
  'hs_brev',
  'hs_brevindent',
};

/// Notices that Hansard sometimes sets in the same style as running prose.
final _notice = RegExp(
  r'^(\['
  r'|(Sitting|Debate) (suspended|adjourned|resumed|interrupted)'
  r'|The sitting (is |was )?suspended'
  r'|Committee (rose|adjourned|suspended|to withdraw|deliberated)'
  r'|(The )?House (adjourned|resumed)'
  r'|On resuming'
  r'|Adjourned at '
  r'|Amendments? (made|proposed):'
  r'|(Main )?Questions? (again )?(put|proposed|agreed|accordingly|negatived)'
  r'|Motion (made|agreed|negatived|withdrawn|lapsed|, by leave|for leave)'
  r'|(Resolved|Ordered)\s*[,—]'
  r'|Proceedings interrupted'
  r'|Consideration of (Bill|Lords)'
  r'|Presentation and First Reading'
  r'|(Second|Third) Reading$'
  r'|Third time\.'
  r'|Brought up'
  r'|The (House|Committee) (divided|proceeded|having)'
  r'|The (Deputy )?Speaker (declared|then|put|resumed)'
  r'|Bill (read|accordingly|reported|, as amended)'
  r'|(New [Cc]lause|New [Ss]chedule|Clause|Schedule) \w+ (accordingly|ordered|agreed|disagreed|read)'
  r'|[^.]{3,80} presented a Bill '
  r')',
);

bool _isNotice(String text) => _notice.hasMatch(text.trim());

final _quotedStatement = RegExp(
  r'^The following .{0,80}(Statement|Answer|Question)\b.{0,160}'
  r'\b(made|given|asked) in the House of (Commons|Lords)\b',
);

bool _opensQuotedStatement(String text) =>
    _quotedStatement.hasMatch(text.trim());
