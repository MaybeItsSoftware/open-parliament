import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:open_parliament/widgets/common/motion.dart';
import 'package:open_parliament/widgets/common/underline_tabs.dart';

/// How see-through the nearest fade around [finder] is.
double _opacity(WidgetTester tester, Finder finder) =>
    tester
        .widget<FadeTransition>(
          find.ancestor(of: finder, matching: find.byType(FadeTransition)).first,
        )
        .opacity
        .value;

Widget _app(Widget body, {bool still = false}) => MaterialApp(
  home: Builder(
    builder:
        (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: Scaffold(body: body),
        ),
  ),
);

Widget _list(Object key) => SettleScope(
  key: ValueKey(key),
  child: ListView.builder(
    itemCount: 100,
    itemBuilder:
        (context, i) => SettleIn(
          index: i,
          child: SizedBox(height: 60, child: Text('row $i')),
        ),
  ),
);

bool _settling(WidgetTester tester, String row) {
  final fades = find.descendant(
    of: find.ancestor(of: find.text(row), matching: find.byType(SettleIn)),
    matching: find.byType(FadeTransition),
  );
  return fades.evaluate().isNotEmpty &&
      tester.widget<FadeTransition>(fades.first).opacity.value < 1;
}

void main() {
  testWidgets('a list settles once: not on rebuild, not on scroll', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_list('day')));
    expect(_settling(tester, 'row 1'), isTrue);
    await tester.pumpAndSettle();
    expect(_settling(tester, 'row 1'), isFalse);

    await tester.pumpWidget(_app(_list('day')));
    expect(_settling(tester, 'row 1'), isFalse);

    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pump();
    expect(_settling(tester, 'row 55'), isFalse);
    await tester.drag(find.byType(ListView), const Offset(0, 3000));
    await tester.pump();
    expect(_settling(tester, 'row 1'), isFalse);
  });

  testWidgets('nothing settles when motion is reduced', (tester) async {
    await tester.pumpWidget(_app(_list('day'), still: true));
    expect(_settling(tester, 'row 1'), isFalse);
  });

  testWidgets('a tab switch animates and keeps each tab alive', (tester) async {
    Widget tabs(int index, {bool still = false}) => _app(
      TabTransition(
        index: index,
        child: IndexedStack(
          index: index,
          children: const [TextField(), Text('second')],
        ),
      ),
      still: still,
    );

    await tester.pumpWidget(tabs(0));
    await tester.enterText(find.byType(TextField), 'kept');
    await tester.pumpWidget(tabs(1));
    expect(_opacity(tester, find.text('second')), lessThan(1));
    await tester.pumpAndSettle();
    expect(_opacity(tester, find.text('second')), 1);
    await tester.pumpWidget(tabs(0));
    await tester.pumpAndSettle();
    expect(find.text('kept'), findsOneWidget);

    await tester.pumpWidget(tabs(1, still: true));
    expect(_opacity(tester, find.text('second')), 1);
  });

  testWidgets('the underline slides to the chosen tab', (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder:
              (context, setState) => UnderlineTabs(
                labels: const ['One', 'Two'],
                selected: selected,
                onSelected: (i) => setState(() => selected = i),
              ),
        ),
      ),
    );
    final line = find.descendant(
      of: find.byType(AnimatedAlign),
      matching: find.byType(ColoredBox),
    );
    final start = tester.getTopLeft(line).dx;

    await tester.tap(find.text('Two'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final midway = tester.getTopLeft(line).dx;
    await tester.pumpAndSettle();
    final end = tester.getTopLeft(line).dx;

    expect(midway, greaterThan(start));
    expect(midway, lessThan(end));
  });
}
