import 'package:flutter/material.dart';

import '../reader_selection.dart';

/// Splits [text] into spans, wrapping every case-insensitive occurrence of
/// [query] with [highlightStyle] merged over [style]. Used to mark
/// find-in-transcript search matches inline within speech text and speaker
/// names. Returns a single unhighlighted span when [query] is empty.
List<InlineSpan> highlightedSpans({
  required String text,
  required String query,
  TextStyle? style,
  required TextStyle highlightStyle,
}) {
  final needle = query.trim();
  if (needle.isEmpty) {
    return [TextSpan(text: text, style: style)];
  }

  final lowerText = text.toLowerCase();
  final lowerNeedle = needle.toLowerCase();
  final spans = <InlineSpan>[];
  var start = 0;
  while (true) {
    final index = lowerText.indexOf(lowerNeedle, start);
    if (index < 0) {
      spans.add(TextSpan(text: text.substring(start), style: style));
      break;
    }
    if (index > start) {
      spans.add(TextSpan(text: text.substring(start, index), style: style));
    }
    spans.add(
      TextSpan(
        text: text.substring(index, index + needle.length),
        style: style?.merge(highlightStyle) ?? highlightStyle,
      ),
    );
    start = index + needle.length;
  }
  return spans;
}

/// Drop-in replacement for [Text] that highlights occurrences of [query]
/// (typically the active find-in-transcript search term).
class HighlightedText extends StatelessWidget {
  final String text;
  final String query;
  final TextStyle? style;
  final TextAlign? textAlign;

  /// How many characters at the start to set in [leadStyle]: a question's
  /// number.
  final int lead;
  final TextStyle? leadStyle;

  const HighlightedText(
    this.text, {
    super.key,
    required this.query,
    this.style,
    this.textAlign,
    this.lead = 0,
    this.leadStyle,
  });

  @override
  Widget build(BuildContext context) {
    final marks = SavedMarks.of(context, text);
    if (query.trim().isEmpty && marks.isEmpty && lead == 0) {
      return Text(text, style: style, textAlign: textAlign);
    }
    final theme = Theme.of(context);
    final highlightStyle = TextStyle(
      backgroundColor: theme.colorScheme.tertiaryContainer,
      color: theme.colorScheme.onTertiaryContainer,
      fontWeight: FontWeight.bold,
    );
    List<InlineSpan> searched(String part, TextStyle? style) =>
        highlightedSpans(
          text: part,
          query: query,
          style: style,
          highlightStyle: highlightStyle,
        );

    final marked = (style ?? const TextStyle()).copyWith(
      backgroundColor: theme.colorScheme.primaryContainer,
      color: theme.colorScheme.onPrimaryContainer,
    );
    final spans = <InlineSpan>[];
    var at = lead;
    if (lead > 0) {
      spans.addAll(searched(text.substring(0, lead), style?.merge(leadStyle)));
    }
    for (final mark in marks) {
      if (mark.start < at || mark.end > text.length) continue;
      if (mark.start > at) {
        spans.addAll(searched(text.substring(at, mark.start), style));
      }
      spans.addAll(searched(text.substring(mark.start, mark.end), marked));
      at = mark.end;
    }
    if (at < text.length) spans.addAll(searched(text.substring(at), style));
    return Text.rich(TextSpan(children: spans), textAlign: textAlign);
  }
}
