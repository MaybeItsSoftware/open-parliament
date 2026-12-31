import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:open_parliament/services/api_services.dart';

// ─── Minimal HTTP client stub ─────────────────────────────────────────────

/// A simple stub HTTP client that returns a fixed response for every request.
class _StubHttpClient extends http.BaseClient {
  final List<http.Response> responses;
  int _callIndex = 0;

  _StubHttpClient(this.responses);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = responses[_callIndex.clamp(0, responses.length - 1)];
    _callIndex++;
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
    );
  }
}

/// Stub that records the URLs it was asked for, returning a fixed body.
class _CapturingHttpClient extends http.BaseClient {
  final String body;
  final List<Uri> requests = [];

  _CapturingHttpClient(this.body);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request.url);
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      headers: {'content-type': 'text/html'},
    );
  }
}

/// Stub that fails every request the way an offline device does (DNS lookup
/// failure surfaces as a [http.ClientException]).
class _OfflineHttpClient extends http.BaseClient {
  int calls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    throw http.ClientException(
      "SocketException: Failed host lookup: '${request.url.host}'",
      request.url,
    );
  }
}

http.Response _jsonResponse(Object body, {int statusCode = 200}) {
  return http.Response(
    jsonEncode(body),
    statusCode,
    headers: {'content-type': 'application/json'},
  );
}

// ─── MembersApiService tests ──────────────────────────────────────────────

void main() {
  group('MembersApiService', () {
    test('fetchAllMembers returns all pages', () async {
      final stub = _StubHttpClient([
        // Page 1: 2 members, totalResults = 3
        _jsonResponse({
          'totalResults': 3,
          'items': [
            {
              'value': {
                'id': 1,
                'nameDisplayAs': 'Alice',
                'thumbnailUrl': null,
                'latestParty': {'name': 'Labour', 'abbreviation': 'Lab'},
              },
            },
            {
              'value': {
                'id': 2,
                'nameDisplayAs': 'Bob',
                'thumbnailUrl': null,
                'latestParty': {
                  'name': 'Conservative',
                  'abbreviation': 'Con',
                },
              },
            },
          ],
        }),
        // Page 2: 1 member (exhausts pagination)
        _jsonResponse({
          'totalResults': 3,
          'items': [
            {
              'value': {
                'id': 3,
                'nameDisplayAs': 'Charlie',
                'thumbnailUrl': null,
                'latestParty': {'name': 'SNP', 'abbreviation': 'SNP'},
              },
            },
          ],
        }),
        // Sentinel empty page (should not be reached)
        _jsonResponse({'totalResults': 3, 'items': []}),
      ]);

      final service = MembersApiService(client: stub);
      final members = await service.fetchAllMembers();

      expect(members, hasLength(3));
      expect(
          members.map((m) => m.name), containsAll(['Alice', 'Bob', 'Charlie']));
    });

    test('fetchAllMembers returns empty list on HTTP error', () async {
      final stub = _StubHttpClient([http.Response('Error', 500)]);
      final service = MembersApiService(client: stub);
      final members = await service.fetchAllMembers();
      expect(members, isEmpty);
    });

    test('fetchAllMembers returns empty list when offline', () async {
      final stub = _OfflineHttpClient();
      final service = MembersApiService(client: stub);
      final members = await service.fetchAllMembers();
      expect(members, isEmpty);
      expect(stub.calls, greaterThan(0));
    });

    test('fetchAllMembers skips malformed items', () async {
      final stub = _StubHttpClient([
        _jsonResponse({
          'totalResults': 2,
          'items': [
            {
              'value': {
                'id': 1,
                'nameDisplayAs': 'Valid MP',
                'latestParty': {'name': 'Labour', 'abbreviation': 'Lab'},
              },
            },
            {'value': null}, // malformed – should be skipped
          ],
        }),
        _jsonResponse({'totalResults': 2, 'items': []}),
      ]);

      final service = MembersApiService(client: stub);
      final members = await service.fetchAllMembers();
      expect(members, hasLength(1));
      expect(members.first.name, 'Valid MP');
    });
  });

  // ─── Constituency election results ───────────────────────────────────────

  group('MembersApiService constituency results', () {
    test('fetchConstituencyId returns the id of the matching constituency',
        () async {
      final stub = _StubHttpClient([
        _jsonResponse({
          'items': [
            {
              'value': {'id': 4120, 'name': 'Islington North'},
            },
            {
              'value': {'id': 4121, 'name': 'Islington South and Finsbury'},
            },
          ],
        }),
      ]);
      final service = MembersApiService(client: stub);
      final id = await service.fetchConstituencyId('Islington North');
      expect(id, 4120);
    });

    test('fetchConstituencyId matches ignoring case/punctuation, else first',
        () async {
      final stub = _StubHttpClient([
        _jsonResponse({
          'items': [
            {
              'value': {'id': 99, 'name': 'Some Other Seat'},
            },
            {
              'value': {'id': 7, 'name': 'Ashton-under-Lyne'},
            },
          ],
        }),
      ]);
      final service = MembersApiService(client: stub);
      final id = await service.fetchConstituencyId('ashton under lyne');
      expect(id, 7);
    });

    test('fetchConstituencyId returns null when no items', () async {
      final stub = _StubHttpClient([
        _jsonResponse({'items': []}),
      ]);
      final service = MembersApiService(client: stub);
      expect(await service.fetchConstituencyId('Nowhere'), isNull);
    });

    test('fetchLatestElectionResult parses the result and candidates',
        () async {
      final stub = _StubHttpClient([
        _jsonResponse({
          'value': {
            'electionTitle': '2024 General Election',
            'electionDate': '2024-07-04T00:00:00',
            'result': 'Lab Hold',
            'majority': 7247,
            'turnout': 49006,
            'electorate': 72852,
            'candidates': [
              {
                'name': 'A Winner',
                'party': {'name': 'Labour', 'abbreviation': 'Lab'},
                'votes': 24120,
                'voteShare': 49.2,
                'rankOrder': 1,
              },
            ],
          },
        }),
      ]);
      final service = MembersApiService(client: stub);
      final result = await service.fetchLatestElectionResult(4120);
      expect(result, isNotNull);
      expect(result!.electionTitle, '2024 General Election');
      expect(result.majority, 7247);
      expect(result.candidates.single.name, 'A Winner');
    });

    test('fetchLatestElectionResult returns null on HTTP error', () async {
      final stub = _StubHttpClient([http.Response('nope', 404)]);
      final service = MembersApiService(client: stub);
      expect(await service.fetchLatestElectionResult(4120), isNull);
    });
  });

  // ─── CouncilControlApiService year plumbing ──────────────────────────────

  group('CouncilControlApiService', () {
    const htmlCurrent = '''
      <table>
        <tr><th>Type</th><th>Council</th><th>Control</th><th>Lab</th><th>Total</th></tr>
        <tr><td>District</td><td>Adur</td><td>LAB</td><td>17</td><td>29</td></tr>
      </table>
    ''';

    const html16 = '''
      <table>
        <tr><td>Adur</td><td>29</td><td>
          <div class="stacked-bar-graph">
            <span class="pop con" style="width: 50%"><span class="poptext">17</span></span>
          </div>
        </td></tr>
      </table>
    ''';

    const html73 = '''
      <table>
        <tr><td>Adur</td><td>Con</td><td>29</td><td>
          <div class="stacked-bar-graph">
            <span class="pop con" style="width: 50%"><span class="poptext">20</span></span>
          </div>
        </td></tr>
      </table>
    ''';

    test('fetchCouncils without a year requests the current table and parses', () async {
      final client = _CapturingHttpClient(htmlCurrent);
      final service = CouncilControlApiService(client: client);
      final councils = await service.fetchCouncils();
      expect(client.requests.single.path, '/councils.php');
      expect(client.requests.single.queryParameters['y'], '0');
      expect(councils.single.name, 'Adur');
      expect(councils.single.control, 'LAB');
    });

    test('fetchCouncils with year >= 2016 requests historyYear16 and parses', () async {
      final client = _CapturingHttpClient(html16);
      final service = CouncilControlApiService(client: client);
      final councils = await service.fetchCouncils(year: 2018);
      expect(client.requests.single.path, '/historyYear16.php');
      expect(client.requests.single.queryParameters['y'], '2018');
      expect(councils.single.name, 'Adur');
      expect(councils.single.control, 'CON');
    });

    test('fetchCouncils with year < 2016 requests historyYear73 and parses', () async {
      final client = _CapturingHttpClient(html73);
      final service = CouncilControlApiService(client: client);
      final councils = await service.fetchCouncils(year: 2015);
      expect(client.requests.single.path, '/historyYear73.php');
      expect(client.requests.single.queryParameters['y'], '2015');
      expect(councils.single.name, 'Adur');
      expect(councils.single.control, 'Con');
    });
  });

  // ─── HansardApiService tests ─────────────────────────────────────────────

  group('HansardApiService', () {
    test('fetchMemberContributions queries Spoken.json and returns total',
        () async {
      final client = _CapturingHttpClient(jsonEncode({
        'TotalResultCount': 1543,
        'Results': [
          {'ItemId': 51057832, 'DebateSection': 'Engagements'},
        ],
      }));
      final page = await HansardApiService(client: client)
          .fetchMemberContributions(172, skip: 40, take: 20);

      expect(page.total, 1543);
      expect(page.items.single['ItemId'], 51057832);
      final uri = client.requests.single;
      expect(uri.path, '/search/contributions/Spoken.json');
      expect(uri.queryParameters, containsPair('queryParameters.memberId', '172'));
      expect(uri.queryParameters, containsPair('queryParameters.skip', '40'));
      expect(uri.queryParameters, containsPair('queryParameters.take', '20'));
    });

    test('fetchMemberContributions yields an empty page on HTTP error',
        () async {
      final page = await HansardApiService(
        client: _StubHttpClient([_jsonResponse({}, statusCode: 404)]),
      ).fetchMemberContributions(172);
      expect(page.items, isEmpty);
      expect(page.total, 0);
    });

    test('parseDebateSearch maps results and drops incomplete rows', () {
      final body = jsonEncode({
        'Results': [
          {
            'DebateSection': 'Lords Chamber',
            'SittingDate': '2026-03-03T00:00:00',
            'House': 'Lords',
            'Title': 'Assisted Dying Legislation',
            'DebateSectionExtId': '354BAB2D',
          },
          {'Title': 'No id', 'SittingDate': '2026-03-03T00:00:00'},
        ],
        'TotalResultCount': 2,
      });

      final results = HansardApiService.parseDebateSearch(body);

      expect(results, hasLength(1));
      expect(results.single['debateId'], '354BAB2D');
      expect(results.single['date'], '2026-03-03');
      expect(results.single['house'], 'Lords');
      expect(results.single['section'], 'Lords Chamber');
    });

    test('fetchSittingDebates builds debates from overview endpoints',
        () async {
      final stub = _StubHttpClient([
        // /overview/sectionsforday.json
        _jsonResponse(['Debate']),
        // /overview/sectiontrees.json
        _jsonResponse([
          {
            'Title': 'Commons Chamber',
            'SectionTreeItems': [
              {
                'ParentId': null,
                'ExternalId': 'abc',
                'Title': 'Commons Chamber',
              },
            ],
          },
        ]),
        // Lords sections
        _jsonResponse([]),
      ]);

      final service = HansardApiService(client: stub);
      final debates = await service.fetchSittingDebates('2024-11-04');

      expect(debates, hasLength(1));
      expect(debates[0].id, 'abc');
      expect(debates[0].title, 'Commons Chamber');
      expect(debates[0].house, 'Commons');
    });

    test(
        'fetchSittingDebates renames a PMQs-shaped Oral Answers to Questions '
        'root using its single "Prime Minister" department child', () async {
      final stub = _StubHttpClient([
        _jsonResponse(['Debate']),
        _jsonResponse([
          {
            'Title': 'Commons Chamber',
            'SectionTreeItems': [
              {'Id': 1, 'ParentId': null, 'Title': 'Commons Chamber'},
              {
                'Id': 2,
                'ParentId': 1,
                'ExternalId': 'oaq-pmqs',
                'Title': 'Oral Answers to Questions',
              },
              {'Id': 3, 'ParentId': 2, 'Title': 'Prime Minister'},
              {'Id': 4, 'ParentId': 3, 'Title': 'Engagements'},
            ],
          },
        ]),
        _jsonResponse([]),
      ]);

      final service = HansardApiService(client: stub);
      final debates = await service.fetchSittingDebates('2026-07-15');

      expect(debates, hasLength(1));
      expect(debates[0].id, 'oaq-pmqs');
      expect(debates[0].title, "Prime Minister's Questions");
    });

    test(
        'fetchSittingDebates renames a generic Oral Answers to Questions root '
        'using its single department child', () async {
      final stub = _StubHttpClient([
        _jsonResponse(['Debate']),
        _jsonResponse([
          {
            'Title': 'Commons Chamber',
            'SectionTreeItems': [
              {'Id': 1, 'ParentId': null, 'Title': 'Commons Chamber'},
              {
                'Id': 2,
                'ParentId': 1,
                'ExternalId': 'oaq-scotland',
                'Title': 'Oral Answers to Questions',
              },
              {'Id': 3, 'ParentId': 2, 'Title': 'Scotland'},
              {'Id': 4, 'ParentId': 3, 'Title': 'Pride in Place'},
              {'Id': 5, 'ParentId': 3, 'Title': 'Defence Skills: Fife'},
            ],
          },
        ]),
        _jsonResponse([]),
      ]);

      final service = HansardApiService(client: stub);
      final debates = await service.fetchSittingDebates('2026-07-15');

      expect(debates, hasLength(1));
      expect(debates[0].id, 'oaq-scotland');
      expect(debates[0].title, 'Departmental Questions: Scotland');
    });

    test(
        'fetchSittingDebates leaves an Oral Answers to Questions root '
        'untouched when it has more than one department child', () async {
      final stub = _StubHttpClient([
        _jsonResponse(['Debate']),
        _jsonResponse([
          {
            'Title': 'Commons Chamber',
            'SectionTreeItems': [
              {'Id': 1, 'ParentId': null, 'Title': 'Commons Chamber'},
              {
                'Id': 2,
                'ParentId': 1,
                'ExternalId': 'oaq-ambiguous',
                'Title': 'Oral Answers to Questions',
              },
              {'Id': 3, 'ParentId': 2, 'Title': 'Health'},
              {'Id': 4, 'ParentId': 2, 'Title': 'Social Care'},
            ],
          },
        ]),
        _jsonResponse([]),
      ]);

      final service = HansardApiService(client: stub);
      final debates = await service.fetchSittingDebates('2026-07-15');

      expect(debates, hasLength(1));
      expect(debates[0].title, 'Oral Answers to Questions');
    });

    test('fetchSittingDebates lists PMQs separately from the department '
        'answering before it', () async {
      final stub = _StubHttpClient([
        _jsonResponse(['Debate']),
        _jsonResponse([
          {
            'Title': 'Commons Chamber',
            'SectionTreeItems': [
              {'Id': 1, 'ParentId': null, 'Title': 'Commons Chamber'},
              {
                'Id': 2,
                'ParentId': 1,
                'ExternalId': 'oaq',
                'Title': 'Oral Answers to Questions',
              },
              {'Id': 3, 'ParentId': 2, 'Title': 'Wales', 'ExternalId': 'wales'},
              {
                'Id': 4,
                'ParentId': 2,
                'Title': 'Prime Minister',
                'ExternalId': 'pm',
              },
            ],
          },
        ]),
        _jsonResponse([]),
      ]);

      final service = HansardApiService(client: stub);
      final debates = await service.fetchSittingDebates('2026-07-15');

      expect(
        [for (final d in debates) (d.id, d.title)],
        [
          ('wales', 'Departmental Questions: Wales'),
          ('pm', "Prime Minister's Questions"),
        ],
      );
      expect(debates[1].orderIndex, greaterThan(debates[0].orderIndex));
    });

    test('fetchSittingDebates returns empty list on 404', () async {
      final stub = _StubHttpClient([http.Response('', 404)]);
      final service = HansardApiService(client: stub);
      final debates = await service.fetchSittingDebates('2024-11-04');
      expect(debates, isEmpty);
    });

    test('fetchSittingDebates throws HansardApiException on non-404 error',
        () async {
      final stub = _StubHttpClient([http.Response('', 500)]);
      final service = HansardApiService(client: stub);

      await expectLater(
        service.fetchSittingDebates('2024-11-04'),
        throwsA(isA<HansardApiException>()),
      );
    });

    test('fetchDebateSpeeches parses nested ChildDebates Items', () async {
      final stub = _StubHttpClient([
        _jsonResponse({
          'Overview': {'ExtId': 'root', 'Title': 'Commons Chamber'},
          'Items': [],
          'ChildDebates': [
            {
              'Overview': {'ExtId': 'abc', 'Title': 'PMQs'},
              'Items': [
                {
                  'ItemId': 'item-1',
                  'MemberId': 172,
                  'MemberName': 'Adam Smith',
                  'AttributedTo': 'Adam Smith (Labour)',
                  'Value': '<p>I thank the Minister.</p>',
                  'Timecode': '10:00:00',
                },
              ],
              'ChildDebates': [],
            },
          ],
        }),
      ]);

      final service = HansardApiService(client: stub);
      final speeches = await service.fetchDebateSpeeches('abc', 'PMQs');

      expect(speeches, hasLength(1));
      expect(speeches[0].id, 'item-1');
      expect(speeches[0].debateId, 'abc');
      expect(speeches[0].debateTitle, 'PMQs');
      // Every speech records the root debate the fetch was made for, even
      // when its own debateId is a nested child node.
      expect(speeches[0].rootDebateId, 'abc');
      expect(speeches[0].memberId, 172);
      expect(speeches[0].memberName, 'Adam Smith');
      expect(speeches[0].speechText, isNot(contains('<p>')));
      expect(speeches[0].speechText, contains('I thank the Minister.'));
    });

    test('fetchDebateSpeeches offsets order indexes by startOrderIndex',
        () async {
      final stub = _StubHttpClient([
        _jsonResponse({
          'Overview': {'ExtId': 'abc', 'Title': 'PMQs'},
          'Items': [
            {'ItemId': 'item-1', 'AttributedTo': 'A', 'Value': 'First.'},
            {'ItemId': 'item-2', 'AttributedTo': 'B', 'Value': 'Second.'},
          ],
          'ChildDebates': [],
        }),
      ]);

      final service = HansardApiService(client: stub);
      final speeches = await service.fetchDebateSpeeches(
        'abc',
        'PMQs',
        startOrderIndex: 100,
      );

      expect(speeches.map((s) => s.orderIndex), [100, 101]);
    });

    test('fetchDebateSpeeches returns empty list on 404', () async {
      final stub = _StubHttpClient([http.Response('', 404)]);
      final service = HansardApiService(client: stub);
      final speeches = await service.fetchDebateSpeeches('abc', 'PMQs');
      expect(speeches, isEmpty);
    });

    test('fetchDebateSpeeches throws HansardApiException on HTTP error',
        () async {
      final stub = _StubHttpClient([http.Response('', 500)]);
      final service = HansardApiService(client: stub);

      await expectLater(
        service.fetchDebateSpeeches('abc', 'PMQs'),
        throwsA(isA<HansardApiException>()),
      );
    });

    test('fetchSittingCalendar parses ItemDate list into dates', () async {
      final stub = _StubHttpClient([
        _jsonResponse([
          {
            'House': 'Commons',
            'ItemDate': '2024-11-04T00:00:00',
            'Metadata': null,
          },
          {
            'House': 'Commons',
            'ItemDate': '2024-11-05T00:00:00',
            'Metadata': null,
          },
        ]),
      ]);
      final service = HansardApiService(client: stub);

      final dates = await service.fetchSittingCalendar(2024, 11, 'Commons');

      expect(dates, [DateTime(2024, 11, 4), DateTime(2024, 11, 5)]);
    });

    test('fetchSittingCalendar returns empty list on 404', () async {
      final stub = _StubHttpClient([http.Response('', 404)]);
      final service = HansardApiService(client: stub);
      final dates = await service.fetchSittingCalendar(2024, 11, 'Commons');
      expect(dates, isEmpty);
    });

    test('fetchSittingCalendar throws HansardApiException on non-404 error',
        () async {
      final stub = _StubHttpClient([http.Response('', 500)]);
      final service = HansardApiService(client: stub);

      await expectLater(
        service.fetchSittingCalendar(2024, 11, 'Commons'),
        throwsA(isA<HansardApiException>()),
      );
    });
  });

  // ─── WhatsOnApiService tests ────────────────────────────────────────────

  group('WhatsOnApiService', () {
    test('fetchNonSittingPeriods parses events into recess periods', () async {
      final stub = _StubHttpClient([
        _jsonResponse([
          {
            'Description': 'Christmas recess',
            'StartDate': '2024-12-20T00:00:00',
            'EndDate': '2025-01-06T00:00:00',
            'House': 'Commons',
          },
          {
            // No description or house — falls back to "Recess" and the
            // queried house.
            'StartDate': '2024-12-01T00:00:00',
          },
          {
            // Unparsable start date — skipped.
            'Description': 'Broken',
            'StartDate': 'not-a-date',
          },
        ]),
      ]);
      final service = WhatsOnApiService(client: stub);

      final periods = await service.fetchNonSittingPeriods(
        startDate: '2024-12-01',
        endDate: '2024-12-31',
        house: 'Commons',
      );

      expect(periods, hasLength(2));
      expect(periods[0].description, 'Christmas recess');
      expect(periods[0].startDate, DateTime(2024, 12, 20));
      expect(periods[0].endDate, DateTime(2025, 1, 6));
      expect(periods[0].house, 'Commons');
      expect(periods[1].description, 'Recess');
      expect(periods[1].startDate, DateTime(2024, 12, 1));
      expect(periods[1].endDate, DateTime(2024, 12, 1));
      expect(periods[1].house, 'Commons');
    });

    test('fetchNonSittingPeriods sends the date range and house', () async {
      final capturing = _CapturingHttpClient('[]');
      final service = WhatsOnApiService(client: capturing);

      await service.fetchNonSittingPeriods(
        startDate: '2024-12-01',
        endDate: '2024-12-31',
        house: 'Lords',
      );

      final uri = capturing.requests.single;
      expect(uri.host, 'whatson-api.parliament.uk');
      expect(uri.path, '/calendar/events/nonsitting.json');
      expect(uri.queryParameters['startDate'], '2024-12-01');
      expect(uri.queryParameters['endDate'], '2024-12-31');
      expect(uri.queryParameters['house'], 'Lords');
    });

    test('fetchNonSittingPeriods returns empty list on HTTP error', () async {
      final stub = _StubHttpClient([http.Response('', 500)]);
      final service = WhatsOnApiService(client: stub);

      final periods = await service.fetchNonSittingPeriods(
        startDate: '2024-12-01',
        endDate: '2024-12-31',
        house: 'Commons',
      );

      expect(periods, isEmpty);
    });

    test('fetchNonSittingPeriods returns empty list on malformed body',
        () async {
      final stub = _StubHttpClient([http.Response('not json', 200)]);
      final service = WhatsOnApiService(client: stub);

      final periods = await service.fetchNonSittingPeriods(
        startDate: '2024-12-01',
        endDate: '2024-12-31',
        house: 'Commons',
      );

      expect(periods, isEmpty);
    });
  });

  group('BillsApiService transient retry resilience', () {
    test('retries on ClientException connection closed before full header was received and succeeds', () async {
      final stub = _ExceptionThrowingClient([
        http.ClientException('Connection closed before full header was received', Uri.parse('https://bills-api.parliament.uk/api/v1/Bills')),
        _jsonResponse({
          'items': [
            {'billId': 101, 'shortTitle': 'Resilience Act 2026', 'isAct': true}
          ]
        }),
      ]);
      final service = BillsApiService(client: stub);
      final bills = await service.fetchBillsTimeline();

      expect(bills, hasLength(1));
      expect(bills.first['shortTitle'], 'Resilience Act 2026');
    });

    test('retries on transient 503 error and succeeds on second attempt', () async {
      final stub = _StubHttpClient([
        http.Response('Service Unavailable', 503),
        _jsonResponse({
          'items': [
            {'billId': 102, 'shortTitle': 'Retry Act 2026', 'isAct': true}
          ]
        }),
      ]);
      final service = BillsApiService(client: stub);
      final bills = await service.fetchBillsTimeline();

      expect(bills, hasLength(1));
      expect(bills.first['shortTitle'], 'Retry Act 2026');
    });

    test('fetchBillPublications parses publication list from API payload', () async {
      final stub = _StubHttpClient([
        _jsonResponse({
          'publications': [
            {
              'id': 5001,
              'house': 'Commons',
              'title': 'Bill 012 2023-24 (as introduced)',
              'publicationType': {'id': 5, 'name': 'Bill'},
              'displayDate': '2024-02-23T00:00:00',
              'links': [
                {
                  'id': 1,
                  'title': 'Web HTML',
                  'url': 'https://example.com/bill.html',
                  'contentType': 'text/html'
                }
              ],
              'files': [
                {
                  'id': 10,
                  'filename': 'bill.pdf',
                  'contentType': 'application/pdf',
                  'contentLength': 12345
                }
              ]
            }
          ]
        })
      ]);
      final service = BillsApiService(client: stub);
      final pubs = await service.fetchBillPublications(123);

      expect(pubs, hasLength(1));
      expect(pubs.first['id'], 5001);
      expect(pubs.first['title'], 'Bill 012 2023-24 (as introduced)');
    });
  });
}

class _ExceptionThrowingClient extends http.BaseClient {
  final List<Object> responsesOrExceptions;
  int _index = 0;

  _ExceptionThrowingClient(this.responsesOrExceptions);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final item = responsesOrExceptions[_index.clamp(0, responsesOrExceptions.length - 1)];
    _index++;
    if (item is Exception) {
      throw item;
    }
    final resp = item as http.Response;
    return http.StreamedResponse(
      Stream.value(resp.bodyBytes),
      resp.statusCode,
      headers: resp.headers,
    );
  }
}
