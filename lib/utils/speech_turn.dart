import '../models/speech.dart';

/// Row indices of the whole speech that the row at [index] belongs to: the
/// paragraph naming the speaker and everything Hansard printed after it as
/// more of the same, skipping interruptions along the way.
List<int> speechRows(List<Speech> speeches, int index) {
  final pressed = speeches[index];
  if (pressed.isQuotedText) {
    var start = index;
    while (start > 0 && speeches[start - 1].isQuotedText) {
      start--;
    }
    return [
      for (var i = start; i < speeches.length && speeches[i].isQuotedText; i++)
        i,
    ];
  }
  if (pressed.isInterjection) return [index];

  var start = index;
  if (pressed.isFollowOn) {
    while (start > 0 &&
        (speeches[start].isFollowOn || speeches[start].isInterjection)) {
      start--;
    }
  }
  final rows = [start];
  for (var i = start + 1; i < speeches.length; i++) {
    final speech = speeches[i];
    if (speech.isFollowOn) {
      rows.add(i);
    } else if (!speech.isInterjection) {
      break;
    }
  }
  // A written answer opens on an unnamed "Observations from" line.
  if (rows.length > 1 && !speeches[rows.first].hasNamedSpeaker) {
    rows.removeAt(0);
  }
  return rows.contains(index) ? rows : [index];
}
