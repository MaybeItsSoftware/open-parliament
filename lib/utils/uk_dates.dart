const monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

String shortMonth(DateTime date) => monthNames[date.month - 1].substring(0, 3);

/// "14 December", with the year when it isn't this year's.
String dayMonth(DateTime date, {DateTime? today}) {
  final text = '${date.day} ${monthNames[date.month - 1]}';
  return date.year == (today ?? DateTime.now()).year
      ? text
      : '$text ${date.year}';
}

/// "14 December 2026".
String longDate(DateTime date) =>
    '${date.day} ${monthNames[date.month - 1]} ${date.year}';

/// "14 Dec 2026".
String mediumDate(DateTime date) =>
    '${date.day} ${shortMonth(date)} ${date.year}';

/// "14 Dec".
String shortDate(DateTime date) => '${date.day} ${shortMonth(date)}';
