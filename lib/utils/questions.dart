import '../models/speech.dart';

/// How a row of the transcript stands in question time.
enum QuestionRole {
  none,

  /// The question as tabled or put: oral, topical, urgent or a Lords one.
  question,

  /// Answers and follow-ups belonging to the question above.
  reply,
}

typedef QuestionRow = ({
  QuestionRole role,

  /// The subject Hansard files the exchange under, on its first row.
  String? heading,
});

const QuestionRow _plain = (role: QuestionRole.none, heading: null);

/// Whether [speech] is a question itself, going only by how Hansard marks and
/// words it.
bool isQuestion(Speech speech) {
  final text = speech.speechText.trimLeft();
  return speech.hrsTag == 'Question' ||
      // Lords questions share their tag with the "Asked by" line above them.
      (speech.hrsTag == 'hs_TabledBy' && text.startsWith('To ask ')) ||
      text.startsWith('(Urgent Question)');
}

/// The number Hansard prints at the start of an oral question ("4." or
/// "T1."), with the space after it; empty when there is none.
String questionNumber(String text) =>
    RegExp(r'^\s*[TQ]?\d+\.\s*').firstMatch(text)?.group(0) ?? '';

/// Places every row of [speeches]. An exchange runs from its question to the
/// next one, or to the end of the subject it is filed under.
List<QuestionRow> questionRows(List<Speech> speeches) {
  final asking = {
    for (final speech in speeches)
      if (isQuestion(speech)) speech.debateId,
  };
  if (asking.isEmpty) return List.filled(speeches.length, _plain);
  // With only one subject its name is already the title of the screen.
  final several = speeches.map((s) => s.debateId).toSet().length > 1;

  final rows = <QuestionRow>[];
  String? subject;
  var asked = false;
  for (final speech in speeches) {
    final opens = speech.debateId != subject;
    if (opens) {
      subject = speech.debateId;
      asked = false;
    }
    final question = isQuestion(speech);
    asked = asked || question;
    rows.add((
      role: question
          ? QuestionRole.question
          : (asked ? QuestionRole.reply : QuestionRole.none),
      heading: opens && several && asking.contains(speech.debateId)
          ? speech.debateTitle
          : null,
    ));
  }
  return rows;
}
