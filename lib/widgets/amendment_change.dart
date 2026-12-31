/// Shared colours and wording for showing what an amendment changes.
library;

import 'package:flutter/material.dart';

import '../models/amendment.dart';
import '../utils/amendment_diff.dart';

/// Struck-through red for removed text.
TextStyle removedStyle(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final colour = dark ? const Color(0xFFFFDAD6) : const Color(0xFF8C1D18);
  return TextStyle(
    color: colour,
    backgroundColor: dark ? const Color(0xFF5C1A16) : const Color(0xFFFFDAD6),
    decoration: TextDecoration.lineThrough,
    decorationColor: colour,
  );
}

/// Green for added text.
TextStyle addedStyle(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return TextStyle(
    color: dark ? const Color(0xFFC4EFD0) : const Color(0xFF0B4F2A),
    backgroundColor: dark ? const Color(0xFF14442A) : const Color(0xFFC4EFD0),
  );
}

String amendmentText(String html) => cleanAmendmentHtml(html)
    .replaceAll('\u0001', '')
    .replaceAll('\u0002', '')
    .trim();

/// One row's worth of an amendment: the removed and added words, or the name
/// of a new clause.
InlineSpan amendmentSnippet(BuildContext context, Amendment a) {
  final lines = [for (final l in a.lines) amendmentText(l.text)];
  if (lines.isEmpty) return TextSpan(text: 'Amendment ${a.number}');
  final added = RegExp(r'following (?:new )?(Clause|Schedule)')
      .firstMatch(lines.first);
  if (added != null) {
    final name = lines.length > 1
        ? lines[1].replaceAll(RegExp(r'^[“\s]+|[”\s]+$'), '')
        : '';
    final kind = 'New ${added[1]!.toLowerCase()}';
    return TextSpan(text: name.isEmpty ? kind : '$kind: $name');
  }
  final spans = <InlineSpan>[];
  for (final segment in segmentAmendment(lines).expand((s) => s)) {
    final style = switch (segment.op) {
      DiffOp.deleted => removedStyle(context),
      DiffOp.inserted => addedStyle(context),
      _ => null,
    };
    if (style == null || segment.text.trim().isEmpty) continue;
    if (spans.isNotEmpty) spans.add(const TextSpan(text: ' '));
    spans.add(TextSpan(text: segment.text.trim(), style: style));
  }
  if (spans.isNotEmpty) return TextSpan(children: spans);
  // No quoted words, so give the instruction itself.
  return TextSpan(
    text: lines.first
        .replaceFirst(
          RegExp(r'^(?:(?:Clause|Schedule) \w+, )?page \d+, (?:line \d+, )?',
              caseSensitive: false),
          '',
        )
        .replaceFirstMapped(
            RegExp(r'^[a-z]'), (m) => m[0]!.toUpperCase()),
  );
}

/// "Clause 4, page 3, line 38, Baroness Merron".
String amendmentPlace(Amendment a, {bool withSponsor = true}) {
  final after = a.lines.isEmpty
      ? null
      : RegExp(r'^After (Clause|Schedule) (\w+),')
          .firstMatch(amendmentText(a.lines.first.text));
  return [
    if (after != null)
      'After ${after[1]!.toLowerCase()} ${after[2]}'
    else ...[
      if (a.clause != null) 'Clause ${a.clause}',
      if (a.schedule != null) 'Schedule ${a.schedule}',
      if (a.page != null) 'page ${a.page}',
      if (a.line != null) 'line ${a.line}',
    ],
    if (withSponsor && a.sponsors.isNotEmpty) a.sponsors.first,
  ].join(', ');
}
