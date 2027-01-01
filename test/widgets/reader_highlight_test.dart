import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/saved_speech.dart';
import 'package:open_parliament/utils/reader_highlights.dart';
import 'package:open_parliament/widgets/reader_selection.dart';

SavedSpeech _saved(String id, String speaker, String words) => SavedSpeech(
      speechId: id,
      date: '2026-12-17',
      displayDate: '17 December 2026',
      debateId: 'd',
      debateTitle: 'BBC Funding',
      speakerName: speaker,
      speechText: words,
      savedAt: DateTime(2026, 12, 18),
    );

void main() {
  test('saved sections are found again and overlaps merged', () {
    const text = 'the fee is cut, and the fee stays cut';
    final ranges = savedRanges(
      [
        // The second "the fee", told apart by where it started.
        _saved(highlightId('a', 20, 27), 'X', '…the fee…'),
        _saved(highlightId('a', 24, 33), 'X', '…fee stays…'),
        _saved('b#0-3', 'X', 'the'),
        _saved('a', 'X', text),
      ],
      'a',
      text,
    );
    expect(ranges, [const TextRange(start: 20, end: 33)]);
  });

  test('one speaker reads as a quotation, several are each named', () {
    expect(
      buildHighlightShareText([_saved('a', 'Ann', 'Yes.')]),
      '“Yes.”\n\nAnn, BBC Funding, 17 December 2026\nSource: Hansard',
    );
    expect(
      buildHighlightShareText([
        _saved('a', 'Ann', 'Why?'),
        _saved('b', 'Bea', 'Because.'),
        _saved('c', 'Bea', 'Truly.'),
      ]),
      'Ann: “Why?”\n\nBea: “Because.\n\nTruly.”\n\n'
      'BBC Funding, 17 December 2026\nSource: Hansard',
    );
  });

  testWidgets('a selection is read back row by row, without names', (
    tester,
  ) async {
    final selection = ReaderSelection();
    final area = GlobalKey<SelectionAreaState>();
    await tester.pumpWidget(MaterialApp(
      home: SelectionArea(
        key: area,
        child: Column(
          children: [
            for (final (row, name, words) in [
              (0, 'Ann', 'First speech.'),
              (1, 'Bea', 'Second speech.'),
            ])
              SelectableRow(
                selection: selection,
                row: row,
                child: Column(
                  children: [
                    SelectionContainer.disabled(child: Text(name)),
                    Text(words),
                  ],
                ),
              ),
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();
    area.currentState!.selectableRegion.selectAll(SelectionChangedCause.toolbar);
    await tester.pump();
    expect(
      [for (final s in selection.selected) (s.row, s.text, s.start)],
      [(0, 'First speech.', 0), (1, 'Second speech.', 0)],
    );
  });
}
