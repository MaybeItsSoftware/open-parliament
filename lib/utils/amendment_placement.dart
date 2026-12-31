/// Works out where an amendment lands in the bill's text, so the change can be
/// shown in place. Anything that can't be located with certainty returns null
/// and is shown on its own instead.
library;

import '../models/amendment.dart';
import 'amendment_diff.dart';
import 'bill_text.dart';

/// A position between characters of a bill line.
typedef TextPoint = ({int line, int offset});

class AmendmentPlacement {
  /// Index of the first line affected, for scrolling and the screen title.
  final int anchor;

  /// Text removed, or null.
  final TextPoint? deleteFrom;
  final TextPoint? deleteTo;

  /// Where new text goes.
  final TextPoint? insertAt;

  /// New words run into the line at [insertAt].
  final String inline;

  /// New printed lines added after the line at [insertAt].
  final List<AmendmentLine> block;

  const AmendmentPlacement({
    required this.anchor,
    this.deleteFrom,
    this.deleteTo,
    this.insertAt,
    this.inline = '',
    this.block = const [],
  });
}

final _location = RegExp(
  r'^(?:(?:Clause|Schedule) \d+[A-Z]*, )?page \d+, (?:line \d+, )?',
  caseSensitive: false,
);
final _newAfter = RegExp(
  r'^After (Clause|Schedule) (\d+[A-Z]*), insert the following (?:new )?(?:Clause|Schedule)',
);
final _leaveOutUnit = RegExp(r'^(?:Leave out )(Clause|Schedule) (\d+[A-Z]*)$',
    caseSensitive: false);

/// Amendment text without markup, one entry per printed line.
String _plain(String html) =>
    cleanAmendmentHtml(html).replaceAll('\u0001', '').replaceAll('\u0002', '');

AmendmentLine _strip(AmendmentLine l, String text) => AmendmentLine(
      text: text,
      indentation: l.indentation,
      hangingIndentation: l.hangingIndentation == null
          ? null
          : _plain(l.hangingIndentation!),
    );

/// The added lines, without the quotation marks that wrap them on the paper.
List<AmendmentLine> _block(List<AmendmentLine> lines) {
  final out = [for (final l in lines) _strip(l, _plain(l.text))];
  if (out.isEmpty) return out;
  final first = out.first;
  if (first.hangingIndentation?.startsWith('“') ?? false) {
    out[0] = AmendmentLine(
      text: first.text,
      indentation: first.indentation,
      hangingIndentation: first.hangingIndentation!.substring(1),
    );
  } else if (first.text.startsWith('“')) {
    out[0] = _strip(first, first.text.substring(1));
  }
  final last = out.last;
  // Only the closing mark of the whole insertion, not of a quoted term.
  final open = '“'.allMatches(last.text).length;
  final close = '”'.allMatches(last.text).length;
  if (close > open) {
    out[out.length - 1] =
        _strip(last, last.text.replaceFirst(RegExp(r'”\.?$'), ''));
  }
  return out;
}

String _fold(String s) =>
    s.replaceAll(RegExp('[‘’]'), "'").replaceAll(RegExp('[“”]'), '"');

/// Finds [quote] where it starts on line [index]; it may run onto later lines.
/// Null unless there is exactly one such place.
({TextPoint from, TextPoint to})? _find(
    List<BillLine> lines, int index, String quote) {
  final wanted = _fold(quote.replaceAll(RegExp(r'\s+'), ' ').trim());
  if (wanted.isEmpty) return null;
  final joined = StringBuffer();
  final starts = <int>[];
  for (var i = index; i < lines.length && i < index + 4; i++) {
    if (joined.isNotEmpty) joined.write(' ');
    starts.add(joined.length);
    joined.write(lines[i].text);
  }
  final text = _fold(joined.toString());
  final wordStart = RegExp(r'^[A-Za-z0-9]').hasMatch(wanted);
  final wordEnd = RegExp(r'[A-Za-z0-9]$').hasMatch(wanted);
  final letter = RegExp(r'[A-Za-z0-9]');
  final hits = <int>[];
  for (var at = text.indexOf(wanted);
      at >= 0 && at < lines[index].text.length;
      at = text.indexOf(wanted, at + 1)) {
    final end = at + wanted.length;
    if (wordStart && at > 0 && letter.hasMatch(text[at - 1])) continue;
    if (wordEnd && end < text.length && letter.hasMatch(text[end])) continue;
    hits.add(at);
  }
  if (hits.length != 1) return null;
  TextPoint point(int offset, {required bool end}) {
    var i = starts.length - 1;
    while (i > 0 && (end ? starts[i] >= offset : starts[i] > offset)) {
      i--;
    }
    return (line: index + i, offset: offset - starts[i]);
  }

  return (
    from: point(hits.single, end: false),
    to: point(hits.single + wanted.length, end: true),
  );
}

/// Places [amendment] in [lines], or null when that can't be done reliably.
AmendmentPlacement? placeAmendment(List<BillLine> lines, Amendment amendment) {
  if (amendment.lines.isEmpty || lines.isEmpty) return null;
  final first = _plain(amendment.lines.first.text).trim();
  final rest = amendment.lines.sublist(1);

  int lastLineOf(String unit, String number) => lines.lastIndexWhere((l) =>
      unit == 'Clause' ? l.clause == number : l.schedule == number);

  final added = _newAfter.firstMatch(first);
  if (added != null) {
    final at = lastLineOf(added[1]!, added[2]!);
    if (at < 0) return null;
    return AmendmentPlacement(
      anchor: at,
      insertAt: (line: at, offset: lines[at].text.length),
      block: _block(rest),
    );
  }

  final dropped = _leaveOutUnit.firstMatch(first);
  if (dropped != null) {
    final unit = dropped[1]!.toLowerCase() == 'clause' ? 'Clause' : 'Schedule';
    final to = lastLineOf(unit, dropped[2]!);
    if (to < 0) return null;
    final from = lines.indexWhere((l) =>
        unit == 'Clause' ? l.clause == dropped[2] : l.schedule == dropped[2]);
    return AmendmentPlacement(
      anchor: from,
      deleteFrom: (line: from, offset: 0),
      deleteTo: (line: to, offset: lines[to].text.length),
    );
  }

  final prefix = _location.firstMatch(first);
  final page = amendment.page;
  if (prefix == null || page == null) return null;
  final instruction = first.substring(prefix.end);

  int lineAt(int number) =>
      lines.indexWhere((l) => l.page == page && l.line == number);

  // "leave out lines 3 to 10 [and insert …]"
  final range = RegExp(
    r'^leave out lines? (\d+)(?: (?:to|and) (\d+))?(?: and insert ?(—|“.*))?$',
  ).firstMatch(instruction);
  if (range != null) {
    final from = lineAt(int.parse(range[1]!));
    final to = lineAt(int.parse(range[2] ?? range[1]!));
    if (from < 0 || to < from) return null;
    final tail = range[3];
    final end = (line: to, offset: lines[to].text.length);
    return AmendmentPlacement(
      anchor: from,
      deleteFrom: (line: from, offset: 0),
      deleteTo: end,
      insertAt: tail == null ? null : end,
      block: tail == null
          ? const []
          : _block([
              if (tail != '—') AmendmentLine(text: tail, indentation: 1),
              ...rest,
            ]),
    );
  }

  final number = amendment.line;
  if (number == null) return null;
  final index = lineAt(number);
  if (index < 0) return null;
  final endOfLine = (line: index, offset: lines[index].text.length);

  /// The new words after "insert", which may open a longer quotation that
  /// carries on over the following lines.
  AmendmentPlacement? insertion(
    String tail, {
    required TextPoint at,
    TextPoint? deleteFrom,
    TextPoint? deleteTo,
  }) {
    var inline = '';
    var block = const <AmendmentLine>[];
    final closed = RegExp(r'^ ?“(.*)”\.?$').firstMatch(tail);
    if (tail == '—') {
      block = _block(rest);
    } else if (closed != null && rest.isEmpty) {
      inline = closed[1]!;
    } else if (tail.startsWith(' “') || tail.startsWith('“')) {
      inline = tail.trimLeft().substring(1);
      block = _block(rest);
    } else {
      return null;
    }
    return AmendmentPlacement(
      anchor: index,
      deleteFrom: deleteFrom,
      deleteTo: deleteTo,
      insertAt: at,
      inline: inline,
      block: block,
    );
  }

  // "leave out from “a” to “b” in line 25", "… to end of line 11 on page 17"
  final span = RegExp(
    r'^leave out from (beginning|“(.+?)”) to '
    r'(?:“(.+?)”(?: in line (\d+))?|end of line (\d+)(?: on page (\d+))?)'
    r'(?: and insert( ?“.*|—))?$',
  ).firstMatch(instruction);
  if (span != null) {
    // The quoted words at either end stay in the bill.
    final TextPoint from;
    if (span[2] == null) {
      from = (line: index, offset: 0);
    } else {
      final start = _find(lines, index, span[2]!);
      if (start == null) return null;
      from = start.to;
    }
    final TextPoint to;
    if (span[3] != null) {
      final on = span[4] == null ? from.line : lineAt(int.parse(span[4]!));
      if (on < 0) return null;
      final stop = _find(lines, on, span[3]!);
      if (stop == null) return null;
      to = stop.from;
    } else {
      final last = int.parse(span[5]!);
      final on = lines.indexWhere((l) =>
          l.page == (span[6] == null ? page : int.parse(span[6]!)) &&
          l.line == last);
      if (on < 0) return null;
      to = (line: on, offset: lines[on].text.length);
    }
    if (to.line < from.line ||
        (to.line == from.line && to.offset < from.offset)) {
      return null;
    }
    final tail = span[7];
    if (tail == null) {
      return AmendmentPlacement(anchor: index, deleteFrom: from, deleteTo: to);
    }
    return insertion(tail, at: to, deleteFrom: from, deleteTo: to);
  }

  final replace =
      RegExp(r'^leave out “(.+?)” and insert( ?“.*|—)$').firstMatch(instruction);
  if (replace != null) {
    final found = _find(lines, index, replace[1]!);
    if (found == null) return null;
    return insertion(replace[2]!,
        at: found.to, deleteFrom: found.from, deleteTo: found.to);
  }

  final remove =
      RegExp(r'^leave out “([^”]*(?:“[^”]*”[^”]*)*)”\.?$').firstMatch(instruction);
  if (remove != null) {
    final found = _find(lines, index, remove[1]!);
    if (found == null) return null;
    return AmendmentPlacement(
      anchor: index,
      deleteFrom: found.from,
      deleteTo: found.to,
    );
  }

  final beside = RegExp(r'^(after|before) “(.+?)” insert( ?“.*|—)$')
      .firstMatch(instruction);
  if (beside != null) {
    final found = _find(lines, index, beside[2]!);
    if (found == null) return null;
    return insertion(beside[3]!,
        at: beside[1] == 'after' ? found.to : found.from);
  }

  final ends =
      RegExp(r'^at (end|beginning) insert( ?“.*|—)$').firstMatch(instruction);
  if (ends != null) {
    return insertion(ends[2]!,
        at: ends[1] == 'end' ? endOfLine : (line: index, offset: 0));
  }
  return null;
}
