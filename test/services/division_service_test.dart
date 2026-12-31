import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:open_parliament/services/division_service.dart';

void main() {
  test('finds a division by its number that day and reads who voted', () async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('search')) {
        return http.Response(
          '[{"DivisionId":2526,"Number":164,"Date":"2026-12-09T18:58:00"}]',
          200,
        );
      }
      expect(request.url.path, '/data/division/2526.json');
      return http.Response(
        '{"DivisionId":2526,"Title":"A Bill","Date":"2026-12-09T18:58:00",'
        '"AyeCount":1,"NoCount":0,"Ayes":[{"MemberId":7,"Party":"Labour",'
        '"PartyColour":"d50000"}],"Noes":[]}',
        200,
      );
    });

    final division = await fetchDivision(
      lords: false,
      date: '2026-12-09',
      number: 164,
      client: client,
    );
    expect(
      division!.url.toString(),
      'https://votes.parliament.uk/votes/commons/division/2526',
    );
    expect(division.ayeCount, 1);
    expect(division.ayes.single.memberId, 7);
    expect(
      await fetchDivision(
        lords: false,
        date: '2026-12-09',
        number: 1,
        client: client,
      ),
      isNull,
    );
  });

  test('reads a Lords division', () {
    final division = Division.fromJson({
      'divisionId': 3765,
      'title': 'Restoration and Renewal',
      'date': '2026-12-10T00:00:00',
      'authoritativeContentCount': 196,
      'authoritativeNotContentCount': 115,
      'contents': [
        {'memberId': 57, 'party': 'Conservative', 'partyColour': '0063ba'},
      ],
      'notContents': [],
    }, lords: true);
    expect(division.ayeCount, 196);
    expect(division.noCount, 115);
    expect(division.ayes.single.party, 'Conservative');
    expect(division.url.path, '/votes/lords/division/3765');
  });

  test('a server error is not mistaken for a missing vote', () {
    expect(
      fetchDivision(
        lords: false,
        date: '2026-12-09',
        number: 1,
        client: MockClient((_) async => http.Response('', 500)),
      ),
      throwsA(isA<http.ClientException>()),
    );
  });
}
