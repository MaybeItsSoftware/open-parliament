import '../models/speech.dart';
import 'questions.dart';

/// What starts at a mark on the reader's scrollbar.
enum SectionKind { heading, question, division }

class ReaderSection {
  /// Row of the transcript list the section starts on.
  final int row;
  final String title;
  final SectionKind kind;

  const ReaderSection({
    required this.row,
    required this.title,
    required this.kind,
  });
}

/// The places worth going to in [speeches]: where each subject starts, each
/// further question under it, and each vote. [nameOf] names the speaker of a
/// speech, to tell apart questions filed under one subject. Rows are counted
/// from [firstRow].
List<ReaderSection> readerSections(
  List<Speech> speeches, {
  required String Function(Speech speech) nameOf,
  String fallbackTitle = '',
  int firstRow = 0,
}) {
  final sections = <ReaderSection>[];
  String? debate;
  var title = '';
  // Where the current subject's mark is, until its first question is seen.
  int? unasked;
  for (var i = 0; i < speeches.length; i++) {
    final speech = speeches[i];
    final row = i + firstRow;
    final opens = speech.debateId != debate;
    if (opens) {
      debate = speech.debateId;
      final own = speech.debateTitle.trim();
      title = own.isEmpty ? fallbackTitle : own;
      unasked = sections.length;
      sections.add(
        ReaderSection(row: row, title: title, kind: SectionKind.heading),
      );
    }
    if (speech.isDivision) {
      final vote = ReaderSection(
        row: row,
        title: 'Vote',
        kind: SectionKind.division,
      );
      if (opens) {
        sections.last = vote;
        unasked = null;
      } else {
        sections.add(vote);
      }
    } else if (isQuestion(speech) &&
        // Questions taken together are one place to go to.
        (opens || !isQuestion(speeches[i - 1]))) {
      final first = unasked;
      if (first != null) {
        // The subject's own mark is where its first question is found.
        sections[first] = ReaderSection(
          row: sections[first].row,
          title: title,
          kind: SectionKind.question,
        );
        unasked = null;
      } else {
        final name = nameOf(speech);
        sections.add(
          ReaderSection(
            row: row,
            title: name.isEmpty ? title : '$title: $name',
            kind: SectionKind.question,
          ),
        );
      }
    }
  }
  return sections;
}

/// The marks of [sections] there is room to draw, at least [minGap] apart on a
/// bar [height] tall. [at] gives each one's place as a fraction of the bar.
/// Votes are kept first, then subjects, then further questions.
List<ReaderSection> thinSections(
  List<ReaderSection> sections, {
  required double Function(ReaderSection section) at,
  required double height,
  double minGap = 14,
}) {
  int rank(ReaderSection s) =>
      s.kind == SectionKind.division ? 0 : (s.title.contains(': ') ? 2 : 1);
  final byRank = [...sections]..sort((a, b) {
    final order = rank(a).compareTo(rank(b));
    return order != 0 ? order : a.row.compareTo(b.row);
  });
  // One slot per minGap of bar, so a long sitting is not compared mark by mark.
  final taken = <int, double>{};
  final kept = <ReaderSection>[];
  for (final section in byRank) {
    final y = at(section) * height;
    final slot = y ~/ minGap;
    final crowded = [slot - 1, slot, slot + 1].any((s) {
      final other = taken[s];
      return other != null && (other - y).abs() < minGap;
    });
    if (crowded) continue;
    taken[slot] = y;
    kept.add(section);
  }
  return kept..sort((a, b) => a.row.compareTo(b.row));
}
