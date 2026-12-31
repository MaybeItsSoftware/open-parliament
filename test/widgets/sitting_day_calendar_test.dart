import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/recess_period.dart';
import 'package:open_parliament/services/parliamentary_data_service.dart';
import 'package:open_parliament/viewmodels/date_selector_viewmodel.dart';
import 'package:open_parliament/widgets/sitting_day_calendar.dart';
import 'package:table_calendar/table_calendar.dart';

/// A service stand-in: the calendar only ever calls `sittingDaysInMonth` on the
/// view-model (overridden below), so the service is never touched.
class _NoopService implements ParliamentaryDataService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} not stubbed');
}

/// A view-model whose `sittingDaysInMonth` / `recessDaysInMonth` return fixed
/// values, so the widget renders deterministically without any network or
/// async walk.
class _StubViewModel extends DateSelectorViewModel {
  final Set<DateTime> days;
  final Map<DateTime, RecessPeriod> recessDays;

  _StubViewModel(this.days, {this.recessDays = const {}})
      : super(_NoopService());

  @override
  Future<Set<DateTime>> sittingDaysInMonth(DateTime month) async => days;

  @override
  Future<Map<DateTime, RecessPeriod>> recessDaysInMonth(
    DateTime month,
  ) async =>
      recessDays;
}

/// A `recessDaysInMonth`-shaped map covering every day of [period] that
/// falls inside [month], mirroring what the real view-model produces.
Map<DateTime, RecessPeriod> _recessDaysFor(DateTime month, RecessPeriod period) {
  final lastDayOfMonth = DateTime(month.year, month.month + 1, 0).day;
  return {
    for (var d = 1; d <= lastDayOfMonth; d++)
      if (period.contains(DateTime(month.year, month.month, d)))
        DateTime(month.year, month.month, d): period,
  };
}

void main() {
  Future<DateTime?> openCalendar(
    WidgetTester tester,
    _StubViewModel vm,
  ) async {
    DateTime? result;
    var captured = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showModalBottomSheet<DateTime>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => SittingDayCalendar(
                    viewModel: vm,
                    initialMonth: DateTime(2024, 11),
                    selectedDay: DateTime(2024, 11, 4),
                    lastDay: DateTime(2025, 1, 1),
                  ),
                );
                captured = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return captured ? result : null;
  }

  testWidgets('renders the initial month after loading', (tester) async {
    final vm = _StubViewModel({DateTime(2024, 11, 4), DateTime(2024, 11, 5)});
    await openCalendar(tester, vm);

    expect(find.byType(TableCalendar<void>), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('November 2024'), findsOneWidget);
  });

  testWidgets('tapping an enabled sitting day returns it', (tester) async {
    final vm = _StubViewModel({DateTime(2024, 11, 4), DateTime(2024, 11, 5)});
    DateTime? result;
    var captured = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showModalBottomSheet<DateTime>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => SittingDayCalendar(
                    viewModel: vm,
                    initialMonth: DateTime(2024, 11),
                    selectedDay: DateTime(2024, 11, 4),
                    lastDay: DateTime(2025, 1, 1),
                  ),
                );
                captured = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('5'));
    await tester.pumpAndSettle();

    expect(captured, isTrue);
    expect(result, DateTime(2024, 11, 5));
  });

  testWidgets('sitting and non-sitting days are visibly distinct',
      (tester) async {
    // Only the 6th sits; the 4th (selected) and others do not.
    final vm = _StubViewModel({DateTime(2024, 11, 6)});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SittingDayCalendar(
            viewModel: vm,
            initialMonth: DateTime(2024, 11),
            selectedDay: null,
            lastDay: DateTime(2025, 1, 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final sitting = tester.widget<Text>(find.text('6')); // enabled
    final nonSitting = tester.widget<Text>(find.text('7')); // disabled

    // Sitting day is full-weight; non-sitting is faded well below full opacity.
    expect(sitting.style?.fontWeight, FontWeight.w600);
    expect(sitting.style?.color, isNot(nonSitting.style?.color));
    expect(nonSitting.style?.color?.a, lessThan(0.5));
    expect(sitting.style?.color?.a, 1.0);
  });

  testWidgets('tapping a non-sitting day does nothing', (tester) async {
    final vm = _StubViewModel({DateTime(2024, 11, 4)});
    DateTime? result;
    var captured = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showModalBottomSheet<DateTime>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => SittingDayCalendar(
                    viewModel: vm,
                    initialMonth: DateTime(2024, 11),
                    selectedDay: DateTime(2024, 11, 4),
                    lastDay: DateTime(2025, 1, 1),
                  ),
                );
                captured = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // The 6th is not a sitting day, so the sheet stays open.
    await tester.tap(find.text('6'));
    await tester.pumpAndSettle();

    expect(captured, isFalse);
    expect(result, isNull);
    expect(find.byType(TableCalendar<void>), findsOneWidget);
  });

  testWidgets('recess days are marked distinctly and not named until tapped',
      (tester) async {
    // The 4th sits; the 11th–15th are a recess; the 7th is plain non-sitting.
    final recess = RecessPeriod(
      description: 'November recess',
      startDate: DateTime(2024, 11, 11),
      endDate: DateTime(2024, 11, 15),
    );
    final vm = _StubViewModel(
      {DateTime(2024, 11, 4)},
      recessDays: _recessDaysFor(DateTime(2024, 11), recess),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SittingDayCalendar(
            viewModel: vm,
            initialMonth: DateTime(2024, 11),
            selectedDay: null,
            lastDay: DateTime(2025, 1, 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // No standing legend — the name only surfaces in the banner on tap.
    expect(find.text('November recess'), findsNothing);

    // A recess day is styled unlike both a sitting day and a plain
    // non-sitting day.
    final sitting = tester.widget<Text>(find.text('4'));
    final nonSitting = tester.widget<Text>(find.text('7'));
    final recessDay = tester.widget<Text>(find.text('12'));
    expect(recessDay.style?.color, isNot(sitting.style?.color));
    expect(recessDay.style?.color, isNot(nonSitting.style?.color));
  });

  testWidgets('adjacent recess days render as one connected band',
      (tester) async {
    // The 11th–15th are a recess; the 4th sits and the 7th is plain
    // non-sitting, so both sides of the band have a clear boundary.
    final recess = RecessPeriod(
      description: 'November recess',
      startDate: DateTime(2024, 11, 11),
      endDate: DateTime(2024, 11, 15),
    );
    final vm = _StubViewModel(
      {DateTime(2024, 11, 4)},
      recessDays: _recessDaysFor(DateTime(2024, 11), recess),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SittingDayCalendar(
            viewModel: vm,
            initialMonth: DateTime(2024, 11),
            selectedDay: null,
            lastDay: DateTime(2025, 1, 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Container cellOf(String day) => tester.widget<Container>(
          find.ancestor(
            of: find.text(day),
            matching: find.byType(Container),
          ),
        );

    final start = cellOf('11').decoration as BoxDecoration; // period start
    final middle = cellOf('13').decoration as BoxDecoration; // mid-band
    final end = cellOf('15').decoration as BoxDecoration; // period end

    // The band starts rounded on the left, is flat through the middle
    // (cells abut with no gap), and rounds again at the end.
    final startRadius = (start.borderRadius as BorderRadius);
    expect(startRadius.topLeft, isNot(Radius.zero));
    expect(startRadius.topRight, Radius.zero);

    final middleRadius = (middle.borderRadius as BorderRadius);
    expect(middleRadius.topLeft, Radius.zero);
    expect(middleRadius.topRight, Radius.zero);

    final endRadius = (end.borderRadius as BorderRadius);
    expect(endRadius.topLeft, Radius.zero);
    expect(endRadius.topRight, isNot(Radius.zero));
  });

  testWidgets(
      'a recess day that is also an enabled sitting day does not give its '
      'disabled neighbour a false connecting edge', (tester) async {
    // One house recorded the 17th as recess while the other sat, so it's
    // both a sitting day (enabled, rendered as a green pill via a builder
    // other than disabledBuilder) and present in recessDaysInMonth. The
    // 18th is genuinely in recess and disabled. The 18th must still render
    // with a rounded left edge, since its "neighbour" isn't actually drawn
    // as a band cell.
    final recess = RecessPeriod(
      description: 'November recess',
      startDate: DateTime(2024, 11, 17),
      endDate: DateTime(2024, 11, 20),
    );
    final recessDays = _recessDaysFor(DateTime(2024, 11), recess);
    final vm = _StubViewModel(
      {DateTime(2024, 11, 4), DateTime(2024, 11, 17)},
      recessDays: recessDays,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SittingDayCalendar(
            viewModel: vm,
            initialMonth: DateTime(2024, 11),
            selectedDay: null,
            lastDay: DateTime(2025, 1, 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The 17th renders as an enabled sitting day, not through disabledBuilder.
    final seventeenth = tester.widget<Text>(find.text('17'));
    expect(seventeenth.style?.fontWeight, FontWeight.w600);

    final eighteenth = tester.widget<Container>(
      find.ancestor(
        of: find.text('18'),
        matching: find.byType(Container),
      ),
    );
    final radius =
        (eighteenth.decoration as BoxDecoration).borderRadius as BorderRadius;
    expect(radius.topLeft, isNot(Radius.zero));
    expect(radius.bottomLeft, isNot(Radius.zero));
  });

  testWidgets(
      'recess highlighting never applies to days after lastDay',
      (tester) async {
    // "Today" is the 14th. The 11th-20th are a recess, but a capped
    // recessDaysInMonth (as the real view-model produces) only maps the
    // 11th-14th to it — the 15th-20th are future and unmapped.
    final recess = RecessPeriod(
      description: 'November recess',
      startDate: DateTime(2024, 11, 11),
      endDate: DateTime(2024, 11, 20),
    );
    final recessDays = <DateTime, RecessPeriod>{
      for (var d = 11; d <= 14; d++) DateTime(2024, 11, d): recess,
    };
    final vm = _StubViewModel({DateTime(2024, 11, 4)}, recessDays: recessDays);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SittingDayCalendar(
            viewModel: vm,
            initialMonth: DateTime(2024, 11),
            selectedDay: null,
            lastDay: DateTime(2024, 11, 14),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The 18th (future, unmapped) reads exactly like a plain non-sitting day.
    final plainNonSitting = tester.widget<Text>(find.text('7')).style?.color;
    expect(
      tester.widget<Text>(find.text('18')).style?.color,
      plainNonSitting,
    );

    // Tapping the 12th (past, mapped) activates the recess — but the active
    // tint must not bleed onto the 18th, even though it's within the same
    // recess's raw date range.
    await tester.tap(find.text('12'));
    await tester.pumpAndSettle();
    expect(find.text('November recess'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('18')).style?.color,
      plainNonSitting,
    );

    // Tapping the 18th itself (disabled, future, unmapped) does not surface
    // the banner — it collapses back out just like tapping any other plain
    // non-recess day would.
    await tester.tap(find.text('18'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SizeTransition>(find.byType(SizeTransition))
          .sizeFactor
          .value,
      0,
    );
  });

  testWidgets(
      'tapping a recess day highlights the range and names it in a banner',
      (tester) async {
    final recess = RecessPeriod(
      description: 'November recess',
      startDate: DateTime(2024, 11, 11),
      endDate: DateTime(2024, 11, 15),
    );
    final vm = _StubViewModel(
      {DateTime(2024, 11, 4)},
      recessDays: _recessDaysFor(DateTime(2024, 11), recess),
    );
    DateTime? result;
    var captured = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showModalBottomSheet<DateTime>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => SittingDayCalendar(
                    viewModel: vm,
                    initialMonth: DateTime(2024, 11),
                    selectedDay: DateTime(2024, 11, 4),
                    lastDay: DateTime(2025, 1, 1),
                  ),
                );
                captured = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final idleColor = tester.widget<Text>(find.text('12')).style?.color;

    await tester.tap(find.text('12'));
    await tester.pumpAndSettle();

    // The sheet stays open — a recess day is never "selected" as a date.
    expect(captured, isFalse);
    expect(result, isNull);
    expect(find.byType(TableCalendar<void>), findsOneWidget);

    // The banner names the recess and its full range.
    expect(find.text('November recess'), findsOneWidget);
    expect(
      find.text('Parliament was not sitting, 11–15 Nov 2024'),
      findsOneWidget,
    );

    // Every day of the range is emphasised, not just the tapped one.
    final tapped = tester.widget<Text>(find.text('12'));
    final sibling = tester.widget<Text>(find.text('14'));
    expect(tapped.style?.color, isNot(idleColor));
    expect(sibling.style?.color, tapped.style?.color);

    // Tapping a plain non-sitting day clears the highlight and animates the
    // banner closed. Its content stays mounted (collapsed to zero height)
    // rather than disappearing outright, so it can animate open again.
    await tester.tap(find.text('7'));
    await tester.pumpAndSettle();
    expect(find.text('November recess'), findsOneWidget);
    expect(
      find.text('Parliament was not sitting, 11–15 Nov 2024'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<SizeTransition>(find.byType(SizeTransition))
          .sizeFactor
          .value,
      0,
    );
    expect(tester.widget<Text>(find.text('12')).style?.color, idleColor);
  });

  testWidgets('the selected day is green and "Latest sitting" returns the '
      'newest sitting day', (tester) async {
    final vm = _StubViewModel({DateTime(2024, 11, 4), DateTime(2024, 11, 27)});
    DateTime? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showModalBottomSheet<DateTime>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => SittingDayCalendar(
                    viewModel: vm,
                    initialMonth: DateTime(2024, 11),
                    selectedDay: DateTime(2024, 11, 4),
                    lastDay: DateTime(2024, 11, 29),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final scheme = Theme.of(
      tester.element(find.byType(SittingDayCalendar)),
    ).colorScheme;
    expect(tester.widget<Text>(find.text('4')).style?.color, scheme.onPrimary);
    expect(find.bySemanticsLabel('Previous month'), findsOneWidget);
    expect(find.bySemanticsLabel('Next month'), findsOneWidget);

    await tester.tap(find.text('Latest sitting'));
    await tester.pumpAndSettle();

    expect(result, DateTime(2024, 11, 27));
  });

  test('formatRecessRange formats within-month, within-year and cross-year',
      () {
    expect(
      SittingDayCalendar.formatRecessRange(
        DateTime(2024, 11, 11),
        DateTime(2024, 11, 15),
      ),
      '11–15 Nov 2024',
    );
    expect(
      SittingDayCalendar.formatRecessRange(
        DateTime(2024, 7, 30),
        DateTime(2024, 9, 2),
      ),
      '30 Jul – 2 Sep 2024',
    );
    expect(
      SittingDayCalendar.formatRecessRange(
        DateTime(2024, 12, 20),
        DateTime(2025, 1, 6),
      ),
      '20 Dec 2024 – 6 Jan 2025',
    );
    expect(
      SittingDayCalendar.formatRecessRange(
        DateTime(2024, 5, 6),
        DateTime(2024, 5, 6),
      ),
      '6 May 2024',
    );
  });
}
