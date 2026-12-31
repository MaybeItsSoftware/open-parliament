/// The money parts of an MP's Register of Members' Financial Interests, from
/// `interests-api.parliament.uk`.
library;

/// The four money tabs.
enum MoneyKind { earnings, gifts, visits, donations }

/// One row on a money tab.
class MoneyEntry {
  /// Payer, donor or place visited.
  final String title;

  /// Job and hours, or what was given. May be empty.
  final String detail;

  /// Pounds registered; null when the register gives no figure.
  final double? amount;

  /// When it was received or the visit began.
  final DateTime? date;

  const MoneyEntry({
    required this.title,
    this.detail = '',
    this.amount,
    this.date,
  });
}

/// A member's register, split by tab.
class MoneyRegister {
  final Map<MoneyKind, List<MoneyEntry>> _entries;

  const MoneyRegister(this._entries);

  List<MoneyEntry> entries(MoneyKind kind) => _entries[kind] ?? const [];

  double total(MoneyKind kind) =>
      entries(kind).fold(0, (sum, e) => sum + (e.amount ?? 0));

  /// Builds the tabs from API `items` fetched with `ExpandChildInterests`.
  ///
  /// Category numbers: 1 (and 1.x) earnings, 2 donations, 3 gifts from UK
  /// sources, 4 visits, 5 gifts from outside the UK. The rest (property,
  /// shares, family) carry no payments and are left out.
  factory MoneyRegister.fromApi(List<Map<String, dynamic>> items) {
    final ids = {for (final i in items) i['id']};
    final out = {for (final k in MoneyKind.values) k: <MoneyEntry>[]};
    for (final item in items) {
      // A payment listed both on its own and under its job counts once.
      final parent = item['parentInterestId'];
      if (parent != null && ids.contains(parent)) continue;
      final number =
          (item['category'] as Map<String, dynamic>?)?['number']?.toString() ??
          '';
      final fields = _fields(item);
      switch (number.split('.').first) {
        case '1':
          out[MoneyKind.earnings]!.add(_job(item, fields));
        case '2':
          out[MoneyKind.donations]!.add(_payment(item, fields));
        case '3' || '5':
          out[MoneyKind.gifts]!.add(_payment(item, fields));
        case '4':
          out[MoneyKind.visits]!.add(_visit(item, fields));
      }
    }
    out[MoneyKind.earnings]!.sort(
      (a, b) => (b.amount ?? 0).compareTo(a.amount ?? 0),
    );
    for (final kind in [
      MoneyKind.gifts,
      MoneyKind.visits,
      MoneyKind.donations,
    ]) {
      out[kind]!.sort(
        (a, b) =>
            (b.date ?? DateTime(1970)).compareTo(a.date ?? DateTime(1970)),
      );
    }
    return MoneyRegister(out);
  }
}

Map<String, dynamic> _fields(Map<String, dynamic> item) => {
  for (final f in (item['fields'] as List? ?? const []))
    if (f is Map) f['name'] as String: f['values'] ?? f['value'],
};

String _text(Object? v) => v is String ? v.trim() : '';

double? _number(Object? v) =>
    v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;

String _summary(Map<String, dynamic> item) => _text(item['summary']);

/// A job (or one-off piece of work) with every payment registered under it.
MoneyEntry _job(Map<String, dynamic> item, Map<String, dynamic> fields) {
  final payments = [
    fields,
    for (final child in (item['childInterests'] as List? ?? const []))
      if (child is Map<String, dynamic>) _fields(child),
  ];
  double? amount;
  var hours = 0.0;
  String regular = '';
  var job = _text(fields['JobTitle']);
  var payer = _text(fields['PayerName']);
  DateTime? date;
  for (final p in payments) {
    final value = _number(p['Value']);
    if (value != null) amount = (amount ?? 0) + value;
    hours += _number(p['HoursWorked']) ?? 0;
    if (job.isEmpty) job = _text(p['JobTitle']);
    if (payer.isEmpty) payer = _text(p['PayerName']);
    if (payer.isEmpty) payer = _text(p['UltimatePayerName']);
    final every = _text(p['RegularityOfPayment']);
    if (every.isNotEmpty && value != null) {
      regular = '${formatPounds(value)} ${every.toLowerCase()}';
    }
    final received = _date(p['ReceivedDate']);
    if (received != null && (date == null || received.isAfter(date))) {
      date = received;
    }
  }
  final hoursText =
      hours > 0
          ? '${_trim(hours)} ${hours == 1 ? 'hour' : 'hours'}'
          : '';
  return MoneyEntry(
    title: payer.isNotEmpty ? payer : _summary(item),
    detail: [job, hoursText, regular].where((s) => s.isNotEmpty).join(', '),
    amount: amount,
    date: date,
  );
}

/// A gift or donation.
MoneyEntry _payment(Map<String, dynamic> item, Map<String, dynamic> fields) {
  final donor = _text(fields['DonorName']);
  return MoneyEntry(
    title: donor.isNotEmpty ? donor : _summary(item),
    detail: _text(fields['PaymentDescription']),
    amount: _number(fields['Value']),
    date: _date(fields['ReceivedDate']),
  );
}

/// A visit: `VisitLocations` and `Donors` are lists of field lists.
MoneyEntry _visit(Map<String, dynamic> item, Map<String, dynamic> fields) {
  List<Map<String, dynamic>> groups(Object? v) => [
    for (final group in (v is List ? v : const []))
      if (group is List) _fields({'fields': group}),
  ];

  final places =
      {
        for (final l in groups(fields['VisitLocations']))
          _text(l['Country']),
      }.where((s) => s.isNotEmpty).toList();
  final donors = groups(fields['Donors']);
  double? amount;
  for (final d in donors) {
    final value = _number(d['Value']);
    if (value != null) amount = (amount ?? 0) + value;
  }
  final names =
      {for (final d in donors) _text(d['Name'])}
          .where((s) => s.isNotEmpty)
          .toList();
  final purpose = _text(fields['Purpose']);
  return MoneyEntry(
    title: places.isNotEmpty ? places.join(', ') : _summary(item),
    detail: [
      if (purpose.isNotEmpty) purpose,
      if (names.isNotEmpty) 'Paid for by ${names.join(', ')}',
    ].join('\n'),
    amount: amount,
    date: _date(fields['StartDate']),
  );
}

String _trim(double v) =>
    v == v.roundToDouble() ? _commas(v.round()) : v.toStringAsFixed(1);

String _commas(int v) => v.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);

/// "£564,075", to the nearest pound.
String formatPounds(double value) => '£${_commas(value.round())}';
