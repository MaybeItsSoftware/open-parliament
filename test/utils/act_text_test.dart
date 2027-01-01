import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/act.dart';
import 'package:open_parliament/utils/act_text.dart';

void main() {
  final assent = DateTime(2026, 12, 14);
  final today = DateTime(2026, 12, 31);

  test('trims a long title to one plain line', () {
    expect(
      plainActLine('An Act to continue the Armed Forces Act 2006; to amend '
          'that Act; and for connected purposes.'),
      'Continues the Armed Forces Act 2006',
    );
    expect(
      plainActLine('An Act to make provision enabling Ministers to act.'),
      'Enables Ministers to act',
    );
  });

  test('summarises the usual commencement forms', () {
    final rows = parseCommencement(
      [
        'The following provisions come into force on the day on which this '
            'Act is passed— a section 1; b section 3.',
        'The following provisions come into force at the end of the period of '
            'two months beginning with the day on which this Act is passed— a '
            'section 19.',
        'The remaining provisions of this Act come into force on such day as '
            'the Secretary of State may appoint by regulations.',
        'Regulations under this section are to be made by statutory instrument.',
      ],
      assent,
      today: today,
    )!;
    expect(rows.map((r) => '${r.title} / ${r.detail}'), [
      'Some of it now / Since 14 December',
      'More on 14 February 2027 / Two months after Royal Assent',
      'The rest later / When the Secretary of State decides',
    ]);
    expect(rows.map((r) => r.inForce), [true, false, false]);
  });

  test('keeps the wording when there are exceptions', () {
    expect(
      parseCommencement(
        [
          'Except as provided by subsection (2), this Act comes into force on '
              'the day on which it is passed.',
        ],
        assent,
      ),
      isNull,
    );
    expect(
      parseCommencement(
        ['Section 3 comes into force at the end of the Session.'],
        assent,
      ),
      isNull,
    );
  });

  test('times the passage in runs by House', () {
    final runs = passageRuns([
      PassageSitting(DateTime(2026, 1, 15), 'Commons'),
      PassageSitting(DateTime(2026, 3, 1), 'Commons'),
      PassageSitting(DateTime(2026, 4, 1), 'Lords'),
      PassageSitting(DateTime(2026, 11, 1), 'Commons'),
    ]);
    expect(runs.map((r) => r.house), ['Commons', 'Lords', 'Commons']);
    expect(timeToPass(runs.first.start, assent), '11 months to pass');
  });
}
