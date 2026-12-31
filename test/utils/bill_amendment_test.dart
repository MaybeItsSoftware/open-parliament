import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/amendment.dart';
import 'package:open_parliament/utils/amendment_placement.dart';
import 'package:open_parliament/utils/bill_text.dart';

String ref(int page, int line, String text) =>
    '<span class="pagelinereference" data-page="$page" data-line="$line">$text</span>';

final html = '''
<html><head><style>.a{}</style></head><body><div class="toc">Contents</div>
<section class="section prov1" id="sec_4">
  <h2 class="with-header"><span class="num">${ref(3, 34, '4')}</span>
    <span class="heading">Reducing inequalities</span></h2>
  <div><p>${ref(3, 38, 'of State must have regard to the need to&#8212;')}</p></div>
  <div class="level para1"><h3><span class="num">${ref(3, 39, '(a)')}</span></h3>
    <p>reduce inequalities between <br>${ref(3, 40, 'the people of England.')}</p></div>
  <div><p>“<br>${ref(3, 41, 'relevant tax')}” means tax.</p></div>
</section>
<section class="section prov1" id="sec_5">
  <h2 class="with-header">${ref(4, 1, '5 Duties')}</h2>
</section></body></html>''';

Amendment amendment(List<String> text, {int? page = 3, int? line = 38}) =>
    Amendment(
      amendmentId: 1,
      number: '',
      kind: AmendmentKind.edit,
      decision: 'NoDecision',
      page: page,
      line: line,
      lines: [for (final t in text) AmendmentLine(text: t)],
    );

void main() {
  final lines = parseBillHtml(html);

  test('reads printed lines with their clause, indent and heading', () {
    expect(lines.map((l) => '${l.page}:${l.line} ${l.text}'), [
      '3:34 4 Reducing inequalities',
      '3:38 of State must have regard to the need to—',
      '3:39 (a) reduce inequalities between',
      '3:40 the people of England.',
      '3:41 “relevant tax” means tax.',
      '4:1 5 Duties',
    ]);
    expect(lines.first.heading, isTrue);
    expect(lines[1].clause, '4');
    expect(lines[2].indent, 1);
    expect(lines.last.clause, '5');
  });

  test('places a replacement over the quoted words', () {
    final p = placeAmendment(
      lines,
      amendment([
        'Clause 4, page 3, line 38, leave out “have regard to the need” and '
            'insert “take any steps”',
      ]),
    )!;
    final text = lines[p.deleteFrom!.line].text;
    expect(
      text.substring(p.deleteFrom!.offset, p.deleteTo!.offset),
      'have regard to the need',
    );
    expect(p.inline, 'take any steps');
    expect(p.insertAt, p.deleteTo);
  });

  test('adds a new clause after the last line of the clause it follows', () {
    final p = placeAmendment(
      lines,
      amendment(
        [
          'After Clause 4, insert the following new Clause—',
          '<b>“Cancer outcomes</b>',
          'The Secretary of State must report.”',
        ],
        page: null,
        line: null,
      ),
    )!;
    expect(lines[p.insertAt!.line].line, 41);
    expect(p.block.map((l) => l.text), [
      'Cancer outcomes',
      'The Secretary of State must report.',
    ]);
  });

  test('leaves out whole lines and a span between quoted words', () {
    final whole = placeAmendment(
      lines,
      amendment(['Page 3, leave out lines 39 and 40'], line: 39),
    )!;
    expect(lines[whole.deleteFrom!.line].line, 39);
    expect(lines[whole.deleteTo!.line].line, 40);

    final span = placeAmendment(
      lines,
      amendment(['Page 3, line 38, leave out from “must” to end of line 40']),
    )!;
    expect(span.deleteFrom!.offset, 'of State must'.length);
    expect(lines[span.deleteTo!.line].line, 40);
  });

  test('gives up rather than guess', () {
    for (final text in [
      'Page 3, line 38, leave out “the Treasury”', // not there
      'Page 3, line 38, leave out “to”', // there twice
      'Page 3, line 38, leave out subsection (4)',
    ]) {
      expect(placeAmendment(lines, amendment([text])), isNull, reason: text);
    }
    expect(
      placeAmendment(
        lines,
        amendment(['Page 9, line 1, at end insert “x”'], page: 9, line: 1),
      ),
      isNull,
    );
  });
}
