import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:open_parliament/models/speech.dart';
import 'package:open_parliament/widgets/common/party_cutout.dart';
import 'package:open_parliament/widgets/person_avatar.dart';
import 'package:open_parliament/widgets/speech_block.dart';

Future<void> _pump(WidgetTester tester, String attributedTo, String text) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SpeechBlock(
            speech: Speech(
              id: 's',
              debateId: 'd',
              debateTitle: 'Debate',
              memberName: '',
              attributedTo: attributedTo,
              speechText: text,
              orderIndex: 0,
            ),
            member: null,
          ),
        ),
      ),
    );

void main() {
  for (final (who, text) in [
    ('Hon. Members', 'No, no, we will not have it.'),
    ('The Deputy Chairman', 'The question is that the clause stand part.'),
    ('Mr Speaker', 'Order. The House will hear the Minister.'),
  ]) {
    testWidgets('$who gets no portrait circle', (tester) async {
      await _pump(tester, who, text);

      expect(find.byType(CircleAvatar), findsNothing);
      expect(find.byType(PersonAvatar), findsNothing);
      expect(find.byType(PartyCutout), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
