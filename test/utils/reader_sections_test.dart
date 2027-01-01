import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/speech.dart';
import 'package:open_parliament/utils/reader_sections.dart';

Speech _row(String debate, String text, {String tag = 'hs_Para'}) => Speech(
  id: '$debate-${text.hashCode}',
  debateId: debate,
  debateTitle: debate,
  hrsTag: tag,
  memberName: 'Jo Bloggs',
  attributedTo: 'Jo Bloggs',
  speechText: text,
  orderIndex: 0,
);

List<ReaderSection> _sections(List<Speech> speeches) =>
    readerSections(speeches, nameOf: (s) => s.memberName, firstRow: 1);

void main() {
  test('marks subjects, further questions and votes', () {
    final sections = _sections([
      _row('Buses', 'What steps she is taking.', tag: 'Question'),
      _row('Buses', 'We are taking steps.'),
      _row('Buses', 'What other steps.', tag: 'Question'),
      _row('Trains', 'I beg to move.'),
      _row('Trains', '162|0|104|357|Regulations be approved.|x||0|0'),
    ]);
    expect(
      [for (final s in sections) (s.row, s.title, s.kind)],
      [
        (1, 'Buses', SectionKind.question),
        (3, 'Buses: Jo Bloggs', SectionKind.question),
        (4, 'Trains', SectionKind.heading),
        (5, 'Vote', SectionKind.division),
      ],
    );
  });

  test('questions taken together share one mark', () {
    final sections = _sections([
      _row('BBC Funding', 'What assessment she has made.', tag: 'Question'),
      _row('BBC Funding', 'What assessment she has made too.', tag: 'Question'),
      _row('BBC Funding', 'We have set out our plans.'),
    ]);
    expect([for (final s in sections) s.title], ['BBC Funding']);
  });

  test('thins marks so they keep their distance, keeping votes', () {
    final many = [
      for (var i = 0; i < 1000; i++)
        ReaderSection(
          row: i,
          title: 'Subject $i',
          kind: i == 501 ? SectionKind.division : SectionKind.heading,
        ),
    ];
    final kept = thinSections(many, at: (s) => s.row / 1000, height: 700);
    expect(kept.length, inInclusiveRange(25, 51));
    expect(kept.map((s) => s.row), contains(501));
    for (var i = 1; i < kept.length; i++) {
      expect((kept[i].row - kept[i - 1].row) * 0.7, greaterThanOrEqualTo(14));
    }
  });

  test('keeps every mark of a short sitting', () {
    final few = [
      for (var i = 0; i < 3; i++)
        ReaderSection(row: i, title: 'S$i', kind: SectionKind.heading),
    ];
    expect(thinSections(few, at: (s) => s.row / 3, height: 700), hasLength(3));
  });
}
