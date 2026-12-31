import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/theme/app_theme.dart';
import 'package:open_parliament/widgets/common/plain_row.dart';
import 'package:open_parliament/widgets/common/underline_tabs.dart';

void main() {
  testWidgets('four tabs fit a narrow screen with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var picked = -1;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Column(
              children: [
                UnderlineTabs(
                  labels: const ['All', 'Commons', 'Lords', 'Committees'],
                  selected: 0,
                  onSelected: (i) => picked = i,
                ),
                const PlainRow(
                  title: 'Business before Questions',
                  detail: 'Commons',
                  leading: RowTime('09:30'),
                  leadingAtTop: true,
                  trailing: Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('Committees')).right, lessThan(320));
    await tester.tap(find.text('Committees'));
    expect(picked, 3);
  });
}
