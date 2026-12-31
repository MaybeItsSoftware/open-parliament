import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/utils/speech_share.dart';

const _debate = '349864B5-A605-4A86-9F3D-546B93A754D8';

void main() {
  test('shared text carries speaker, debate, date and source link', () {
    final text = buildSpeechShareText(
      speakerName: 'Jane Smith',
      speechText: 'I beg to move.\n\nAnd I say why.',
      debateTitle: 'Finance Bill',
      displayDate: '25 May 2026',
      sourceUrl: 'https://example.test/x',
    );
    expect(
      text,
      '“I beg to move.\n\nAnd I say why.”\n\n'
      'Jane Smith, Finance Bill, 25 May 2026\n'
      'Source: Hansard https://example.test/x',
    );
  });

  test('still names Hansard without a speaker or a link', () {
    expect(
      buildSpeechAttribution(
        speakerName: ' ',
        debateTitle: 'Finance Bill',
        displayDate: '25 May 2026',
      ),
      'Finance Bill, 25 May 2026\nSource: Hansard',
    );
  });

  group('excerptOf', () {
    const text = 'We will act. The cost is high, and rising.';

    String pick(String part) {
      final start = text.indexOf(part);
      return excerptOf(text, start, start + part.length);
    }

    test('leaves whole sentences alone', () {
      expect(pick('The cost is high, and rising.'),
          'The cost is high, and rising.');
    });

    test('marks a cut made inside a sentence', () {
      expect(pick('cost is high'), '…cost is high…');
    });

    test('is empty when only space is selected', () {
      expect(excerptOf(text, 12, 13), '');
    });
  });

  group('hansardUrl', () {
    test('points at the contribution in its own House', () {
      expect(
        hansardUrl(
          house: 'Lords',
          date: '2026-12-15',
          debateId: _debate,
          debateTitle: 'Courts: children',
          contributionId: 'ABC',
        ),
        'https://hansard.parliament.uk/Lords/2026-12-15/debates/$_debate/'
        'CourtsChildren#contribution-ABC',
      );
    });

    test('is empty without a real debate id', () {
      expect(
        hansardUrl(
          house: 'Commons',
          date: '2026-12-15',
          debateId: 'deb-1',
          debateTitle: 'x',
        ),
        '',
      );
    });
  });
}
