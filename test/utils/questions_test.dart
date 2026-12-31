import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/speech.dart';
import 'package:open_parliament/utils/questions.dart';

Speech _row(String debate, String text, {String tag = 'hs_Para'}) => Speech(
      id: '$debate-${text.hashCode}',
      debateId: debate,
      debateTitle: debate,
      hrsTag: tag,
      memberName: 'A Member',
      attributedTo: 'A Member',
      speechText: text,
      orderIndex: 0,
    );

// Wording as Hansard printed it.
const _oral = '4.  What assessment she has made of the potential contribution of '
    'football to suicide prevention.';
const _urgent = '(Urgent Question): To ask the Secretary of State if she will '
    'make a statement on social care reform.';
const _lords = 'To ask His Majesty’s Government what measures they intend to '
    'include in their Ten-Year Plan.';

void main() {
  test('exchanges run from each question to the next subject', () {
    final rows = questionRows([
      _row('Football', _oral, tag: 'Question'),
      _row('Football', 'I commend my hon. Friend for her work.'),
      _row('Topical', 'T1.  If she will make a statement.', tag: 'Question'),
      _row('Topical', 'Merry Christmas.'),
      _row('Order', 'On a point of order, Mr Speaker.'),
    ]);
    expect(rows.map((r) => r.role), [
      QuestionRole.question,
      QuestionRole.reply,
      QuestionRole.question,
      QuestionRole.reply,
      QuestionRole.none,
    ]);
    expect(rows.map((r) => r.heading),
        ['Football', null, 'Topical', null, null]);
  });

  test('Lords and urgent questions are questions; "Asked by" is not', () {
    expect(isQuestion(_row('a', 'Asked by', tag: 'hs_TabledBy')), isFalse);
    expect(isQuestion(_row('a', _lords, tag: 'hs_TabledBy')), isTrue);
    expect(isQuestion(_row('a', _urgent)), isTrue);
    // A single subject is the screen's title already.
    expect(questionRows([_row('a', _urgent)]).single.heading, isNull);
  });

  test('the number is what Hansard prints at the start', () {
    expect(questionNumber(_oral), '4.  ');
    expect(questionNumber('T12. My constituents'), 'T12. ');
    expect(questionNumber(_lords), '');
    expect(questionNumber('2026 was a year.'), '');
  });

  test('a reference number survives the cache', () {
    final speech = Speech.fromApiJson(
      {'ItemId': 1, 'HRSTag': 'Question', 'UIN': '902626', 'Value': _oral},
      debateId: 'd',
      debateTitle: 't',
      orderIndex: 0,
    );
    expect(speech.uin, '902626');
    expect(Speech.fromDb(speech.toDb()).uin, '902626');
  });

  test('an urgent question is still recognised once the markup is gone', () {
    final speech = Speech.fromApiJson(
      {
        'ItemId': 2,
        'HRSTag': 'hs_Para',
        'Value': '<em>(Urgent Question):</em> To ask the Secretary of State if '
            'she will make a statement on social care reform.',
      },
      debateId: 'd',
      debateTitle: 't',
      orderIndex: 0,
    );
    expect(isQuestion(speech), isTrue);
  });
}
