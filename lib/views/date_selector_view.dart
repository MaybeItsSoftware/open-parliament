import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:provider/provider.dart';

import '../services/parliamentary_data_service.dart';
import '../utils/party_colors.dart';
import '../viewmodels/date_selector_viewmodel.dart';
import '../widgets/common/cutout_index.dart';
import '../widgets/common/motion.dart';
import '../widgets/common/party_cutout.dart';
import '../widgets/common/plain_row.dart';
import '../widgets/common/section_heading.dart';
import '../widgets/common/underline_tabs.dart';
import '../widgets/person_avatar.dart';
import '../widgets/sitting_day_calendar.dart';
import 'transcript_view.dart';

enum _ChamberFilter { all, commons, lords, committees, papers }

/// The chamber tab a [DebateFeedItem.house] value belongs under.
_ChamberFilter _chamberCategoryForHouse(String house) {
  final h = house.toLowerCase();
  if (h.contains('lords') || h.contains('grand committee')) {
    return _ChamberFilter.lords;
  }
  if (h.contains('committee')) return _ChamberFilter.committees;
  return _ChamberFilter.commons; // Commons, Westminster Hall default.
}

/// The redesigned landing screen for the app's main page.
class DateSelectorView extends StatefulWidget {
  const DateSelectorView({super.key});

  @override
  State<DateSelectorView> createState() => _DateSelectorViewState();
}

class _DateSelectorViewState extends State<DateSelectorView> {
  late DateSelectorViewModel _vm;

  /// True until [_initializeLandingDay] resolves. While `true`, the
  /// view-model's focused day is still its raw `DateTime.now()` default and
  /// hasn't been vetted for content, so the debates feed shows a loading
  /// state instead of "today" (which would otherwise flash a false "no
  /// debates" card whenever today turns out to have none).
  bool _resolvingLandingDay = true;

  /// Which chamber's debates to show in the feed below.
  _ChamberFilter _chamberFilter = _ChamberFilter.all;

  /// The feed load for [_feedDay], kept across rebuilds so toggling the
  /// chamber filter (or any view-model notification) doesn't re-assemble the
  /// day and flash a spinner.
  Future<DebateFeedResult>? _feedFuture;
  DateTime? _feedDay;

  /// Set while [_feedFuture] holds the result of a pull-to-refresh, so the
  /// previous result stays on screen instead of a spinner for that frame.
  bool _feedIsRefresh = false;

  /// True while reading down the day, so the date bar is out of the way.
  bool _barCollapsed = false;

  /// The day the screen opened on.
  DateTime? _landingDay;

  /// Says why the landing day isn't today, when Parliament isn't sitting.
  String? _notSittingNote;

  /// Days that have shown debates, offered when another day won't load.
  final Set<DateTime> _loadedDays = {};

  /// Looked up once per failed day when nothing has loaded yet.
  Future<DateTime?>? _fallbackDay;
  DateTime? _fallbackFor;

  Future<DebateFeedResult> _feedFor(
    DateSelectorViewModel vm,
    DateTime day, {
    required bool isToday,
  }) {
    if (_feedFuture == null || _feedDay != day) {
      _feedDay = day;
      _feedIsRefresh = false;
      _feedFuture = _loadFeed(vm, day, isToday: isToday);
    }
    return _feedFuture!;
  }

  /// Resolves with the saved copy when there is one, then swaps in the
  /// re-checked feed if the data service fetched anything new — so a day
  /// that's still publishing opens instantly instead of waiting on Hansard.
  Future<DebateFeedResult> _loadFeed(
    DateSelectorViewModel vm,
    DateTime day, {
    required bool isToday,
  }) async {
    final cached = await vm.loadCachedDebateFeed(day);
    if (cached == null) {
      return vm.loadDebateFeedWithStatus(day, isToday: isToday);
    }
    unawaited(
      vm.loadDebateFeedWithStatus(day, isToday: isToday).then((fresh) {
        if (!mounted || _feedDay != day || fresh.loadFailed) return;
        if (fresh.items.length == cached.items.length &&
            _sameFeedStats(fresh.items, cached.items)) {
          return;
        }
        setState(() {
          _feedIsRefresh = true;
          _feedFuture = Future.value(fresh);
        });
      }),
    );
    return cached;
  }

  static bool _sameFeedStats(List<DebateFeedItem> a, List<DebateFeedItem> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i].debateId != b[i].debateId ||
          a[i].contributionCount != b[i].contributionCount) {
        return false;
      }
    }
    return true;
  }

  Future<void> _refreshFeed(DateSelectorViewModel vm, DateTime day) async {
    final now = DateTime.now();
    final isToday = day.isAtSameMomentAs(
      DateTime(now.year, now.month, now.day),
    );
    try {
      await vm.refreshDay(day);
    } catch (_) {
      if (mounted) {
        _showInfoMessage('Couldn’t reach Hansard. Showing saved copy.');
      }
    }
    final result = await vm.loadDebateFeedWithStatus(day, isToday: isToday);
    if (!mounted || _feedDay != day) return;
    setState(() {
      _feedIsRefresh = true;
      _feedFuture = Future.value(result);
    });
  }

  void _retryFeed(DateTime day) {
    _vm.forgetRecessDays();
    _fallbackFor = null;
    // If the app never got as far as loading anything, the choice of day was
    // made blind: make it again.
    final chooseAgain = _loadedDays.isEmpty && day == _landingDay;
    setState(() {
      _feedFuture = null;
      if (chooseAgain) _resolvingLandingDay = true;
    });
    if (chooseAgain) unawaited(_initializeLandingDay());
  }

  @override
  void initState() {
    super.initState();
    final service = context.read<ParliamentaryDataService>();
    _vm = DateSelectorViewModel(service);
    unawaited(_initializeLandingDay());
  }

  @override
  void dispose() {
    _vm.dispose();
    super.dispose();
  }

  Future<void> _initializeLandingDay() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    try {
      final landingDay = await _vm.resolveLandingDay(today);
      String? note;
      if (landingDay != today) {
        final recess = await _vm.recessDaysInMonth(today);
        note =
            recess.containsKey(today)
                ? 'Parliament is in recess. This is the last sitting day.'
                : 'Parliament isn’t sitting today. This is the last sitting day.';
      }
      _landingDay = landingDay;
      _notSittingNote = note;
      _vm.setFocusedDay(landingDay);
      _vm.selectDay(landingDay);
    } finally {
      if (mounted) setState(() => _resolvingLandingDay = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _vm,
      child: Consumer<DateSelectorViewModel>(
        builder: (context, vm, _) {
          final selectedDay = vm.selectedDay ?? vm.focusedDay;
          return Scaffold(
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final maxWidth =
                      constraints.maxWidth >= 1200 ? 1080.0 : 900.0;
                  return Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxWidth),
                      child: Column(
                        children: [
                          CollapsingHeader(
                            collapsed: _barCollapsed,
                            child: _buildDateBar(context, vm, selectedDay),
                          ),
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onHorizontalDragEnd: (details) {
                                final velocity = details.primaryVelocity ?? 0;
                                if (velocity.abs() > 300) _showDateBar();
                                if (velocity > 300) {
                                  unawaited(
                                    _shiftBySittingDay(vm, selectedDay, -1),
                                  );
                                } else if (velocity < -300) {
                                  unawaited(
                                    _shiftBySittingDay(vm, selectedDay, 1),
                                  );
                                }
                              },
                              child: NotificationListener<
                                UserScrollNotification
                              >(
                                onNotification: _onFeedScroll,
                                child: _buildDebatesFeed(vm, selectedDay),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  /// Room a list needs beyond the screen before hiding the date bar, which
  /// keeps a short day from flicking it in and out.
  static const double _minCollapseExtent = 160;

  bool _onFeedScroll(UserScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    if (notification.direction == ScrollDirection.reverse &&
        metrics.maxScrollExtent > _minCollapseExtent) {
      if (!_barCollapsed) setState(() => _barCollapsed = true);
    } else if (notification.direction == ScrollDirection.forward) {
      _showDateBar();
    }
    return false;
  }

  void _showDateBar() {
    if (_barCollapsed) setState(() => _barCollapsed = false);
  }

  /// The sitting-day stepper; the date itself opens the calendar.
  Widget _buildDateBar(
    BuildContext context,
    DateSelectorViewModel vm,
    DateTime selectedDay,
  ) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final canMoveForward = !selectedDay.isAtSameMomentAs(today);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            tooltip: 'Previous sitting day',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => unawaited(_shiftBySittingDay(vm, selectedDay, -1)),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _pickDate(vm, selectedDay),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.calendar_today_outlined, size: 20),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        _shortDate(selectedDay),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontSize: 17, letterSpacing: 0),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            tooltip: 'Next sitting day',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed:
                canMoveForward
                    ? () => unawaited(_shiftBySittingDay(vm, selectedDay, 1))
                    : null,
          ),
        ],
      ),
    );
  }

  /// Maps a feed item's (house, section) pair to its presentation group.
  /// `rank` fixes the order groups appear in: chamber proceedings first,
  /// then the sitting venues, then written/paper material.
  static ({String name, int rank}) _feedGroupFor(
    String house,
    String? section,
  ) {
    final s = (section ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    final h = house.toLowerCase();
    if (s == 'westhall' ||
        s.contains('westminsterhall') ||
        h.contains('westminster hall')) {
      return (name: 'Westminster Hall', rank: 1);
    }
    if (s.contains('grandcommittee') || h.contains('grand committee')) {
      return (name: 'Grand Committee', rank: 3);
    }
    if (s == 'wms' || s.contains('writtenstatement')) {
      return (
        name: h.contains('lords')
            ? 'Written Statements (Lords)'
            : 'Written Statements',
        rank: 5,
      );
    }
    if (s.contains('petition')) return (name: 'Petitions', rank: 6);
    if (s.contains('correction')) return (name: 'Corrections', rank: 7);
    if (h.contains('committee')) return (name: 'Committees', rank: 4);
    if (h.contains('lords')) return (name: 'House of Lords', rank: 2);
    return (name: 'House of Commons', rank: 0);
  }

  /// Whether a feed item is paper business (written statements, petitions,
  /// written corrections) rather than a spoken debate. Paper business has no
  /// meaningful "start time" and reads as a single reference list, so it's
  /// kept out of the chronological "All" feed and shown in its own section.
  static bool _isPaperSection(String house, String? section) {
    final s = (section ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    return s == 'wms' ||
        s.contains('writtenstatement') ||
        s.contains('petition') ||
        s.contains('correction');
  }

  Widget _buildDebatesFeed(DateSelectorViewModel vm, DateTime day) {
    if (_resolvingLandingDay) {
      // `day` is still the raw "today" default and hasn't been checked for
      // content, so don't say anything about it yet.
      return _withTabs(
        const Center(child: CircularProgressIndicator()),
        hasPapers: false,
      );
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final isToday = day.isAtSameMomentAs(today);
    return FutureBuilder<DebateFeedResult>(
      future: _feedFor(vm, day, isToday: isToday),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !(_feedIsRefresh && snapshot.hasData)) {
          return _withTabs(
            const Center(child: CircularProgressIndicator()),
            hasPapers: false,
          );
        }

        final result = snapshot.data;
        final items = result?.items ?? const <DebateFeedItem>[];
        if (items.isEmpty) {
          final Widget message;
          if (result == null || result.loadFailed) {
            message = _buildLoadFailed(vm, day, result?.failureReason);
          } else if (result.isPendingPublication) {
            message = _buildPendingPublication(vm, day);
          } else {
            message = _buildMessage(
              'No debates are available for ${_friendlyDate(day)}.\n'
              'Parliament may be in recess.',
            );
          }
          return _withTabs(
            _refreshable(vm, day, _scrollableCentered(message)),
            hasPapers: false,
          );
        }
        _loadedDays.add(day);

        final hasPapers = items.any((i) => _isPaperSection(i.house, i.section));
        final filter = _effectiveFilter(hasPapers);
        final filteredItems =
            items.where((i) {
              final paper = _isPaperSection(i.house, i.section);
              if (filter == _ChamberFilter.papers) return paper;
              return !paper &&
                  (filter == _ChamberFilter.all ||
                      _chamberCategoryForHouse(i.house) == filter);
            }).toList();

        final Widget list;
        if (filteredItems.isEmpty) {
          list = _scrollableCentered(_buildNoChamberDebates(filter));
        } else {
          final rows =
              filter == _ChamberFilter.papers
                  ? _buildPaperRows(filteredItems, day)
                  : [
                    for (final item in DateSelectorViewModel.inTimeOrder(
                      filteredItems,
                    ))
                      _buildDebate(item, day, filter),
                  ];
          list = SettleScope(
            // A new day or chamber is new content; a refresh is not.
            key: ValueKey((day, filter)),
            child: ListView.builder(
              // Each list starts at its own top.
              key: ValueKey((day, filter)),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: rows.length,
              itemBuilder:
                  (context, index) =>
                      SettleIn(index: index, child: rows[index]),
            ),
          );
        }
        return _withTabs(
          _refreshable(vm, day, list),
          hasPapers: hasPapers,
          note: day == _landingDay ? _notSittingNote : null,
        );
      },
    );
  }

  _ChamberFilter _effectiveFilter(bool hasPapers) =>
      _chamberFilter == _ChamberFilter.papers && !hasPapers
          ? _ChamberFilter.all
          : _chamberFilter;

  /// The chamber tabs, an optional note, then [body]. The Papers tab only
  /// appears on days that have any, so four tabs is the usual case.
  Widget _withTabs(Widget body, {required bool hasPapers, String? note}) {
    final filters = [
      _ChamberFilter.all,
      _ChamberFilter.commons,
      _ChamberFilter.lords,
      _ChamberFilter.committees,
      if (hasPapers) _ChamberFilter.papers,
    ];
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UnderlineTabs(
          labels: [
            for (final f in filters)
              f == _ChamberFilter.all
                  ? 'All'
                  : f == _ChamberFilter.committees
                  ? 'Committees'
                  : _chamberFilterLabel(f),
          ],
          selected: filters.indexOf(
            filters.contains(_chamberFilter)
                ? _chamberFilter
                : _ChamberFilter.all,
          ),
          onSelected:
              (i) => setState(() {
                _chamberFilter = filters[i];
                _barCollapsed = false;
              }),
        ),
        if (note != null)
          Container(
            color: scheme.surfaceContainer,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(
              note,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ),
        Expanded(child: body),
      ],
    );
  }

  Widget _refreshable(DateSelectorViewModel vm, DateTime day, Widget child) {
    return RefreshIndicator(
      onRefresh: () => _refreshFeed(vm, day),
      child: child,
    );
  }

  /// Centres [child] in a scroll view that always scrolls, so empty and
  /// error states can still be pulled to refresh.
  Widget _scrollableCentered(Widget child) {
    return LayoutBuilder(
      builder:
          (context, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(child: child),
            ),
          ),
    );
  }

  Widget _buildLoadFailed(
    DateSelectorViewModel vm,
    DateTime day,
    String? reason,
  ) {
    final theme = Theme.of(context);
    final year = day.year == DateTime.now().year ? '' : ' ${day.year}';
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off_outlined,
            size: 44,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 16),
          Text(
            'Couldn’t load ${day.day} ${_months[day.month - 1]}$year',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(fontSize: 17),
          ),
          if (reason != null) ...[
            const SizedBox(height: 8),
            Text(
              reason,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 24),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 220),
            child: FilledButton(
              onPressed: () => _retryFeed(day),
              child: const Text('Try again'),
            ),
          ),
          _buildOpenOtherDay(vm, day),
        ],
      ),
    );
  }

  /// "Open Thu 17 Dec": the newest day already shown, else the sitting day
  /// before the one that failed, if that can be found.
  Widget _buildOpenOtherDay(DateSelectorViewModel vm, DateTime failed) {
    Widget button(DateTime day) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 220),
        child: OutlinedButton(
          onPressed: () {
            vm.setFocusedDay(day);
            vm.selectDay(day);
          },
          child: Text('Open ${_shortDate(day)}'),
        ),
      ),
    );

    final loaded = _loadedDays.where((d) => d != failed).toList()..sort();
    if (loaded.isNotEmpty) return button(loaded.last);

    if (_fallbackFor != failed) {
      _fallbackFor = failed;
      _fallbackDay = vm.previousVisibleSittingDay(failed);
    }
    return FutureBuilder<DateTime?>(
      future: _fallbackDay,
      builder: (context, snapshot) {
        final day = snapshot.data;
        return day == null ? const SizedBox.shrink() : button(day);
      },
    );
  }

  /// Written statements, petitions and corrections, under their own headings.
  List<Widget> _buildPaperRows(List<DebateFeedItem> items, DateTime day) {
    final sorted = List<DebateFeedItem>.from(items)
      ..sort((a, b) => a.order.compareTo(b.order));
    final groups = <({String name, int rank}), List<DebateFeedItem>>{};
    for (final item in sorted) {
      groups
          .putIfAbsent(_feedGroupFor(item.house, item.section), () => [])
          .add(item);
    }
    final keys =
        groups.keys.toList()..sort((a, b) => a.rank.compareTo(b.rank));
    return [
      for (final key in keys) ...[
        SectionHeading(key.name),
        for (final item in groups[key]!)
          PlainRow(
            title: item.title,
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _navigateToTranscript(day, debateId: item.debateId),
          ),
      ],
    ];
  }

  /// Debates at least this long, in minutes, get a section with faces.
  static const int _sectionMinutes = 30;
  static const int _bigSectionMinutes = 180;

  Widget _buildDebate(
    DebateFeedItem item,
    DateTime day,
    _ChamberFilter filter,
  ) {
    // Name the venue only where the tab doesn't already say it.
    final venue = _feedGroupFor(item.house, item.section).name;
    final shortVenue = venue == 'House of Lords' ? 'Lords' : venue;
    final showVenue =
        venue != 'House of Commons' &&
        !(filter == _ChamberFilter.lords && venue == 'House of Lords');
    final detail = [
      if (showVenue) shortVenue,
      if (item.lengthLabel.isNotEmpty) item.lengthLabel,
    ].join(', ');
    final rawStart = item.startTimecode;
    final start =
        rawStart != null && rawStart.length >= 5
            ? rawStart.substring(0, 5)
            : '';
    void open() => _navigateToTranscript(day, debateId: item.debateId);

    final isSection =
        item.topSpeakers.isNotEmpty &&
        (item.isPmqs || item.durationMinutes >= _sectionMinutes);
    if (isSection) {
      return _DebateSection(
        item: item,
        start: start,
        meta:
            detail.isEmpty
                ? detail
                : detail[0].toUpperCase() + detail.substring(1),
        big: item.durationMinutes >= _bigSectionMinutes,
        // Changes the Prime Minister's photo from one sitting to the next.
        dayNumber:
            DateTime.utc(
              day.year,
              day.month,
              day.day,
            ).difference(DateTime.utc(2000)).inDays,
        onTap: open,
      );
    }
    return PlainRow(
      title: item.title,
      detail: detail.isEmpty ? null : detail,
      leading: RowTime(start),
      leadingAtTop: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: open,
    );
  }

  Future<void> _pickDate(DateSelectorViewModel vm, DateTime selectedDay) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder:
          (_) => SittingDayCalendar(
            viewModel: vm,
            latestSittingDay:
                _notSittingNote != null && _loadedDays.contains(_landingDay)
                    ? _landingDay
                    : null,
            initialMonth: DateTime(selectedDay.year, selectedDay.month),
            selectedDay: selectedDay,
            lastDay: today,
          ),
    );
    if (picked == null) return;

    // The calendar only enables Hansard sitting days, but a sitting day can
    // still turn out to be placeholder-only (e.g. "The House met at ... and
    // adjourned") — snap those to the nearest day with real debate content.
    // A day that fails to load stays picked, so it can say so and be retried.
    var resolved = picked;
    final feed = await vm.loadDebateFeedWithStatus(picked, isToday: false);
    if (!feed.loadFailed && feed.items.isEmpty) {
      resolved = await vm.previousVisibleSittingDay(picked) ?? picked;
    }
    if (!mounted) return;
    if (resolved != picked) {
      _showInfoMessage(
        'No debates on ${_friendlyDate(picked)}; showing '
        '${_friendlyDate(resolved)} instead.',
      );
    }

    vm.setFocusedDay(resolved);
    vm.selectDay(resolved);
  }

  Future<void> _shiftBySittingDay(
    DateSelectorViewModel vm,
    DateTime current,
    int deltaDays,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final next =
        deltaDays < 0
            ? await vm.previousVisibleSittingDay(current)
            : await vm.nextVisibleSittingDay(current);

    if (next == null) {
      if (!mounted) return;
      _showInfoMessage('No more sitting dates available in that direction.');
      return;
    }

    if (next.isAfter(today)) return;
    vm.setFocusedDay(next);
    vm.selectDay(next);
  }

  Widget _buildMessage(String message, {Widget? action}) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 16), action],
        ],
      ),
    );
  }

  Widget _buildNoChamberDebates(_ChamberFilter filter) {
    return _buildMessage(
      'No ${_chamberFilterLabel(filter)} debates for this sitting day.',
      action: OutlinedButton(
        onPressed: () => setState(() => _chamberFilter = _ChamberFilter.all),
        child: const Text('Show all chambers'),
      ),
    );
  }

  String _chamberFilterLabel(_ChamberFilter filter) {
    switch (filter) {
      case _ChamberFilter.commons:
        return 'Commons';
      case _ChamberFilter.lords:
        return 'Lords';
      case _ChamberFilter.committees:
        return 'Committee';
      case _ChamberFilter.papers:
        return 'Papers';
      case _ChamberFilter.all:
        return '';
    }
  }

  Widget _buildPendingPublication(DateSelectorViewModel vm, DateTime day) {
    return _buildMessage(
      'Today’s debates haven’t been published yet.\n'
      'Check back later, or view the previous sitting day.',
      action: OutlinedButton(
        onPressed: () => unawaited(_shiftBySittingDay(vm, day, -1)),
        child: const Text('View previous sitting day'),
      ),
    );
  }

  void _showInfoMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _navigateToTranscript(DateTime day, {String debateId = ''}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => TranscriptView(
              date: DateSelectorViewModel.formatDate(day),
              displayDate: _friendlyDate(day),
              initialDebateId: debateId.isNotEmpty ? debateId : null,
            ),
      ),
    );
  }

  static const _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  /// Returns a human-readable date string like "Monday, 1 November 2024".
  static String _friendlyDate(DateTime day) =>
      '${_weekdays[day.weekday - 1]}, ${day.day} '
      '${_months[day.month - 1]} ${day.year}';

  /// "Thu 17 Dec", with the year only when it isn't this one.
  static String _shortDate(DateTime day) {
    final year = day.year == DateTime.now().year ? '' : ' ${day.year}';
    return '${_weekdays[day.weekday - 1].substring(0, 3)} ${day.day} '
        '${_months[day.month - 1].substring(0, 3)}$year';
  }
}

/// A long debate, as its own section of the day: the time in the same column
/// as every other row, the title as a heading, then a few faces and the main
/// speaker cut out in their party colour. PMQs shows the Prime Minister.
///
/// Deliberately not a card: boxed neighbours read as one shared time slot.
class _DebateSection extends StatelessWidget {
  final DebateFeedItem item;
  final String start;
  final String meta;
  final bool big;
  final int dayNumber;
  final VoidCallback onTap;

  const _DebateSection({
    required this.item,
    required this.start,
    required this.meta,
    required this.big,
    required this.dayNumber,
    required this.onTap,
  });

  /// A round portrait is only worth drawing for someone we have a photo of.
  static bool _hasPhoto(SpeakerContribution speaker) =>
      speaker.thumbnailUrl?.isNotEmpty ?? false;

  @override
  Widget build(BuildContext context) {
    final bundle = DefaultAssetBundle.of(context);
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        child: FutureBuilder<CutoutIndex>(
          future: CutoutIndex.load(bundle),
          initialData: CutoutIndex.peek(bundle),
          builder:
              (context, snapshot) => LayoutBuilder(
                builder:
                    (context, constraints) => _body(
                      context,
                      snapshot.data,
                      constraints.maxWidth,
                    ),
              ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, CutoutIndex? index, double width) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final pm = item.isPmqs ? item.primeMinister : null;
    final main = pm ?? item.topSpeakers.first;
    final faces =
        pm == null
            ? item.topSpeakers
            : item.topSpeakers
                .where((s) => s.memberId != pm.memberId || s.name != pm.name)
                .take(2)
                .toList();
    final art = _art(index, main, pm != null, width);
    // Lines the faces up under the title.
    const indent = 16 + RowTime.minWidth + 12;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 13, 16, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RowTime(start),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title.trim(),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: big || item.isPmqs ? 21 : 17,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        letterSpacing: 0,
                      ),
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        meta,
                        style: TextStyle(fontSize: 12.5, color: muted),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(indent, 8, 8, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (pm != null) ...[
                      Text(
                        pm.name,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Text(
                        'Prime Minister',
                        style: TextStyle(fontSize: 13),
                      ),
                    ],
                    for (final speaker in faces)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(
                          children: [
                            if (_hasPhoto(speaker)) ...[
                              PersonAvatar(
                                imageUrl: speaker.thumbnailUrl,
                                name: speaker.name,
                                color: partyColor(speaker.partyToken ?? ''),
                                size: 32,
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
                                speaker.name,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (big && item.speakerCount > 0) ...[
                      const SizedBox(height: 16),
                      Text(
                        item.speakerCount == 1
                            ? '1 speaker'
                            : '${item.speakerCount} speakers',
                        style: TextStyle(fontSize: 12.5, color: muted),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (art != null) art,
          ],
        ),
      ],
    );
  }

  /// The main speaker's cutout, else their round portrait, else nothing so the
  /// names take the width.
  Widget? _art(
    CutoutIndex? index,
    SpeakerContribution main,
    bool isPrimeMinister,
    double width,
  ) {
    final colour = partyColor(main.partyToken ?? '');
    final hasCutout = index?.members.containsKey(main.memberId) ?? false;
    if (hasCutout) {
      return SizedBox(
        width: (width * (big ? 0.52 : 0.4)).clamp(0.0, 240.0),
        height: big
            ? 236.0
            : item.isPmqs
            ? 168.0
            : 128.0,
        child: PartyCutout(
          memberId: main.memberId!,
          colour: colour,
          alignment: Alignment.bottomRight,
          variant: isPrimeMinister ? dayNumber : null,
          imageUrl: main.thumbnailUrl,
          name: main.name,
        ),
      );
    }
    if (index == null || !_hasPhoto(main)) return null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, 16, 14),
      child: PersonAvatar(
        imageUrl: main.thumbnailUrl,
        name: main.name,
        color: colour,
        size: 88,
      ),
    );
  }
}
