/// A UK public general Act as listed by legislation.gov.uk.
class Act {
  final int year;
  final int number;

  /// Full title, such as "Armed Forces Act 2026".
  final String title;

  /// Date of Royal Assent.
  final DateTime date;

  /// "An Act to …".
  final String longTitle;

  const Act({
    required this.year,
    required this.number,
    required this.title,
    required this.date,
    required this.longTitle,
  });

  /// The title without the year, for lists already grouped by month.
  String get shortName => title.replaceFirst(RegExp(' $year\$'), '');

  Uri get url => Uri.parse('https://www.legislation.gov.uk/ukpga/$year/$number');
  Uri get dataUrl => Uri.parse('$url/data.xml');
}

/// One of the Act's own Parts or headings.
class ActHeading {
  final String title;
  final Uri url;

  const ActHeading(this.title, this.url);
}

/// The parts of an Act's text the Act page shows.
class ActText {
  final List<ActHeading> headings;

  /// The commencement section: one entry per subsection, as worded.
  final List<String> commencement;

  const ActText({this.headings = const [], this.commencement = const []});
}

/// One sitting of a bill in one House, on the way to becoming an Act.
class PassageSitting {
  final DateTime date;
  final String house;

  const PassageSitting(this.date, this.house);
}
