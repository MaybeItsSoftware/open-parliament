import 'dart:math' as math;

import 'package:flutter/painting.dart' show TextRange;

import '../models/saved_speech.dart';
import 'speech_share.dart';

/// The id a highlighted section is saved under: the row it came from and where
/// in that row's text it lies.
String highlightId(String rowId, int start, int end) => '$rowId#$start-$end';

/// Where [selected] lies in [text]. [start] is where the selection said it
/// began, which tells apart words that occur twice.
TextRange? locateSelection(String text, String selected, int? start) {
  if (selected.isEmpty) return null;
  final at = start != null &&
          start >= 0 &&
          start + selected.length <= text.length &&
          text.startsWith(selected, start)
      ? start
      : text.indexOf(selected);
  return at < 0 ? null : TextRange(start: at, end: at + selected.length);
}

/// The parts of the row [rowId], reading [text], that have been saved, merged
/// where they overlap.
List<TextRange> savedRanges(
  Iterable<SavedSpeech> saved,
  String rowId,
  String text,
) {
  final found = <TextRange>[];
  for (final speech in saved) {
    if (!speech.speechId.startsWith('$rowId#')) continue;
    final words = speech.speechText.replaceAll(RegExp(r'^…|…$'), '');
    final offset = RegExp(r'#(\d+)-\d+$').firstMatch(speech.speechId)?.group(1);
    final range = locateSelection(
      text,
      words,
      offset == null ? null : int.parse(offset),
    );
    if (range != null) found.add(range);
  }
  found.sort((a, b) => a.start.compareTo(b.start));
  final merged = <TextRange>[];
  for (final range in found) {
    if (merged.isNotEmpty && range.start <= merged.last.end) {
      merged.last = TextRange(
        start: merged.last.start,
        end: math.max(merged.last.end, range.end),
      );
    } else {
      merged.add(range);
    }
  }
  return merged;
}

/// Highlighted words from one or more speakers as text to send. [parts] are in
/// reading order; consecutive parts from one speaker read as one quotation.
String buildHighlightShareText(List<SavedSpeech> parts) {
  final turns = <(String, List<String>)>[];
  for (final part in parts) {
    if (turns.isEmpty || turns.last.$1 != part.speakerName) {
      turns.add((part.speakerName, []));
    }
    turns.last.$2.add(part.speechText);
  }
  final first = parts.first;
  if (turns.length == 1) {
    return buildSpeechShareText(
      speakerName: first.speakerName,
      speechText: turns.single.$2.join('\n\n'),
      debateTitle: first.debateTitle,
      displayDate: first.displayDate,
      sourceUrl: first.sourceUrl,
    );
  }
  final quoted = [
    for (final (speaker, words) in turns)
      '${speaker.isEmpty ? '' : '$speaker: '}“${words.join('\n\n')}”',
  ];
  return '${quoted.join('\n\n')}\n\n${buildSpeechAttribution(
    speakerName: '',
    debateTitle: first.debateTitle,
    displayDate: first.displayDate,
    sourceUrl: first.sourceUrl,
  )}';
}
