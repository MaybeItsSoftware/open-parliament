/// Reads a bill's published HTML into printed lines, using the
/// `<span class="pagelinereference" data-page data-line>` markers that
/// amendments refer to.
library;

/// One printed line of a bill.
class BillLine {
  final int page;
  final int line;
  final String text;

  /// Nesting depth, for indenting.
  final int indent;

  /// A clause or crossheading title.
  final bool heading;

  /// The clause or schedule the line sits in, as printed ("4", "1C").
  final String? clause;
  final String? schedule;

  const BillLine({
    required this.page,
    required this.line,
    required this.text,
    this.indent = 0,
    this.heading = false,
    this.clause,
    this.schedule,
  });
}

class _Element {
  final String tag;
  final Set<String> classes;
  final String id;
  const _Element(this.tag, this.classes, this.id);
}

class _Line {
  final int page;
  final int line;
  final int indent;
  final bool heading;
  final String? clause;
  final String? schedule;
  final StringBuffer text = StringBuffer();
  _Line(this.page, this.line, this.indent, this.heading, this.clause,
      this.schedule);
}

const _voidTags = {
  'br', 'meta', 'img', 'hr', 'link', 'input', 'col', 'wbr', 'area', 'base', //
};
final _token = RegExp(r'<!--[\s\S]*?-->|<[^>]*>|[^<]+');
final _tagName = RegExp(r'^</?\s*([a-zA-Z0-9:-]+)');
final _attribute = RegExp(r'([a-zA-Z_:-]+)\s*=\s*"([^"]*)"');
final _clauseId = RegExp(r'^sec_(\d+[A-Z]*)$');
final _scheduleId = RegExp(r'^sched_(\d+[A-Z]*)$');
final _paraClass = RegExp(r'^para(\d+)$');

/// Parses [html] into lines in printed order. Text before the first marker
/// (contents list, preamble) is dropped. Returns an empty list when the
/// document carries no markers.
List<BillLine> parseBillHtml(String html) {
  final stack = <_Element>[];
  final lines = <_Line>[];
  _Line? current;
  // Text after a line break that belongs to the next marked line, such as
  // the opening quote printed before a definition.
  final pending = StringBuffer();
  var broken = false;

  void flush() {
    if (pending.toString().trim().isNotEmpty) current?.text.write(pending);
    pending.clear();
    broken = false;
  }

  for (final match in _token.allMatches(html)) {
    final token = match[0]!;
    if (!token.startsWith('<')) {
      if (stack.any((e) => e.tag == 'style' || e.tag == 'script')) continue;
      if (broken) {
        pending.write(token);
      } else {
        current?.text.write(token);
      }
      continue;
    }
    final name = _tagName.firstMatch(token)?.group(1)?.toLowerCase();
    if (name == null) continue;
    if (token.startsWith('</')) {
      final at = stack.lastIndexWhere((e) => e.tag == name);
      if (at >= 0) stack.removeRange(at, stack.length);
      continue;
    }
    if (name == 'br') {
      // A break only ends the line if more marked text follows. An opening
      // quote left before it starts the next line.
      final line = current;
      if (line != null && !broken) {
        var text = line.text.toString().trimRight();
        if (text.endsWith('“')) {
          text = text.substring(0, text.length - 1);
          pending.write('“');
        }
        line.text
          ..clear()
          ..write('$text ');
      }
      broken = true;
      continue;
    }
    final attributes = {
      for (final a in _attribute.allMatches(token)) a[1]!: a[2]!,
    };
    final element = _Element(
      name,
      (attributes['class'] ?? '').split(' ').toSet(),
      attributes['id'] ?? '',
    );
    if (name == 'section' || element.classes.contains('schedule')) {
      // The next clause's text never continues the previous line.
      flush();
      broken = current != null;
    }
    if (!_voidTags.contains(name) && !token.endsWith('/>')) stack.add(element);

    if (!element.classes.contains('pagelinereference')) continue;
    final page = int.tryParse(attributes['data-page'] ?? '');
    final number = int.tryParse(attributes['data-line'] ?? '');
    if (page == null || number == null) continue;
    final last = current;
    if (last != null && last.page == page && last.line == number) {
      flush();
      continue;
    }

    String? clause;
    String? schedule;
    var para = 0;
    var quoted = 0;
    var heading = false;
    for (final e in stack) {
      clause = _clauseId.firstMatch(e.id)?.group(1) ?? clause;
      final s = _scheduleId.firstMatch(e.id)?.group(1);
      if (s != null) {
        schedule = s;
        clause = null;
      }
      if (e.tag == 'blockquote') quoted++;
      for (final c in e.classes) {
        final level = int.tryParse(_paraClass.firstMatch(c)?.group(1) ?? '');
        if (level != null && level > para) para = level;
      }
      if (e.classes.contains('heading') || e.classes.contains('with-header')) {
        heading = true;
      }
    }
    current =
        _Line(page, number, para + quoted, heading, clause, schedule)
          ..text.write(pending);
    pending.clear();
    broken = false;
    lines.add(current);
  }
  flush();

  return [
    for (final l in lines)
      BillLine(
        page: l.page,
        line: l.line,
        text: _clean(l.text.toString()),
        indent: l.indent,
        heading: l.heading,
        clause: l.clause,
        schedule: l.schedule,
      ),
  ];
}

final _entity = RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);');
const _named = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ',
  'mdash': '—', 'ndash': '–', 'lsquo': '‘', 'rsquo': '’',
  'ldquo': '“', 'rdquo': '”', 'pound': '£', //
};

String _clean(String raw) => raw
    .replaceAllMapped(_entity, (m) {
      final e = m[1]!;
      if (e.startsWith('#x')) {
        return String.fromCharCode(int.parse(e.substring(2), radix: 16));
      }
      if (e.startsWith('#')) {
        return String.fromCharCode(int.parse(e.substring(1)));
      }
      return _named[e] ?? m[0]!;
    })
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
