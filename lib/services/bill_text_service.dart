import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/amendment.dart';
import '../utils/bill_text.dart';

/// A bill's text and the amendments tabled to one of its stages.
class BillTextService {
  final http.Client _client;

  BillTextService({http.Client? client}) : _client = client ?? http.Client();

  static const _bills = 'https://bills-api.parliament.uk/api/v1/Bills';
  static const _pageSize = 40;

  Future<http.Response> _get(Uri uri) async {
    final response = await _client.get(uri, headers: {
      'User-Agent': 'open-parliament/1.0',
    }).timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', uri);
    }
    return response;
  }

  Future<Map<String, dynamic>> _json(String url) async =>
      jsonDecode(utf8.decode((await _get(Uri.parse(url))).bodyBytes))
          as Map<String, dynamic>;

  static List<Amendment> _amendments(Map<String, dynamic> body) => [
        for (final item in (body['items'] as List? ?? const [])
            .whereType<Map<String, dynamic>>())
          Amendment.fromJson(item),
      ];

  Future<int> countAmendments(int billId, int stageId) async {
    final body = await _json('$_bills/$billId/Stages/$stageId/Amendments?Take=1');
    return (body['totalResults'] as num?)?.toInt() ?? 0;
  }

  /// Every amendment at the stage, in the order of the paper. These carry
  /// only the first two lines of text; see [fetchAmendment].
  Future<List<Amendment>> fetchAmendments(int billId, int stageId) async {
    final url = '$_bills/$billId/Stages/$stageId/Amendments?Take=$_pageSize';
    final first = await _json(url);
    final all = _amendments(first);
    final total = (first['totalResults'] as num?)?.toInt() ?? all.length;
    while (all.length < total) {
      final more = _amendments(await _json('$url&Skip=${all.length}'));
      if (more.isEmpty) break;
      all.addAll(more);
    }
    return all;
  }

  /// The full record, with every line and the explanatory statement.
  Future<Amendment> fetchAmendment(
    int billId,
    int stageId,
    int amendmentId,
  ) async =>
      Amendment.fromJson(await _json(
          '$_bills/$billId/Stages/$stageId/Amendments/$amendmentId'));

  /// The bill's printed lines; empty when the document can't be read that way.
  Future<List<BillLine>> fetchBillText(Uri html) async {
    final response = await _get(html);
    // Several megabytes, so parsed off the UI thread.
    return compute(
      parseBillHtml,
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
  }

  void dispose() => _client.close();
}
