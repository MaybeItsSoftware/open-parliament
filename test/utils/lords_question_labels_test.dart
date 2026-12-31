import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/speech.dart';
import 'package:open_parliament/utils/speech_normaliser.dart';

Speech _row(
  String text, {
  String tag = '',
  String name = '',
  String type = 'Contribution',
}) => Speech(
  id: '$tag$text$name',
  debateId: 'd',
  debateTitle: '10-Year Plan',
  itemType: type,
  hrsTag: tag,
  memberName: name,
  attributedTo: name,
  speechText: text,
  orderIndex: 0,
);

// Rows as Hansard sends them for a Lords oral question.
const _question =
    'To ask His Majesty’s Government what measures they intend '
    'to include in their Ten-Year Plan.';

List<String> _texts(List<Speech> raw) => [
  for (final s in normaliseSpeeches(raw: raw, date: '2026-12-17').speeches)
    s.speechText,
];

void main() {
  test('drops the labels above a Lords question', () {
    expect(
      _texts([
        _row('Question', tag: 'hs_DebateType'),
        _row('11:39:00', type: 'Timestamp'),
        _row('Asked by', tag: 'hs_TabledBy'),
        _row(_question, tag: 'hs_TabledBy', name: 'Lord Robathan'),
      ]),
      [_question],
    );
  });

  test('keeps them when no question follows', () {
    expect(
      _texts([
        _row('Question', tag: 'hs_DebateType'),
        _row('Asked by', tag: 'hs_TabledBy'),
      ]),
      ['Question', 'Asked by'],
    );
  });
}
