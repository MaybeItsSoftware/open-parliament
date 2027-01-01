/// Turns an Act's legal wording into the short facts the Acts screens show.
library;

import '../models/act.dart';
import 'uk_dates.dart';

const _verbs = {
  'Continue': 'Continues',
  'Repeal': 'Repeals',
  'Specify': 'Specifies',
  'Authorise': 'Authorises',
  'Increase': 'Increases',
  'Amend': 'Amends',
  'Remove': 'Removes',
  'Enabling': 'Enables',
  'Enable': 'Enables',
  'Abolish': 'Abolishes',
  'Allow': 'Allows',
  'Confer': 'Confers',
  'Create': 'Creates',
  'Establish': 'Establishes',
  'Extend': 'Extends',
  'Give': 'Gives',
  'Impose': 'Imposes',
  'Introduce': 'Introduces',
  'Prohibit': 'Prohibits',
  'Provide': 'Provides',
  'Reduce': 'Reduces',
  'Reform': 'Reforms',
  'Regulate': 'Regulates',
  'Require': 'Requires',
  'Restrict': 'Restricts',
  'Transfer': 'Transfers',
};

/// One plain line from an Act's long title: the first thing it does, without
/// "An Act to make provision about".
String plainActLine(String longTitle, {int limit = 84}) {
  var s = longTitle
      .trim()
      .replaceAll(RegExp(r';? and for connected purposes\.?$'), '')
      .split(';')
      .first
      .replaceFirst(
        RegExp(r'^An Act to (make provision (about|for|to amend|in '
            r'relation to|to)?\s*)?'),
        '',
      )
      .replaceAll(RegExp(r'^[\s.]+|[\s.]+$'), '');
  if (s.isEmpty) return '';
  s = s[0].toUpperCase() + s.substring(1);
  for (final verb in _verbs.entries) {
    if (s.startsWith('${verb.key} ')) {
      s = verb.value + s.substring(verb.key.length);
      break;
    }
  }
  if (s.length > limit) {
    final cut = s.substring(0, limit - 2);
    final space = cut.lastIndexOf(' ');
    s = '${space > 0 ? cut.substring(0, space) : cut}…';
  }
  return s;
}

/// One row of "When it takes effect".
class Commencement {
  final String title;
  final String detail;

  /// Already in force.
  final bool inForce;

  const Commencement(this.title, this.detail, {this.inForce = false});
}

const _numbers = {
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, //
  'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12,
};

final _rule = RegExp(
  r'^(.*?)\bcomes? into force '
  r'(?:(on the day on which (?:this Act|it) is passed|on Royal Assent)'
  r'|at the end of the period of (\w+) months? beginning with the day on '
  r'which (?:this Act|it) is passed'
  r'|on such day or days as (.+?) may(?: by regulations)? appoint(?: by regulations)?'
  r'|on such day as (.+?) may(?: by regulations)? appoint(?: by regulations)?'
  r'|on (\d{1,2}) (January|February|March|April|May|June|July|August|September|October|November|December) (\d{4}))'
  r'\s*(?:—|:|\.|$)',
);

DateTime _addMonths(DateTime date, int months) {
  final month = DateTime(date.year, date.month + months);
  final days = DateTime(month.year, month.month + 1, 0).day;
  // "At the end of the period of two months beginning with" 14 December
  // is the start of 14 February.
  return date.day <= days
      ? DateTime(month.year, month.month, date.day)
      : DateTime(month.year, month.month + 1);
}

/// Reads a commencement section. Returns null unless every sentence about
/// coming into force is one of the standard forms, so the caller can show the
/// Act's own wording instead.
List<Commencement>? parseCommencement(
  List<String> subsections,
  DateTime assent, {
  DateTime? today,
}) {
  final now = today ?? DateTime.now();
  var immediately = false;
  var whole = false;
  final dated = <DateTime, String>{};
  String? decider;
  var found = false;

  for (final raw in subsections) {
    final text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (!RegExp(r'\b(comes?|brought) into force\b').hasMatch(text)) continue;
    final m = _rule.firstMatch(text);
    if (m == null) return null;
    final subject = m[1]!.toLowerCase();
    // Exceptions and conditions change what the sentence means.
    if (RegExp(r'except|subject to|unless|but |if |so far|purpose')
        .hasMatch(subject)) {
      return null;
    }
    // Anything after the rule must be a list of the provisions, not more rules.
    final tail = text.substring(m.end);
    if (RegExp(r'into force|except|subject to|for the purposes|so far as')
        .hasMatch(tail)) {
      return null;
    }
    found = true;
    if (subject.trim() == 'this act') whole = true;
    if (m[2] != null) {
      immediately = true;
    } else if (m[3] != null) {
      final months = _numbers[m[3]!.toLowerCase()] ?? int.tryParse(m[3]!);
      if (months == null) return null;
      final word = months == 1 ? 'month' : 'months';
      final count = _numbers.entries
          .where((e) => e.value == months)
          .map((e) => e.key)
          .firstOrNull;
      final label = count == null
          ? '$months'
          : count[0].toUpperCase() + count.substring(1);
      dated[_addMonths(assent, months)] = '$label $word after Royal Assent';
    } else if (m[4] != null || m[5] != null) {
      decider = (m[4] ?? m[5])!.replaceFirst(RegExp(r'^The '), 'the ');
    } else {
      final month = monthNames.indexOf(m[7]!) + 1;
      dated[DateTime(int.parse(m[8]!), month, int.parse(m[6]!))] =
          'Date set in the Act';
    }
  }
  if (!found) return null;

  final rows = <Commencement>[];
  if (immediately) {
    final all = whole && dated.isEmpty && decider == null;
    rows.add(Commencement(
      all ? 'All of it now' : 'Some of it now',
      'Since ${dayMonth(assent, today: now)}',
      inForce: true,
    ));
  }
  for (final date in dated.keys.toList()..sort()) {
    final passed = !date.isAfter(now);
    final lead = rows.isNotEmpty
        ? 'More'
        : whole && dated.length == 1 && decider == null
            ? 'All of it'
            : 'Some of it';
    rows.add(Commencement(
      '$lead ${passed ? 'since' : 'on'} ${longDate(date)}',
      dated[date]!,
      inForce: passed,
    ));
  }
  if (decider != null) {
    rows.add(Commencement(
      rows.isEmpty ? 'Not yet' : 'The rest later',
      'When $decider decides',
    ));
  }
  return rows;
}

/// A stretch of a bill's passage spent in one House.
class PassageRun {
  final String house;
  final DateTime start;
  final DateTime end;

  const PassageRun(this.house, this.start, this.end);
}

/// Groups sittings into unbroken runs in the same House, oldest first.
List<PassageRun> passageRuns(List<PassageSitting> sittings) {
  final sorted = [...sittings]..sort((a, b) => a.date.compareTo(b.date));
  final runs = <PassageRun>[];
  for (final s in sorted) {
    if (runs.isNotEmpty && runs.last.house == s.house) {
      runs.last = PassageRun(s.house, runs.last.start, s.date);
    } else {
      runs.add(PassageRun(s.house, s.date, s.date));
    }
  }
  return runs;
}

/// "11 months to pass".
String timeToPass(DateTime start, DateTime end) {
  final days = DateTime.utc(end.year, end.month, end.day)
      .difference(DateTime.utc(start.year, start.month, start.day))
      .inDays;
  String count(int n, String unit) => '$n ${n == 1 ? unit : '${unit}s'}';
  if (days < 14) return '${count(days < 1 ? 1 : days, 'day')} to pass';
  if (days < 60) return '${count((days / 7).round(), 'week')} to pass';
  final months = (days / 30.44).round();
  if (months < 24) return '${count(months, 'month')} to pass';
  return '${count((months / 12).round(), 'year')} to pass';
}
