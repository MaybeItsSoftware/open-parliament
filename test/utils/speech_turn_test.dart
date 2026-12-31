import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/speech.dart';
import 'package:open_parliament/utils/speech_continuations.dart';
import 'package:open_parliament/utils/speech_turn.dart';

Speech _row(int i, String text, {String who = ''}) => Speech(
      id: '$i',
      debateId: 'd',
      debateTitle: 'Finance Bill',
      hrsTag: 'hs_Para',
      memberName: '',
      attributedTo: who,
      speechText: text,
      orderIndex: i,
    );

void main() {
  final rows = attributeContinuations([
    _row(0, 'I beg to move.', who: 'Jane Smith'),
    _row(1, 'The first reason.'),
    _row(2, 'Hear, hear.', who: 'Hon. Members'),
    _row(3, 'The second reason.'),
    _row(4, 'I disagree.', who: 'John Jones'),
    _row(5, 'For two reasons.'),
  ]);

  test('any paragraph gives the whole speech, past an interruption', () {
    for (final i in [0, 1, 3]) {
      expect(speechRows(rows, i), [0, 1, 3], reason: 'row $i');
    }
  });

  test('stops at the next speaker', () {
    expect(speechRows(rows, 5), [4, 5]);
  });

  test('an interruption is only itself', () {
    expect(speechRows(rows, 2), [2]);
  });
}
