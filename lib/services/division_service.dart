import 'dart:convert';

import 'package:http/http.dart' as http;

/// One member's vote. [colour] is the votes service's `rrggbb` party colour.
class Voter {
  final int memberId;
  final String party;
  final String colour;

  const Voter({required this.memberId, required this.party, this.colour = ''});
}

/// A division and who voted each way. In the Lords, [ayes] are the Contents
/// and [noes] the Not contents.
class Division {
  final bool lords;
  final int id;
  final String title;
  final DateTime date;
  final int ayeCount;
  final int noCount;
  final List<Voter> ayes;
  final List<Voter> noes;

  const Division({
    required this.lords,
    required this.id,
    required this.title,
    required this.date,
    required this.ayeCount,
    required this.noCount,
    required this.ayes,
    required this.noes,
  });

  /// The division's page on votes.parliament.uk.
  Uri get url => Uri.https(
    'votes.parliament.uk',
    '/votes/${lords ? 'lords' : 'commons'}/division/$id',
  );

  factory Division.fromJson(Map<String, dynamic> json, {required bool lords}) {
    // The Commons service capitalises its keys, the Lords one doesn't.
    T read<T>(String commons, String peers) =>
        json[lords ? peers : commons] as T;

    List<Voter> voters(String commons, String peers) => [
      for (final row in read<List?>(commons, peers) ?? const [])
        Voter(
          memberId: (row[lords ? 'memberId' : 'MemberId'] as num).toInt(),
          party: (row[lords ? 'party' : 'Party'] as String?) ?? '',
          colour: (row[lords ? 'partyColour' : 'PartyColour'] as String?) ?? '',
        ),
    ];

    final ayes = voters('Ayes', 'contents');
    final noes = voters('Noes', 'notContents');
    return Division(
      lords: lords,
      id: read<num>('DivisionId', 'divisionId').toInt(),
      title: read<String?>('Title', 'title') ?? '',
      date: DateTime.parse(read<String>('Date', 'date')),
      ayeCount:
          read<num?>('AyeCount', 'authoritativeContentCount')?.toInt() ??
          ayes.length,
      noCount:
          read<num?>('NoCount', 'authoritativeNotContentCount')?.toInt() ??
          noes.length,
      ayes: ayes,
      noes: noes,
    );
  }
}

/// Division [number] of the sitting on [date] (`YYYY-MM-DD`). Hansard rows only
/// carry the number within the day, so the votes service is searched for the
/// division's own id first. Null when it has none; throws when the service
/// can't be reached.
Future<Division?> fetchDivision({
  required bool lords,
  required String date,
  required int number,
  http.Client? client,
}) async {
  final host =
      lords ? 'lordsvotes-api.parliament.uk' : 'commonsvotes-api.parliament.uk';
  final search =
      lords
          ? Uri.https(host, '/data/Divisions/search', {
            'StartDate': date,
            'EndDate': '${date}T23:59:59',
          })
          : Uri.https(host, '/data/divisions.json/search', {
            'queryParameters.startDate': date,
            'queryParameters.endDate': '${date}T23:59:59',
          });
  final http.Client used = client ?? http.Client();

  Future<dynamic> get(Uri uri) async {
    final response = await used
        .get(uri, headers: {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', uri);
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  try {
    for (final row in await get(search) as List) {
      final found = row[lords ? 'number' : 'Number'];
      final day = row[lords ? 'date' : 'Date'] as String?;
      final id = row[lords ? 'divisionId' : 'DivisionId'];
      if (found != number || !(day?.startsWith(date) ?? false) || id is! int) {
        continue;
      }
      final detail = await get(
        Uri.https(
          host,
          lords ? '/data/Divisions/$id' : '/data/division/$id.json',
        ),
      );
      return Division.fromJson(detail as Map<String, dynamic>, lords: lords);
    }
    return null;
  } finally {
    if (client == null) used.close();
  }
}
