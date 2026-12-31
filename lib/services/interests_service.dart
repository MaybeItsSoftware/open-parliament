import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/register_interest.dart';

/// Reads the Commons Register of Members' Financial Interests.
class InterestsService {
  static const _host = 'interests-api.parliament.uk';

  /// The most the API returns at once.
  static const _pageSize = 20;

  final http.Client _client;

  InterestsService({http.Client? client}) : _client = client ?? http.Client();

  /// Every entry for [memberId]. Throws if any page fails, so that totals are
  /// never worked out from part of a register.
  Future<MoneyRegister> fetchRegister(int memberId) async {
    final items = <Map<String, dynamic>>[];
    var total = 0;
    do {
      final response = await _client
          .get(
            Uri.https(_host, '/api/v1/Interests', {
              'MemberId': '$memberId',
              'ExpandChildInterests': 'true',
              'Take': '$_pageSize',
              'Skip': '${items.length}',
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw http.ClientException('Register: ${response.statusCode}');
      }
      final json =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      total = (json['totalResults'] as num?)?.toInt() ?? 0;
      final page = (json['items'] as List).cast<Map<String, dynamic>>();
      if (page.isEmpty) break;
      items.addAll(page);
    } while (items.length < total);
    return MoneyRegister.fromApi(items);
  }
}
