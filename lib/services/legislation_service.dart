import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import '../models/act.dart';
import '../utils/amendment_ref.dart';

/// Acts from legislation.gov.uk, and how each got through Parliament from the
/// Bills API.
class LegislationService {
  final http.Client _client;

  LegislationService({http.Client? client}) : _client = client ?? http.Client();

  static const _bills = 'https://bills-api.parliament.uk/api/v1/Bills';

  Future<String> _get(Uri uri) async {
    final response = await _client.get(uri, headers: {
      'User-Agent': 'open-parliament/1.0',
    }).timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', uri);
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  /// One page of public general Acts, newest first.
  Future<({List<Act> acts, bool hasMore})> fetchActs({int page = 1}) async {
    final uri = Uri.https('www.legislation.gov.uk', '/ukpga/data.feed',
        page > 1 ? {'page': '$page'} : null);
    return parseActFeed(await _get(uri));
  }

  Future<ActText> fetchActText(Act act) async =>
      parseActXml(await _get(act.dataUrl));

  /// Sittings of the bill that became [act]. Empty when it can't be matched.
  Future<List<PassageSitting>> fetchPassage(Act act) async {
    final name = normaliseBillTitle(act.title);
    final search = Uri.parse(_bills).replace(queryParameters: {
      'SearchTerm': act.shortName.replaceFirst(RegExp(r' Act$'), ''),
      'BillStage': '11',
      'SortOrder': 'DateUpdatedDescending',
      'Take': '40',
    });
    final found = jsonDecode(await _get(search)) as Map<String, dynamic>;
    int? id;
    for (final bill in (found['items'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()) {
      if (normaliseBillTitle((bill['shortTitle'] as String?) ?? '') != name) {
        continue;
      }
      final assent = _sittingDates(bill['currentStage']).firstOrNull;
      if (assent != null && assent.difference(act.date).inDays.abs() <= 3) {
        id = (bill['billId'] as num?)?.toInt();
        break;
      }
    }
    if (id == null) return const [];
    final stages = jsonDecode(await _get(
      Uri.parse('$_bills/$id/Stages?Take=100'),
    )) as Map<String, dynamic>;
    return [
      for (final stage in (stages['items'] as List? ?? const [])
          .whereType<Map<String, dynamic>>())
        if (stage['house'] == 'Commons' || stage['house'] == 'Lords')
          for (final date in _sittingDates(stage))
            if (!date.isAfter(act.date))
              PassageSitting(date, stage['house'] as String),
    ];
  }

  static List<DateTime> _sittingDates(Object? stage) => [
        if (stage is Map<String, dynamic>)
          for (final s in (stage['stageSittings'] as List? ?? const [])
              .whereType<Map<String, dynamic>>())
            if (DateTime.tryParse((s['date'] as String?) ?? '') case final d?)
              DateTime(d.year, d.month, d.day),
      ];

  static ({List<Act> acts, bool hasMore}) parseActFeed(String source) {
    final feed = XmlDocument.parse(source).rootElement;
    String? value(XmlElement entry, String name) => entry.childElements
        .where((e) => e.name.local == name)
        .firstOrNull
        ?.getAttribute('Value');
    final acts = <Act>[];
    for (final entry
        in feed.childElements.where((e) => e.name.local == 'entry')) {
      String? child(String name) => entry.childElements
          .where((e) => e.name.local == name)
          .firstOrNull
          ?.innerText
          .trim();
      final year = int.tryParse(value(entry, 'Year') ?? '');
      final number = int.tryParse(value(entry, 'Number') ?? '');
      final title = child('title');
      final date = DateTime.tryParse(entry.childElements
              .where((e) => e.name.local == 'CreationDate')
              .firstOrNull
              ?.getAttribute('Date') ??
          '');
      if (year == null || number == null || title == null || date == null) {
        continue;
      }
      acts.add(Act(
        year: year,
        number: number,
        title: title,
        date: date,
        longTitle: child('summary') ?? '',
      ));
    }
    acts.sort((a, b) => b.date.compareTo(a.date));
    final hasMore = feed.childElements.any(
        (e) => e.name.local == 'link' && e.getAttribute('rel') == 'next');
    return (acts: acts, hasMore: hasMore);
  }

  /// Text of [element] with words kept apart and provision numbers dropped.
  static String _words(XmlElement element) {
    final buffer = StringBuffer();
    void walk(XmlNode node) {
      if (node is XmlText) {
        buffer.write(node.value);
      } else if (node is XmlElement) {
        if (node.name.local == 'Pnumber' ||
            node.name.local == 'CommentaryRef') {
          return;
        }
        final block = !const {
          'InternalLink', 'ExternalLink', 'Citation', 'CitationSubRef', //
          'Span', 'Emphasis', 'Strong', 'Term', 'Abbreviation', 'Addition',
          'Substitution', 'Acronym',
        }.contains(node.name.local);
        if (block) buffer.write(' ');
        node.children.forEach(walk);
        if (block) buffer.write(' ');
      }
    }

    walk(element);
    return buffer
        .toString()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAllMapped(RegExp(r' +([.,;:])'), (m) => m[1]!)
        .trim();
  }

  static XmlElement? _child(XmlElement element, String name) =>
      element.childElements.where((e) => e.name.local == name).firstOrNull;

  static final _routine = RegExp(
    r'^(general|final|supplementary|miscellaneous|extent|commencement|short title)'
    r'\b[^.]*?(provisions?|title|commencement|extent|general|final)?$',
    caseSensitive: false,
  );

  static ActText parseActXml(String source) {
    final root = XmlDocument.parse(source).rootElement;
    final body =
        root.descendantElements.where((e) => e.name.local == 'Body').firstOrNull;
    if (body == null) return const ActText();

    // The Act's largest divisions: Parts, else crossheadings, else sections.
    var headings = <ActHeading>[];
    for (final level in const ['Part', 'Pblock', 'P1group']) {
      headings = [
        for (final element in body.descendantElements)
          if (element.name.local == level &&
              // Not provisions the Act writes into other Acts.
              !element.ancestorElements
                  .any((a) => a.name.local == 'BlockAmendment'))
            if (_child(element, 'Title') case final title?)
              if (!_routine.hasMatch(_words(title)))
                ActHeading(
                  _sentenceCase(_words(title)),
                  _headingUrl(element),
                ),
      ];
      if (headings.length > 1) break;
    }

    final commencement = <String>[];
    for (final group
        in body.descendantElements.where((e) => e.name.local == 'P1group')) {
      final title = _child(group, 'Title');
      if (title == null ||
          !_words(title).toLowerCase().contains('commencement')) {
        continue;
      }
      final subsections = group.descendantElements
          .where((e) => e.name.local == 'P2')
          .where((e) => !e.ancestorElements
              .any((a) => a.name.local == 'BlockAmendment'))
          .toList();
      final parts = subsections.isNotEmpty
          ? subsections
          : group.childElements.where((e) => e.name.local == 'P1').toList();
      commencement.addAll(parts.map(_words));
    }
    return ActText(headings: headings, commencement: commencement);
  }

  static Uri _headingUrl(XmlElement element) {
    XmlElement? at = element;
    while (at != null) {
      final uri = at.getAttribute('DocumentURI') ??
          at.childElements.firstOrNull?.getAttribute('DocumentURI');
      if (uri != null) {
        return Uri.parse(uri.replaceFirst('http:', 'https:'));
      }
      at = at.parentElement;
    }
    return Uri.parse('https://www.legislation.gov.uk');
  }

  /// Part titles are often printed in capitals.
  static String _sentenceCase(String title) =>
      title.isNotEmpty && title == title.toUpperCase()
          ? title[0] + title.substring(1).toLowerCase()
          : title;

  void dispose() => _client.close();
}
