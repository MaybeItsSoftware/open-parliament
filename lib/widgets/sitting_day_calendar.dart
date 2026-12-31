import 'dart:async';

import 'package:flutter/material.dart';
import 'package:table_calendar/table_calendar.dart';

import '../models/recess_period.dart';
import '../viewmodels/date_selector_viewmodel.dart';

/// A month-view calendar, shown as a modal bottom sheet, in which only days
/// that actually have debates (sitting days) are selectable. Non-sitting days
/// and future days are greyed out and cannot be tapped; days falling inside a
/// named recess (e.g. summer recess, Christmas adjournment) are drawn as one
/// continuous tinted band spanning the recess's dates (capped per calendar
/// row, since a band can't visually continue across a row break). Recess
/// highlighting never applies to days after today, even when the API has
/// already published a future or still-ongoing recess.
///
/// Tapping a recess day doesn't select it — instead the whole recess range is
/// highlighted and a banner animates in at the top of the tray (above the
/// grid) naming the recess and its dates. Tapping any other non-recess day
/// (or paging months) animates the banner back out.
///
/// Tapping an enabled day pops the sheet, returning that [DateTime]. Dismissing
/// the sheet returns `null`. The set of enabled days for the visible month is
/// loaded lazily via [DateSelectorViewModel.sittingDaysInMonth] (recess
/// periods via [DateSelectorViewModel.recessDaysInMonth]); a spinner covers
/// the first load of each month (cached months render instantly).
class SittingDayCalendar extends StatefulWidget {
  final DateSelectorViewModel viewModel;

  /// The month to open on (any day within it; only the year/month are used).
  final DateTime initialMonth;

  /// The currently selected day, highlighted in the grid (may be `null`).
  final DateTime? selectedDay;

  /// The latest selectable/visible day — today. Paging and selection never go
  /// beyond this.
  final DateTime lastDay;

  /// Where "Latest sitting" goes. When null it is looked up in the calendar.
  final DateTime? latestSittingDay;

  const SittingDayCalendar({
    super.key,
    this.latestSittingDay,
    required this.viewModel,
    required this.initialMonth,
    required this.selectedDay,
    required this.lastDay,
  });

  static const List<String> _monthAbbreviations = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// Formats a recess range compactly: `21–25 Jul 2024` within one month,
  /// `21 Jul – 1 Sep 2024` within one year, else `20 Dec 2024 – 6 Jan 2025`.
  @visibleForTesting
  static String formatRecessRange(DateTime start, DateTime end) {
    final startMonth = _monthAbbreviations[start.month - 1];
    final endMonth = _monthAbbreviations[end.month - 1];
    if (start.year == end.year && start.month == end.month) {
      if (start.day == end.day) return '${start.day} $startMonth ${start.year}';
      return '${start.day}–${end.day} $startMonth ${start.year}';
    }
    if (start.year == end.year) {
      return '${start.day} $startMonth – ${end.day} $endMonth ${start.year}';
    }
    return '${start.day} $startMonth ${start.year} – '
        '${end.day} $endMonth ${end.year}';
  }

  @override
  State<SittingDayCalendar> createState() => _SittingDayCalendarState();
}

class _SittingDayCalendarState extends State<SittingDayCalendar>
    with SingleTickerProviderStateMixin {
  static final DateTime _firstDay = DateTime(2000, 1, 1);

  late DateTime _focusedMonth;
  Set<DateTime> _enabledDays = <DateTime>{};
  Map<DateTime, RecessPeriod> _recessDays = <DateTime, RecessPeriod>{};

  /// The recess the user tapped, if any: its full range is highlighted and a
  /// banner names it. Cleared by tapping a non-recess day or paging months.
  RecessPeriod? _activeRecess;

  /// Sticky copy of the last non-null [_activeRecess], so the banner keeps
  /// showing its name/range while it animates closed (mirrors
  /// `_playerEverOpened` in `transcript_view.dart`).
  RecessPeriod? _lastShownRecess;

  /// Drives the recess banner sliding in/out at the top of the tray.
  late final AnimationController _bannerController;

  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _focusedMonth = DateTime(
      widget.initialMonth.year,
      widget.initialMonth.month,
    );
    _bannerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    unawaited(_loadMonth(_focusedMonth));
  }

  @override
  void dispose() {
    _bannerController.dispose();
    super.dispose();
  }

  /// Sets (or clears) the active recess and animates the banner accordingly.
  void _setActiveRecess(RecessPeriod? recess) {
    setState(() {
      _activeRecess = recess;
      if (recess != null) _lastShownRecess = recess;
    });
    if (recess != null) {
      _bannerController.forward();
    } else {
      _bannerController.reverse();
    }
  }

  Future<void> _loadMonth(DateTime month) async {
    setState(() => _loading = true);
    // Kick both loads off together; each failure degrades independently
    // (no sitting days / no recess labels) rather than blanking the sheet.
    final daysFuture = widget.viewModel.sittingDaysInMonth(month);
    final recessFuture = widget.viewModel.recessDaysInMonth(month);
    Set<DateTime> days;
    Map<DateTime, RecessPeriod> recessDays;
    try {
      days = await daysFuture;
    } catch (_) {
      days = <DateTime>{};
    }
    try {
      recessDays = await recessFuture;
    } catch (_) {
      recessDays = <DateTime, RecessPeriod>{};
    }
    if (!mounted) return;
    setState(() {
      _enabledDays = days;
      _recessDays = recessDays;
      _loading = false;
    });
  }

  /// How far "Latest sitting" looks back; the longest recess is under this.
  static const int _latestLookbackMonths = 6;

  Future<void> _openLatestSitting() async {
    var latest = widget.latestSittingDay;
    for (var back = 0; latest == null && back < _latestLookbackMonths; back++) {
      final month = DateTime(widget.lastDay.year, widget.lastDay.month - back);
      try {
        final days = await widget.viewModel.sittingDaysInMonth(month);
        for (final day in days) {
          if (latest == null || day.isAfter(latest)) latest = day;
        }
      } catch (_) {
        break;
      }
    }
    if (!mounted) return;
    if (latest == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Couldn’t find the latest sitting.')),
      );
    }
    Navigator.of(context).pop(latest);
  }

  /// Keeps the focused day within the `firstDay`..`lastDay` range that
  /// TableCalendar asserts. When the focused month is the current month, the
  /// 1st is fine; we only need to guard the upper bound.
  DateTime _clampedFocusedDay() {
    final candidate = _focusedMonth;
    if (candidate.isAfter(widget.lastDay)) return widget.lastDay;
    if (candidate.isBefore(_firstDay)) return _firstDay;
    return candidate;
  }

  /// The recess covering [day], or `null` when it isn't in a recess.
  RecessPeriod? _recessPeriodFor(DateTime day) =>
      _recessDays[DateTime(day.year, day.month, day.day)];

  /// The recess period to render [day] as part of, if any: the period
  /// covering it per [_recessDays], falling back to [activeRecess] when it
  /// covers [day] but [day] falls in an adjacent month not present in
  /// [_recessDays] (only the focused month is loaded).
  RecessPeriod? _displayPeriodFor(DateTime day, RecessPeriod? activeRecess) {
    final period = _recessPeriodFor(day);
    if (period != null) return period;
    if (activeRecess != null &&
        activeRecess.contains(day) &&
        !day.isAfter(widget.lastDay)) {
      return activeRecess;
    }
    return null;
  }

  /// Mirrors `enabledDayPredicate` below (negated): whether [day] renders
  /// through `disabledBuilder` at all. A day can sit in [_recessDays] (one
  /// house recorded it as non-sitting) yet still be an enabled sitting day
  /// for the house actually being browsed, or the selected day — both take
  /// priority over `disabledBuilder` in TableCalendar's cell rendering, so a
  /// band must not treat such a day as something it visually connects to.
  bool _isDisabledDay(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    if (d.isAfter(widget.lastDay)) return true;
    return !_enabledDays.any((e) => isSameDay(e, d));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Sitting days get a solid, clearly-visible pill so they read as the only
    // tappable cells; non-sitting days are faded hard to recede into the grid.
    final sittingTextStyle = TextStyle(
      color: scheme.onSecondaryContainer,
      fontWeight: FontWeight.w600,
    );
    final sittingDecoration = BoxDecoration(
      color: scheme.secondaryContainer,
      shape: BoxShape.circle,
    );
    final disabledColor = scheme.onSurface.withValues(alpha: 0.28);
    // Recess days stay non-tappable but are grouped by a soft tertiary tint
    // so a holiday reads as one block rather than scattered "missing" days.
    // Tapping one raises the whole range to the full-strength active style.
    final recessFill = scheme.tertiaryContainer.withValues(alpha: 0.4);
    final recessTextColor = scheme.onTertiaryContainer.withValues(alpha: 0.55);
    final activeRecessFill = scheme.tertiaryContainer;
    final activeRecessTextStyle = TextStyle(
      color: scheme.onTertiaryContainer,
      fontWeight: FontWeight.w600,
    );
    final activeRecess = _activeRecess;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Stack(
          children: [
            SingleChildScrollView(
              child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_lastShownRecess != null)
                  SizeTransition(
                    sizeFactor: CurvedAnimation(
                      parent: _bannerController,
                      curve: Curves.easeOutCubic,
                      reverseCurve: Curves.easeInCubic,
                    ),
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: 1,
                      child: _buildRecessBanner(_lastShownRecess!, scheme, context),
                    ),
                  ),
                TableCalendar<void>(
                  firstDay: _firstDay,
                  lastDay: widget.lastDay,
                  focusedDay: _clampedFocusedDay(),
                  currentDay: widget.lastDay,
                  calendarFormat: CalendarFormat.month,
                  startingDayOfWeek: StartingDayOfWeek.monday,
                  availableGestures: AvailableGestures.horizontalSwipe,
                  headerStyle: const HeaderStyle(
                    formatButtonVisible: false,
                    titleCentered: true,
                    leftChevronIcon: Icon(
                      Icons.chevron_left,
                      semanticLabel: 'Previous month',
                    ),
                    rightChevronIcon: Icon(
                      Icons.chevron_right,
                      semanticLabel: 'Next month',
                    ),
                  ),
                  calendarStyle: CalendarStyle(
                    // Sitting days: solid pill, full-strength label.
                    defaultTextStyle: sittingTextStyle,
                    defaultDecoration: sittingDecoration,
                    weekendTextStyle: sittingTextStyle,
                    weekendDecoration: sittingDecoration,
                    selectedTextStyle: TextStyle(
                      color: scheme.onPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                    selectedDecoration: BoxDecoration(
                      color: scheme.primary,
                      shape: BoxShape.circle,
                    ),
                    todayTextStyle: sittingTextStyle,
                    todayDecoration: sittingDecoration,
                    // Non-sitting days: strongly faded, no fill.
                    disabledTextStyle: TextStyle(color: disabledColor),
                    outsideTextStyle: TextStyle(
                        color: scheme.onSurface.withValues(alpha: 0.18)),
                  ),
                  calendarBuilders: CalendarBuilders(
                    // Recess days are always disabled (no sittings), so this
                    // only needs to restyle the disabled cell; returning null
                    // falls back to the default disabled rendering. Adjacent
                    // recess days are drawn as one continuous band rather
                    // than separate pills — rounded caps appear only at the
                    // period's true start/end, or where a week row breaks
                    // the band (TableCalendar lays out one week per row, so
                    // a band can't visually continue across rows).
                    disabledBuilder: (context, day, focusedDay) {
                      final period = _displayPeriodFor(day, activeRecess);
                      if (period == null) return null;
                      final isActive = identical(period, activeRecess);

                      final isRowStart = day.weekday == DateTime.monday;
                      final isRowEnd = day.weekday == DateTime.sunday;
                      final prevDay = day.subtract(const Duration(days: 1));
                      final nextDay = day.add(const Duration(days: 1));
                      final connectsBefore = !isRowStart &&
                          _isDisabledDay(prevDay) &&
                          identical(
                            _displayPeriodFor(prevDay, activeRecess),
                            period,
                          );
                      final connectsAfter = !isRowEnd &&
                          _isDisabledDay(nextDay) &&
                          identical(
                            _displayPeriodFor(nextDay, activeRecess),
                            period,
                          );

                      const cap = Radius.circular(18);
                      const flat = Radius.zero;
                      return Container(
                        margin: EdgeInsets.fromLTRB(
                          connectsBefore ? 0 : 4,
                          6,
                          connectsAfter ? 0 : 4,
                          6,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isActive ? activeRecessFill : recessFill,
                          borderRadius: BorderRadius.only(
                            topLeft: connectsBefore ? flat : cap,
                            bottomLeft: connectsBefore ? flat : cap,
                            topRight: connectsAfter ? flat : cap,
                            bottomRight: connectsAfter ? flat : cap,
                          ),
                        ),
                        child: Text(
                          '${day.day}',
                          style: isActive
                              ? activeRecessTextStyle
                              : TextStyle(color: recessTextColor),
                        ),
                      );
                    },
                  ),
                  selectedDayPredicate: (day) =>
                      widget.selectedDay != null &&
                      isSameDay(day, widget.selectedDay),
                  enabledDayPredicate: (day) {
                    final d = DateTime(day.year, day.month, day.day);
                    if (d.isAfter(widget.lastDay)) return false;
                    return _enabledDays.any((e) => isSameDay(e, d));
                  },
                  onDaySelected: (selectedDay, _) {
                    Navigator.of(context).pop(
                      DateTime(
                        selectedDay.year,
                        selectedDay.month,
                        selectedDay.day,
                      ),
                    );
                  },
                  onDisabledDayTapped: (day) {
                    // Tapping a recess day highlights its range and names it;
                    // tapping any other disabled day clears the highlight.
                    _setActiveRecess(_recessPeriodFor(day));
                  },
                  onPageChanged: (focusedDay) {
                    _focusedMonth = DateTime(focusedDay.year, focusedDay.month);
                    _setActiveRecess(null);
                    unawaited(_loadMonth(_focusedMonth));
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      onPressed: () => unawaited(_openLatestSitting()),
                      child: const Text('Latest sitting'),
                    ),
                  ),
                ),
              ],
              ),
            ),
            if (_loading)
              const Positioned.fill(
                child: ColoredBox(
                  color: Color(0x11000000),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The banner shown at the top of the tray naming [recess] and its date
  /// range. Rendered from [_lastShownRecess] rather than [_activeRecess] so
  /// its content persists through the close animation.
  Widget _buildRecessBanner(
    RecessPeriod recess,
    ColorScheme scheme,
    BuildContext context,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              recess.description,
              style: TextStyle(
                color: scheme.onTertiaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              'Parliament was not sitting, '
              '${SittingDayCalendar.formatRecessRange(recess.startDate, recess.endDate)}',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onTertiaryContainer),
            ),
          ],
        ),
      ),
    );
  }
}
