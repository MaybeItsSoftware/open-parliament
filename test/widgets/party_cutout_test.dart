import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/widgets/common/cutout_index.dart';
import 'package:open_parliament/widgets/common/party_cutout.dart';
import 'package:open_parliament/widgets/person_avatar.dart';

class _FixtureBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    if (!key.startsWith('assets/cutouts/')) return rootBundle.load(key);
    final name = key.split('/').last;
    final file = name == 'index.json' ? name : '1.webp';
    final bytes = File('test/fixtures/cutouts/$file').readAsBytesSync();
    return ByteData.sublistView(bytes);
  }
}

void main() {
  final source = File('test/fixtures/cutouts/index.json').readAsStringSync();

  test('parses portraits, variants and credits', () {
    final index = CutoutIndex.parse(source);
    final member = index.members[1]!;
    expect(index.portraitCredit, 'Test portraits');
    expect(member.image().asset, 'assets/cutouts/1.webp');
    expect(member.image(3).asset, 'assets/cutouts/variants/1_0.webp');
    expect(member.image(3).credit, 'Test credit');
  });

  test('frame includes the outline above and beside, not below', () {
    final frame = CutoutIndex.parse(source).members[1]!.image().frame;
    expect(frame, const Rect.fromLTRB(-2, -3, 42, 50));
  });

  test('the shipped index parses', () {
    CutoutIndex.parse(File('assets/cutouts/index.json').readAsStringSync());
  });

  Future<void> pump(WidgetTester tester, int memberId,
      {double? fallbackSize}) async {
    final bundle = _FixtureBundle();
    await tester.pumpWidget(
      MaterialApp(
        home: DefaultAssetBundle(
          bundle: bundle,
          child: Center(
            child: SizedBox(
              width: 88,
              height: 106,
              child: PartyCutout(
                memberId: memberId,
                colour: Colors.red,
                name: 'Ann Example',
                fallbackSize: fallbackSize,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('paints the outline behind the photo', (tester) async {
    await pump(tester, 1);
    final painter =
        tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((paint) => paint.painter)
            .whereType<CutoutOutlinePainter>()
            .single;
    expect(painter.colour, Colors.red);
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(PersonAvatar), findsNothing);
  });

  testWidgets('caps the round fallback when asked', (tester) async {
    await pump(tester, 2, fallbackSize: 32);
    expect(tester.widget<PersonAvatar>(find.byType(PersonAvatar)).size, 32);
  });

  testWidgets('falls back to a round portrait', (tester) async {
    await pump(tester, 2);
    expect(find.byType(PersonAvatar), findsOneWidget);
    expect(find.text('AE'), findsOneWidget);
  });
}
