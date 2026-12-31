import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:open_parliament/services/bill_text_service.dart';
import 'package:open_parliament/views/bill_amendments_view.dart';

void main() {
  testWidgets('amendment search keyboard closes on a drag or a tap',
      (tester) async {
    final service = BillTextService(
      client: MockClient((_) async => http.Response(
            jsonEncode({
              'items': [
                {
                  'amendmentId': 1,
                  'decision': 'NoDecision',
                  'summaryText': ['Leave out clause 1'],
                },
              ],
              'totalResults': 1,
            }),
            200,
          )),
    );
    await tester.pumpWidget(MaterialApp(
      home: BillAmendmentsView(
        billTitle: 'A Bill',
        billId: 1,
        stageId: 2,
        service: service,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tapAt(tester.getBottomLeft(find.byType(Scaffold)) +
        const Offset(20, -20));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
  });
}
