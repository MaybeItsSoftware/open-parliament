import 'dart:convert';

import 'package:http/http.dart' as http;

/// Member ids of the Prime Minister and the Leader of the Opposition, who have
/// their faces on the front benches of the chamber.
typedef FrontBench = ({int? primeMinister, int? opposition});

/// Both lists of posts start with the leader. Either id is null if it can't be
/// read.
Future<FrontBench> fetchFrontBench({http.Client? client}) async {
  final http.Client used = client ?? http.Client();

  Future<int?> leader(String list) async {
    try {
      final response = await used
          .get(
            Uri.https('members-api.parliament.uk', '/api/Posts/$list'),
            headers: {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final posts = jsonDecode(response.body) as List;
      final holder = posts.first['value']['postHolders'][0];
      return (holder['member']['value']['id'] as num).toInt();
    } catch (_) {
      return null;
    }
  }

  try {
    final ids = await Future.wait([
      leader('GovernmentPosts'),
      leader('OppositionPosts'),
    ]);
    return (primeMinister: ids[0], opposition: ids[1]);
  } finally {
    if (client == null) used.close();
  }
}
