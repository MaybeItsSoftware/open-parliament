/// One Standing Order of either House: what it is called and where to read it.
/// The wording is deliberately not held here; see [url].
class StandingOrder {
  final String house; // 'Commons' or 'Lords'
  final String number; // e.g. '24', '22A'
  final String title;

  /// The heading Parliament groups it under.
  final String section;

  /// Its page on api.parliament.uk/standing-orders.
  final int pageId;

  const StandingOrder({
    required this.house,
    required this.number,
    required this.title,
    required this.section,
    required this.pageId,
  });

  String get id => '${house.toLowerCase()}-$number';

  /// Parliament's own page for the order, with its text and history.
  String get url => 'https://api.parliament.uk/standing-orders/orders/$pageId';

  /// Display label, e.g. "Standing Order No. 24"
  String get displayLabel => 'Standing Order No. $number';

  /// Short code, e.g. "SO 24"
  String get shortCode => 'SO $number';
}
