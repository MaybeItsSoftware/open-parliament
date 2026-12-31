import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/speech.dart';
import 'package:open_parliament/utils/repeated_statement.dart';
import 'package:open_parliament/utils/speech_continuations.dart';
import 'package:open_parliament/utils/speech_turn.dart';

Speech _row(int i, String text, {String who = ''}) => Speech(
      id: '$i',
      debateId: 'd',
      debateTitle: 'Wymondham Post Office',
      hrsTag: 'hs_Para',
      memberName: who.isEmpty ? '' : who,
      attributedTo: who,
      speechText: text,
      orderIndex: i,
    );

void main() {
  test('a written petition response belongs to the named minister', () {
    final rows = attributeContinuations([
      _row(0, 'The petition of residents of South Norfolk,'),
      _row(1, 'Declares that a full-service branch is needed.'),
      _row(2, '[P003246]'),
      _row(3, 'Observations from the Minister for Work (Kate Dearden):'),
      _row(4, 'Thank you to the petitioners.'),
      _row(5, 'Consideration of Bill matters less here.'),
    ]);

    expect(rows.take(3).every((s) => s.isQuotedText), isTrue);
    expect(rows.any((s) => s.isEventTag), isFalse);
    expect(rows[3].speechText, 'Observations from');
    for (final row in rows.skip(4)) {
      expect(row.memberName, 'Kate Dearden');
      expect(row.attributedTo, 'The Minister for Work (Kate Dearden)');
    }
    expect(speechRows(rows, 5), [4, 5]);
  });

  group('words repeated in the Lords', () {
    const paragraph = '“I would like to update the House on the Government’s '
        'approach to artificial intelligence and the steps we are taking.';

    test('reads the Commons date, including across new year', () {
      const intro = 'The following Statement was made in the House of Commons '
          'on Tuesday 15 December.';
      expect(citedSittingDate(intro, '2026-12-17'), '2026-12-15');
      expect(citedSittingDate(intro, '2027-01-05'), '2026-12-15');
      expect(citedSittingDate('Made in the House of Commons.', '2026-12-17'),
          isNull);
    });

    test('names the speaker only on an exact, unambiguous match', () {
      final said = _row(
        0,
        'I would like to update the House on the Government\'s approach to '
        'artificial intelligence and the steps we are taking.\n\nMore.',
        who: 'The Minister for AI (Kanishka Narayan)',
      );
      final other = _row(1, said.speechText, who: 'Someone Else');

      expect(originalSpeaker([said], paragraph), said);
      expect(originalSpeaker([said, other], paragraph), isNull);
      expect(originalSpeaker([said], '$paragraph And then some.'), isNull);
      expect(originalSpeaker([said], 'I would like to update'), isNull);
    });
  });
}
