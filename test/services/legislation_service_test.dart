import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/services/legislation_service.dart';

void main() {
  test('reads Acts from the legislation.gov.uk feed', () {
    final feed = LegislationService.parseActFeed('''
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:ukm="m">
  <link rel="next" href="x"/>
  <entry><title>Armed Forces Act 2026</title><ukm:Year Value="2026"/>
    <ukm:Number Value="31"/><ukm:CreationDate Date="2026-12-14"/>
    <summary>An Act to continue the Armed Forces Act 2006.</summary></entry>
</feed>''');
    expect(feed.hasMore, isTrue);
    expect(feed.acts.single.shortName, 'Armed Forces Act');
    expect(feed.acts.single.url.path, '/ukpga/2026/31');
  });

  test('takes headings and the commencement section from the Act', () {
    final text = LegislationService.parseActXml('''
<Legislation><Primary><Body>
  <Pblock DocumentURI="http://x/a"><Title>Armed forces covenant</Title></Pblock>
  <Pblock DocumentURI="http://x/b"><Title>Reserve forces</Title></Pblock>
  <Pblock DocumentURI="http://x/c"><Title>General provisions</Title>
    <P1group><Title>Commencement</Title><P1><Pnumber>9</Pnumber><P1para>
      <P2><Pnumber>1</Pnumber><P2para><Text>This Act comes into force on the day on which it is passed.</Text></P2para></P2>
    </P1para></P1></P1group></Pblock>
</Body></Primary></Legislation>''');
    expect(text.headings.map((h) => h.title), [
      'Armed forces covenant',
      'Reserve forces',
    ]);
    expect(text.headings.first.url.toString(), 'https://x/a');
    expect(text.commencement, [
      'This Act comes into force on the day on which it is passed.',
    ]);
  });
}
