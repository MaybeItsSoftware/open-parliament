import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../models/member.dart';
import '../models/saved_speech.dart';
import '../models/speech.dart';
import '../services/parliamentary_data_service.dart';
import '../services/saved_speeches_service.dart';
import '../utils/parliament_live.dart';
import '../utils/party_colors.dart' as party_util;
import '../utils/questions.dart';
import '../utils/quote_image.dart';
import '../utils/reader_extents.dart';
import '../utils/reader_highlights.dart';
import '../utils/reader_sections.dart';
import '../utils/speaker_identity.dart';
import '../utils/speech_share.dart';
import '../utils/speech_turn.dart';
import '../utils/webview_background.dart';
import '../utils/webview_media_guard.dart';
import '../viewmodels/transcript_viewmodel.dart';
import '../widgets/common/motion.dart';
import '../widgets/common/screen_app_bar.dart';
import '../widgets/common/underline_tabs.dart';
import '../widgets/party_scrubber.dart';
import '../widgets/pmqs.dart';
import '../widgets/reader_selection.dart';
import '../widgets/speech_actions_sheet.dart';
import '../widgets/speech_block.dart';
import 'bill_view.dart';
import 'division_view.dart';
import 'member_view.dart';
import 'quote_image_view.dart';

/// Displays the verbatim transcript for a single Parliamentary sitting day.
///
/// Performance notes:
///  - Uses [ScrollablePositionedList] (backed by a [SliverList]) so that the
///    minimap can jump directly to an item index without traversing the full
///    list.
///  - [SpeechBlock] widgets are lightweight and avoid unnecessary rebuilds
///    through the use of `const` constructors and `RepaintBoundary`.
///
/// Navigation:
///  - [PartyScrubber] down the right edge is the debate in miniature by party;
///    it follows the page, scrolls on its own to look ahead, and a tap jumps.
///  - PMQs opens on [PmqsOpener] unless a particular speech was asked for.
class TranscriptView extends StatefulWidget {
  final String date;
  final String displayDate;

  /// If set, the transcript will scroll to the first speech of this debate
  /// once loading completes.
  final String? initialDebateId;

  /// If set, the transcript scrolls to the speech with this id (Hansard
  /// `ItemId`, i.e. `Speech.id`) once loaded and briefly highlights it.
  final String? initialSpeechId;

  const TranscriptView({
    super.key,
    required this.date,
    required this.displayDate,
    this.initialDebateId,
    this.initialSpeechId,
  });

  @override
  State<TranscriptView> createState() => _TranscriptViewState();
}

class _TranscriptViewState extends State<TranscriptView>
    with SingleTickerProviderStateMixin {
  static const int _speechListStartIndex = 1;

  late TranscriptViewModel _vm;

  // Scroll-to-speech for [TranscriptView.initialSpeechId]: done once, then the
  // target stays tinted for a few seconds so the eye can find it.
  bool _didInitialSpeechScroll = false;
  int? _focusedSpeechIndex;
  Timer? _focusTimer;
  final ItemScrollController _scrollController = ItemScrollController();
  final ReaderSelection _selection = ReaderSelection();
  final ItemPositionsListener _positionsListener =
      ItemPositionsListener.create();

  // The scrollbar: what is on screen, whether it is moving, and how tall each
  // row of the list is.
  final ValueNotifier<ScrubView> _scrubView =
      ValueNotifier((top: 0, bottom: 0));
  final ValueNotifier<bool> _scrolling = ValueNotifier(false);
  final ValueNotifier<int> _pageScrolls = ValueNotifier(0);
  Timer? _scrollingTimer;
  ReaderExtents _extents = ReaderExtents(const []);
  Object? _extentsFor;
  double _viewportHeight = 0;

  /// Set once "Read the exchange" is chosen on the PMQs opener.
  bool _readingPmqs = false;

  /// Find-in-transcript search. Matching is a synchronous scan over the
  /// already-loaded [TranscriptViewModel.speeches] (no network calls), with
  /// input debounced so fast typing on long transcripts doesn't thrash
  /// [setState].
  bool _isSearchOpen = false;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchDebounce;
  List<int> _searchMatches = const [];
  Set<int> _searchMatchSet = const {};

  /// The committed (debounced) search term, used to highlight matched text
  /// inline. Kept in sync with [_searchMatches] rather than updated on every
  /// keystroke.
  String _searchQuery = '';
  int _currentMatchPosition = 0;

  /// Parliament Live video tray that drops down from the AppBar. The WebView is
  /// built lazily on first open ([_playerEverOpened]) and then kept mounted —
  /// the tray is collapsed by clipping it to zero height — so playback and
  /// position survive a close/reopen.
  late final AnimationController _trayController;
  bool _isPlayerOpen = false;
  bool _playerEverOpened = false;

  /// Swipable secondary view (Transcript <-> Bill Details) when a related bill is
  /// present for the current debate.
  late final PageController _pageController;
  int _selectedPageIndex = 0;

  /// True once the list is scrolled away from the very top. Drives the AppBar
  /// collapsing to a single compact line so the pinned video tray has room.
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    final service = context.read<ParliamentaryDataService>();
    _vm = TranscriptViewModel(
      service,
      date: widget.date,
      initialDebateId: widget.initialDebateId,
    );
    _positionsListener.itemPositions.addListener(_onPositionsChanged);
    if (widget.initialSpeechId != null) {
      _vm.addListener(_scrollToInitialSpeech);
    }
    _trayController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _pageController = PageController();
    unawaited(_vm.loadSpeeches());
  }

  @override
  void dispose() {
    _positionsListener.itemPositions.removeListener(_onPositionsChanged);
    _vm.removeListener(_scrollToInitialSpeech);
    _focusTimer?.cancel();
    _trayController.dispose();
    _scrubView.dispose();
    _scrollingTimer?.cancel();
    _scrolling.dispose();
    _pageScrolls.dispose();
    _pageController.dispose();
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _vm.dispose();
    super.dispose();
  }

  void _onPositionsChanged() {
    final positions = _positionsListener.itemPositions.value;
    if (positions.isEmpty) return;

    // Find the topmost visible item.
    ItemPosition? topItem;
    for (final p in positions) {
      if (p.itemTrailingEdge <= 0 || p.itemLeadingEdge >= 1) continue;
      if (topItem == null || p.index < topItem.index) topItem = p;
    }
    if (topItem == null) return;

    // The bar takes over the title once the PMQs panel is out of view.
    final scrolled = topItem.index != _panelItem(_vm) ||
        topItem.itemLeadingEdge < -0.01;
    if (scrolled != _scrolled) {
      setState(() => _scrolled = scrolled);
    }

    _measureRows(positions, topItem);
  }

  /// Records the heights of the rows now built, and which are on screen.
  void _measureRows(Iterable<ItemPosition> positions, ItemPosition top) {
    final viewport = _viewportHeight;
    if (viewport <= 0 || top.index >= _extents.length) return;
    var last = top;
    for (final p in positions) {
      _extents.measure(
        p.index,
        (p.itemTrailingEdge - p.itemLeadingEdge) * viewport,
      );
      if (p.itemLeadingEdge < 1 && p.index > last.index) last = p;
    }
    // How far down row [p] the screen's edge at [edge] falls.
    double at(ItemPosition p, double edge) {
      final size = p.itemTrailingEdge - p.itemLeadingEdge;
      final into =
          size <= 0 ? 0.0 : ((edge - p.itemLeadingEdge) / size).clamp(0.0, 1.0);
      return p.index + into;
    }

    _scrubView.value = (top: at(top, 0), bottom: at(last, 1));
  }

  /// Puts the top of the screen at row position [position].
  void _scrubTo(double position) {
    final viewport = _viewportHeight;
    if (!_scrollController.isAttached || viewport <= 0) return;
    final index = math.min(position.floor(), _extents.length - 1);
    if (index < 0) return;
    final starts = _extents.starts;
    final into = (position - index) * (starts[index + 1] - starts[index]);
    _scrollController.jumpTo(index: index, alignment: -into / viewport);
    _closeGapAtFoot();
  }

  void _jumpToRow(int row) => _scrubTo(row.toDouble());

  /// A jump near the end can leave a gap under the last row; close it.
  void _closeGapAtFoot() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.isAttached) return;
      for (final p in _positionsListener.itemPositions.value) {
        if (p.index == _extents.length - 1 &&
            p.itemTrailingEdge < 0.999 &&
            _extents.total > _viewportHeight) {
          _scrollController.jumpTo(
            index: p.index,
            alignment: p.itemLeadingEdge + 1 - p.itemTrailingEdge,
          );
        }
      }
    });
  }

  /// Keeps the scrollbar grown while the page moves, and for a moment after.
  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollStartNotification) _pageScrolls.value++;
    // A jump from the bar itself reports a start and an end at once, which the
    // timer rides over.
    if (notification is ScrollStartNotification ||
        notification is ScrollUpdateNotification) {
      _scrollingTimer?.cancel();
      _scrolling.value = true;
    } else if (notification is ScrollEndNotification) {
      _scrollingTimer?.cancel();
      _scrollingTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted) _scrolling.value = false;
      });
    }
    return false;
  }

  /// A starting guess at each row's height, before it has been laid out.
  List<double> _estimateRows(TranscriptViewModel vm, double width) {
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final perLine = math.max(20.0, (width - 40) / (7.6 * scale));
    final line = 25.0 * scale;
    return [
      // The debate's header row.
      120,
      for (final s in vm.speeches)
        if (s.isDivision)
          180
        else
          (s.speechText.length / perLine).ceil() * line +
              (s.isContinuation || !s.hasNamedSpeaker ? 16 : 72),
    ];
  }

  void _scrollToInitialSpeech() {
    final id = widget.initialSpeechId;
    if (_didInitialSpeechScroll || id == null) return;
    if (_vm.isLoading || _vm.speeches.isEmpty) return;
    _didInitialSpeechScroll = true;
    _vm.removeListener(_scrollToInitialSpeech);
    final index = _vm.speeches.indexWhere((s) => s.id == id);
    if (index < 0) return; // Not in this copy of the day: stay at the top.
    setState(() => _focusedSpeechIndex = index);
    // The list is built on the frame after loading finishes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.isAttached) return;
      _scrollController.jumpTo(
        index: index + _speechListStartIndex,
        alignment: 0.08,
      );
    });
    _focusTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _focusedSpeechIndex = null);
    });
  }

  void _jumpToIndex(int index) {
    if (index < 0 || index >= _vm.speeches.length) return;
    _scrollController.scrollTo(
      index: index + _speechListStartIndex,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOut,
    );
  }

  // ─── Find-in-transcript search ─────────────────────────────────────────────

  void _openSearch() {
    if (_selectedPageIndex != 0 && _pageController.hasClients) {
      setState(() => _selectedPageIndex = 0);
      _pageController.jumpToPage(0);
    }
    setState(() => _isSearchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  void _closeSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _isSearchOpen = false;
      _searchMatches = const [];
      _searchMatchSet = const {};
      _currentMatchPosition = 0;
      _searchQuery = '';
    });
    _searchFocusNode.unfocus();
  }

  void _onSearchChanged(String query) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      final matches = _computeMatches(query);
      setState(() {
        _searchMatches = matches;
        _searchMatchSet = matches.toSet();
        _currentMatchPosition = 0;
        _searchQuery = query.trim();
      });
      if (matches.isNotEmpty) _jumpToIndex(matches.first);
    });
  }

  /// Speech indices whose text or speaker name contains [query]
  /// (case-insensitive), in transcript order.
  List<int> _computeMatches(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return const [];
    final matches = <int>[];
    for (var i = 0; i < _vm.speeches.length; i++) {
      final speech = _vm.speeches[i];
      final speaker = speakerIdentityFor(speech, _vm.memberForSpeech(speech));
      if (speech.speechText.toLowerCase().contains(needle) ||
          speaker.name.toLowerCase().contains(needle)) {
        matches.add(i);
      }
    }
    return matches;
  }

  void _goToNextMatch() {
    if (_searchMatches.isEmpty) return;
    setState(() {
      _currentMatchPosition =
          (_currentMatchPosition + 1) % _searchMatches.length;
    });
    _jumpToIndex(_searchMatches[_currentMatchPosition]);
  }

  void _goToPreviousMatch() {
    if (_searchMatches.isEmpty) return;
    setState(() {
      _currentMatchPosition =
          (_currentMatchPosition - 1 + _searchMatches.length) %
          _searchMatches.length;
    });
    _jumpToIndex(_searchMatches[_currentMatchPosition]);
  }

  Future<void> _openParliamentLiveUrl(Uri url, {String? title}) async {
    await openParliamentLive(context: context, url: url, title: title);
  }

  /// Opens/closes the Parliament Live video tray. The first open marks
  /// [_playerEverOpened] so the WebView is mounted from then on (collapsed by
  /// the [SizeTransition] when closed) rather than rebuilt each time.
  void _togglePlayer() {
    setState(() {
      _isPlayerOpen = !_isPlayerOpen;
      if (_isPlayerOpen) _playerEverOpened = true;
    });
    if (_isPlayerOpen) {
      _trayController.forward();
    } else {
      _trayController.reverse();
    }
  }

  static const _weekdays = [
    'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun', //
  ];
  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July',
    'August', 'September', 'October', 'November', 'December', //
  ];

  /// "Thu 17 Dec", or "Thu 17 December" when [full].
  String _shortDate({bool full = false}) {
    final day = DateTime.tryParse(widget.date);
    if (day == null) return widget.displayDate;
    final month = _months[day.month - 1];
    return '${_weekdays[day.weekday - 1]} ${day.day} '
        '${full ? month : month.substring(0, 3)}';
  }

  void _readExchange() => setState(() => _readingPmqs = true);

  void _backToOpener() {
    // The video tray goes with the transcript, so start it closed next time.
    _trayController.value = 0;
    setState(() {
      _readingPmqs = false;
      _isPlayerOpen = false;
      _playerEverOpened = false;
      _scrolled = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _vm,
      child: Consumer<TranscriptViewModel>(
        builder: (context, vm, _) {
          final hasOpener = vm.isPmqs && widget.initialSpeechId == null;
          if (hasOpener && !_readingPmqs && !vm.isLoading) {
            return PmqsOpener(
              floor: vm.pmqsFloor,
              date: widget.date,
              dateLabel: _shortDate(full: true),
              onRead: _readExchange,
            );
          }
          final theme = Theme.of(context);
          final titleText = (vm.primaryDebateTitle != null &&
                  vm.primaryDebateTitle!.isNotEmpty)
              ? vm.primaryDebateTitle!
              : 'Hansard debate';

          return PopScope(
            canPop: !_isSearchOpen && !(hasOpener && _readingPmqs),
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              if (_isSearchOpen) {
                _closeSearch();
              } else {
                _backToOpener();
              }
            },
            child: Scaffold(
              appBar: _isSearchOpen
                  ? _buildSearchBar(context)
                  : _buildTitleBar(vm, theme, titleText),
              body: LayoutBuilder(
                builder: (context, constraints) {
                  final maxWidth =
                      constraints.maxWidth >= 1200 ? 1080.0 : 920.0;
                  if (vm.isLoading) return _buildLoadingIndicator();
                  if (vm.error != null) return _buildErrorView(vm.error!);
                  if (vm.speeches.isEmpty) return _buildEmptyView();
                  final contentWidth = maxWidth;

                  final transcriptContent = Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: contentWidth),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            // The touch area overlaps the text's own margin.
                            right: PartyScrubber.width - 16,
                            child: LayoutBuilder(
                              builder: (context, box) {
                                _layOutScrubber(vm, box.biggest);
                                return NotificationListener<ScrollNotification>(
                                  onNotification: _onScroll,
                                  child: SelectionArea(
                                    contextMenuBuilder: _selectionToolbar,
                                    child: _buildTranscriptList(vm),
                                  ),
                                );
                              },
                            ),
                          ),
                          Positioned(
                            top: 8,
                            bottom: 8,
                            right: 0,
                            width: PartyScrubber.width,
                            child: _buildScrubber(vm),
                          ),
                        ],
                      ),
                    ),
                  );

                  final mainContent = !vm.hasRelatedBill
                      ? transcriptContent
                      : PageView(
                          controller: _pageController,
                          onPageChanged: (index) {
                            if (_selectedPageIndex != index) {
                              setState(() => _selectedPageIndex = index);
                            }
                          },
                          children: [
                            transcriptContent,
                            Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: contentWidth),
                                child: BillDetailPane(
                                  billTitle: vm.relatedBillTitle!,
                                  billId: vm.relatedBillId,
                                ),
                              ),
                            ),
                          ],
                        );

                  return Column(
                    children: [
                      _buildPlayerTraySection(vm, contentWidth),
                      Expanded(child: mainContent),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  // ─── Header ────────────────────────────────────────────────────────────────

  PreferredSizeWidget _buildSearchBar(BuildContext context) {
    final count = _searchController.text.trim().isEmpty
        ? ''
        : (_searchMatches.isEmpty
            ? 'No matches'
            : '${_currentMatchPosition + 1} of ${_searchMatches.length}');
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        tooltip: 'Close search',
        onPressed: _closeSearch,
      ),
      title: TextField(
        controller: _searchController,
        focusNode: _searchFocusNode,
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(
          hintText: 'Search this debate',
          border: InputBorder.none,
        ),
        onChanged: _onSearchChanged,
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Center(
            child: Text(count, style: Theme.of(context).textTheme.labelMedium),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.keyboard_arrow_up),
          tooltip: 'Previous match',
          onPressed: _searchMatches.isEmpty ? null : _goToPreviousMatch,
        ),
        IconButton(
          icon: const Icon(Icons.keyboard_arrow_down),
          tooltip: 'Next match',
          onPressed: _searchMatches.isEmpty ? null : _goToNextMatch,
        ),
      ],
    );
  }

  List<Widget> _headerActions(TranscriptViewModel vm) => [
        IconButton(
          icon: const Icon(Icons.search),
          tooltip: 'Search this debate',
          onPressed: _openSearch,
        ),
        if (parliamentLiveSectionHasVideo(vm.primarySection)) ...[
          if (_isPlayerOpen)
            FutureBuilder<ParliamentLiveTarget>(
              future: vm.parliamentLiveTarget(),
              builder: (context, snapshot) {
                final target = snapshot.data;
                if (target == null) return const SizedBox.shrink();
                return IconButton(
                  icon: const Icon(Icons.open_in_new),
                  tooltip: 'Open full player',
                  onPressed: () => _openParliamentLiveUrl(
                    target.launchUrl,
                    title: 'Parliament Live: ${target.title}',
                  ),
                );
              },
            ),
          IconButton(
            icon: Icon(
              _isPlayerOpen ? Icons.live_tv : Icons.live_tv_outlined,
            ),
            tooltip: _isPlayerOpen
                ? 'Hide Parliament Live video'
                : 'Show Parliament Live video',
            onPressed: _togglePlayer,
          ),
        ],
      ];

  PreferredSizeWidget _buildTitleBar(
    TranscriptViewModel vm,
    ThemeData theme,
    String title,
  ) {
    final tabs = vm.hasRelatedBill
        ? UnderlineTabs(
            labels: const ['Transcript', 'Bill'],
            selected: _selectedPageIndex,
            onSelected: (index) {
              setState(() => _selectedPageIndex = index);
              if (_pageController.hasClients) {
                if (reduceMotion(context)) {
                  _pageController.jumpToPage(index);
                  return;
                }
                _pageController.animateToPage(
                  index,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                );
              }
            },
          )
        : null;
    // PMQs has its title in the panel at the top of the list, so the bar
    // only repeats it once that has scrolled away.
    if (vm.isPmqs && !_scrolled) {
      return AppBar(
        backgroundColor: pmqsPanelColor(theme),
        actions: _headerActions(vm),
        bottom: tabs,
      );
    }
    return ScreenAppBar(
      title: title,
      actions: _headerActions(vm),
      bottom: tabs,
    );
  }

  // ─── Loading / error / empty states ────────────────────────────────────────

  Widget _buildLoadingIndicator() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Loading transcript…'),
        ],
      ),
    );
  }

  Widget _buildErrorView(String error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: 48,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 16),
            const Text(
              'Failed to load transcript',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _vm.loadSpeeches,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyView() {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.article_outlined, size: 48, color: muted),
          const SizedBox(height: 16),
          Text(
            'No sitting transcript available for this date.\n'
            'Parliament may be in recess.',
            textAlign: TextAlign.center,
            style: TextStyle(color: muted),
          ),
        ],
      ),
    );
  }

  // ─── Transcript list ────────────────────────────────────────────────────────

  /// High-performance scrollable list powered by [ScrollablePositionedList].
  ///
  /// Each item is wrapped in a [RepaintBoundary] so that scrolling a long
  /// transcript only repaints the visible viewport rather than the full list.
  Widget _buildTranscriptList(TranscriptViewModel vm) {
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: ScrollablePositionedList.builder(
        // "Read the exchange" starts where PMQs does, past any questions
        // filed under the same debate before it.
        initialScrollIndex: _initialIndex(vm),
        itemCount: vm.speeches.length + _speechListStartIndex,
        itemScrollController: _scrollController,
        itemPositionsListener: _positionsListener,
        itemBuilder: (context, index) {
          if (index == 0) {
            return _buildDebateInfoHeader(vm);
          }


          final speechIndex = index - _speechListStartIndex;
          final speech = vm.speeches[speechIndex];
          final member = vm.memberForSpeech(speech);
          final timeLabel = vm.estimatedTimeForSpeechIndex(speechIndex);
          final isMatch = _searchMatchSet.contains(speechIndex);
          final isCurrentMatch =
              _searchMatches.isNotEmpty &&
              speechIndex == _searchMatches[_currentMatchPosition];
          final isFocused = speechIndex == _focusedSpeechIndex;
          final place = _questionRows(vm)[speechIndex];
          final row = AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            color:
                isCurrentMatch || isFocused
                    ? Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: 0.18)
                    : (isMatch
                        ? Theme.of(
                          context,
                        ).colorScheme.secondary.withValues(alpha: 0.10)
                        : null),
            child: RepaintBoundary(
              child: SelectableRow(
                selection: _selection,
                row: speechIndex,
                child: _marked(
                  speech,
                  SpeechBlock(
                    speech: speech,
                    isQuestion: place.role == QuestionRole.question,
                    member: member,
                    timeLabel: timeLabel,
                    onMemberTap: member != null
                        ? () => _openMemberProfile(context, member)
                        : null,
                    searchQuery: _searchQuery,
                    lords: _isLords(vm),
                    onSeeVotes: (number) => _openDivision(vm, number),
                    onMore: speech.speechText.trim().isEmpty
                        ? null
                        : () =>
                            _showSpeechActions(speech, member, speechIndex),
                    opensQuote: speech.isQuotedText &&
                        (speechIndex == 0 ||
                            !vm.speeches[speechIndex - 1].isQuotedText),
                    continuesBelow: speechIndex + 1 < vm.speeches.length &&
                        vm.speeches[speechIndex + 1].isContinuation,
                  ),
                ),
              ),
            ),
          );
          final placed = _inExchange(place, row);
          if (index != _panelItem(vm)) return placed;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_buildPmqsPanel(vm), placed],
          );
        },
      ),
    );
  }

  List<QuestionRow> _questionCache = const [];
  Object? _questionCacheFor;

  /// Where each speech stands in question time, worked out once per list.
  List<QuestionRow> _questionRows(TranscriptViewModel vm) {
    final speeches = vm.speeches;
    final key = (
      speeches.length,
      speeches.firstOrNull?.id,
      speeches.lastOrNull?.id,
    );
    if (key != _questionCacheFor) {
      _questionCacheFor = key;
      _questionCache = questionRows(speeches);
    }
    return _questionCache;
  }

  /// Sets [row] in its exchange: the subject's name above its first row, and
  /// a line down the side of the answers that ties them to the question.
  Widget _inExchange(QuestionRow place, Widget row) {
    final theme = Theme.of(context);
    var child = row;
    if (place.role == QuestionRole.reply) {
      child = Container(
        margin: const EdgeInsets.only(left: 14),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              width: 3,
              color: theme.colorScheme.outlineVariant,
            ),
          ),
        ),
        child: row,
      );
    }
    final heading = place.heading;
    if (heading == null) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
          child: Semantics(
            header: true,
            child: Text(
              heading,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        child,
      ],
    );
  }

  /// List item carrying the PMQs panel: the top, unless other questions are
  /// filed before PMQs, when it sits just above its first speech.
  int _panelItem(TranscriptViewModel vm) {
    final start = vm.pmqsStartIndex;
    return start == null || start == 0 ? 0 : start + _speechListStartIndex;
  }

  int _initialIndex(TranscriptViewModel vm) =>
      widget.initialSpeechId != null ? 0 : _panelItem(vm);

  static bool _isLords(TranscriptViewModel vm) {
    final house = vm.primaryHouse?.toLowerCase() ?? '';
    return house == 'lords' || house == 'grand committee';
  }

  void _openDivision(TranscriptViewModel vm, int number) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => DivisionView(
              lords: _isLords(vm),
              date: widget.date,
              number: number,
            ),
      ),
    );
  }

  Widget _buildPmqsPanel(TranscriptViewModel vm) {
    final floor = vm.pmqsFloor;
    return PmqsHeader(
      primeMinister: floor.isNotEmpty && floor.first.isPrimeMinister
          ? floor.first
          : null,
      date: widget.date,
    );
  }

  /// The top of the list: the PMQs panel where it applies, then one line
  /// saying when the House met and when this debate began.
  Widget _buildDebateInfoHeader(TranscriptViewModel vm) {
    final theme = Theme.of(context);
    final met = vm.sittingStartTimeLabel;
    final start = vm.debateStartTimeLabel;
    final times = <String>[
      if (met != null) '${vm.metBody} met $met',
      if (start != null && start != met)
        '${met == null ? 'Debate' : 'debate'} starts $start',
    ];
    final line = times.isEmpty
        ? '${_shortDate()}.'
        : '${_shortDate()}. ${times.join(', ')}.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (vm.isPmqs && _panelItem(vm) == 0) _buildPmqsPanel(vm),
        Container(
          color: theme.colorScheme.surfaceContainer,
          padding: const EdgeInsets.fromLTRB(16, 9, 10, 9),
          child: Text(line, style: theme.textTheme.bodySmall),
        ),
      ],
    );
  }

  /// The Parliament Live video tray. It sits in the layout flow (a [Column]
  /// child above the scrolling list) so opening it pushes the transcript and
  /// minimap down rather than floating over them, and it stays pinned while the
  /// debate scrolls. Built lazily on first open and then kept mounted —
  /// collapsed to zero height by the [SizeTransition] — so playback and
  /// position survive a close/reopen.
  ///
  /// [Align] uses `heightFactor: 1` so the section shrink-wraps its child's
  /// height (a plain greedy [Align] would overflow the unbounded vertical
  /// space a [Column] hands its children).
  Widget _buildPlayerTraySection(TranscriptViewModel vm, double maxWidth) {
    if (!_playerEverOpened) return const SizedBox.shrink();
    return SizeTransition(
      sizeFactor: CurvedAnimation(
        parent: _trayController,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: _buildPlayerTray(vm),
        ),
      ),
    );
  }

  Widget _buildPlayerTray(TranscriptViewModel vm) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Material(
          elevation: 4,
          clipBehavior: Clip.antiAlias,
          color: theme.colorScheme.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(8)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: FutureBuilder<ParliamentLiveTarget>(
              future: vm.parliamentLiveTarget(),
              builder: (context, snapshot) {
                final target = snapshot.data;
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const _ParliamentLiveLoadingPane();
                }
                if (target != null && target.inlineUrl != null) {
                  return _ParliamentLiveInlinePlayer(
                    url: target.inlineUrl!,
                    // The video stays above the Bill page, but leaving the
                    // transcript for it should still go quiet.
                    isOpen: _isPlayerOpen && _selectedPageIndex == 0,
                  );
                }
                if (target != null) {
                  return SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _openParliamentLiveUrl(
                        target.launchUrl,
                        title: 'Parliament Live: ${target.title}',
                      ),
                      icon: const Icon(Icons.play_circle_outline),
                      label: Text(
                        target.hasDirectEvent
                            ? 'Open player'
                            : 'Open video search',
                      ),
                    ),
                  );
                }
                return const _ParliamentLiveLoadingPane();
              },
            ),
          ),
        ),
      ),
    );
  }

  static bool _isEventPageUrl(Uri url) {
    final segments = url.pathSegments.where((s) => s.isNotEmpty).toList();
    if (url.host.toLowerCase() != 'parliamentlive.tv') return false;
    if (segments.length < 3) return false;
    return segments[0].toLowerCase() == 'event' &&
        segments[1].toLowerCase() == 'index';
  }

  // ─── Scrubber ───────────────────────────────────────────────────────────────

  void _layOutScrubber(TranscriptViewModel vm, Size size) {
    _viewportHeight = size.height;
    final key = (
      vm.speeches.length,
      vm.speeches.firstOrNull?.id,
      vm.speeches.lastOrNull?.id,
      size.width,
    );
    if (key == _extentsFor) return;
    _extentsFor = key;
    _extents = ReaderExtents(_estimateRows(vm, size.width));
    // The bar is beside the list, and was built before this was known.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  Widget _buildScrubber(TranscriptViewModel vm) {
    final theme = Theme.of(context);
    String nameOf(Speech speech) => speech.hasNamedSpeaker
        ? speakerIdentityFor(speech, vm.memberForSpeech(speech)).name
        : '';
    // Worked out when the debate changes, not on every frame of a scroll.
    final colors = [
      Colors.transparent,
      for (final s in vm.speeches)
        _scrubberColor(s, vm.memberForSpeech(s), theme),
    ];
    final sections = readerSections(
      vm.speeches,
      nameOf: nameOf,
      fallbackTitle: vm.primaryDebateTitle ?? '',
      firstRow: _speechListStartIndex,
    );
    String detailFor(int row) {
      final index =
          (row - _speechListStartIndex).clamp(0, vm.speeches.length - 1);
      final speech = vm.speeches[index];
      final time = vm.estimatedTimeForSpeechIndex(index);
      return [
        if (nameOf(speech).isNotEmpty) nameOf(speech),
        if (time != null) time,
      ].join(', ');
    }

    // Rebuilt as rows are measured, so the stretches stay to scale.
    return ValueListenableBuilder<ScrubView>(
      valueListenable: _scrubView,
      builder: (context, _, _) => PartyScrubber(
        colors: colors,
        starts: _extents.length == colors.length
            ? _extents.starts
            : [for (var i = 0; i <= colors.length; i++) i.toDouble()],
        sections: sections,
        view: _scrubView,
        scrolling: _scrolling,
        pageScrolls: _pageScrolls,
        detailFor: detailFor,
        onScrub: _scrubTo,
        onJump: _jumpToRow,
      ),
    );
  }

  static Color _scrubberColor(Speech speech, Member? member, ThemeData theme) {
    if (speech.isPrayers || speech.isEventTag) {
      return theme.colorScheme.outlineVariant;
    }
    if (speech.isDivision) {
      return theme.colorScheme.onSurface;
    }
    // The party Hansard printed that day, as on the speaker's row.
    final printed = speakerIdentityFor(speech, member).partyFromAttribution;
    final partyKey = printed.isNotEmpty
        ? printed
        : (member?.partyAbbreviation.isNotEmpty == true
            ? member!.partyAbbreviation
            : (member?.party ?? ''));
    if (partyKey.isNotEmpty) {
      return party_util.partyColor(
        partyKey,
        fallback: theme.colorScheme.outline,
      );
    }
    return theme.colorScheme.outlineVariant;
  }

  /// Words from the speech at [index], saved or sent under [id].
  SavedSpeech _snapshot(int index, String id, String text) {
    final speech = _vm.speeches[index];
    final speaker = speakerIdentityFor(speech, _vm.memberForSpeech(speech));
    final rows = speechRows(_vm.speeches, index);
    return SavedSpeech(
      speechId: id,
      date: widget.date,
      displayDate: widget.displayDate,
      debateId: speech.debateId,
      debateTitle: speech.debateTitle,
      speakerName: speech.quotedFrom.isEmpty
          ? speaker.name
          : '${speech.quotedFrom}, words from the Commons repeated in the '
              'Lords',
      speechText: text,
      savedAt: DateTime.now(),
      sourceUrl: _vm.hansardUrlFor(_vm.speeches[rows.first]),
    );
  }

  void _showSpeechActions(Speech speech, Member? member, int speechIndex) {
    final clockLabel =
        parliamentLiveSectionHasVideo(_vm.primarySection)
            ? _vm.parliamentLiveClockLabelForSpeechIndex(speechIndex)
            : null;
    final rows = speechRows(_vm.speeches, speechIndex);
    showSpeechActionsSheet(
      context,
      // Sections are highlighted by selecting them where they are.
      canHighlight: false,
      onWatchFromHere:
          clockLabel == null ? null : () => _watchSpeechFrom(speechIndex),
      watchFromHereLabel:
          clockLabel == null ? null : 'Parliament Live from about $clockLabel',
      speech: _snapshot(
        speechIndex,
        _vm.speeches[rows.first].id,
        rows.map((i) => _vm.speeches[i].speechText.trim()).join('\n\n'),
      ),
    );
  }

  // ─── Highlighting ───────────────────────────────────────────────────────────

  /// Shows the parts of [speech] already saved.
  Widget _marked(Speech speech, Widget child) => Selector<SavedSpeechesService?,
          String>(
        selector: (_, saved) => saved == null
            ? ''
            : savedRanges(saved.saved, speech.id, speech.speechText)
                .map((r) => '${r.start}-${r.end}')
                .join(','),
        builder: (_, ranges, child) => SavedMarks(
          text: speech.speechText,
          ranges: [
            for (final range in ranges.split(',').where((r) => r.isNotEmpty))
              TextRange(
                start: int.parse(range.split('-').first),
                end: int.parse(range.split('-').last),
              ),
          ],
          child: child!,
        ),
        child: child,
      );

  /// The selected words, a part for each row they run through.
  List<SavedSpeech> _highlightedParts() {
    final parts = <SavedSpeech>[];
    for (final (:row, :text, :start) in _selection.selected) {
      if (row >= _vm.speeches.length) continue;
      final speech = _vm.speeches[row];
      final full = speech.speechText;
      final range = locateSelection(full, text, start);
      final words = range == null
          ? text.trim()
          : excerptOf(full, range.start, range.end);
      if (words.isEmpty) continue;
      parts.add(_snapshot(
        row,
        highlightId(speech.id, range?.start ?? 0, range?.end ?? text.length),
        words,
      ));
    }
    return parts;
  }

  /// The system's selection toolbar, offering what keeps the attribution.
  Widget _selectionToolbar(BuildContext context, SelectableRegionState region) {
    final parts = _highlightedParts();
    // Nothing quotable selected (a heading, say): leave the platform's menu.
    if (parts.isEmpty) {
      return AdaptiveTextSelectionToolbar.selectableRegion(
        selectableRegionState: region,
      );
    }
    final saved = context.read<SavedSpeechesService?>();
    final overlapping = [
      for (final part in parts)
        ...?saved?.saved.where((s) => _overlaps(s, part)),
    ];
    final oneSpeaker = parts.every((p) => p.speakerName == parts.first.speakerName);
    final quote = parts.map((p) => p.speechText).join('\n\n');

    void act(VoidCallback then) {
      region.hideToolbar();
      region.clearSelection();
      then();
    }

    final messenger = ScaffoldMessenger.of(context);
    void say(String message) =>
        messenger.showSnackBar(SnackBar(content: Text(message)));

    // Read now: it can't be asked for once the selection has been cleared.
    final anchors = region.contextMenuAnchors;
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: anchors,
      buttonItems: [
        ContextMenuButtonItem(
          label: 'Share',
          onPressed: () => act(() {
            unawaited(Share.share(
              buildHighlightShareText(parts),
              sharePositionOrigin: anchors.primaryAnchor & const Size(1, 1),
            ));
          }),
        ),
        if (saved != null)
          ContextMenuButtonItem(
            label: overlapping.isEmpty ? 'Save' : 'Unsave',
            onPressed: () => act(() async {
              if (overlapping.isEmpty) {
                for (final part in parts) {
                  await saved.toggle(part);
                }
                say('Saved');
              } else {
                for (final old in overlapping) {
                  await saved.remove(old.speechId);
                }
                say('Removed from saved');
              }
            }),
          ),
        ContextMenuButtonItem(
          type: ContextMenuButtonType.copy,
          onPressed: () => act(() async {
            await Clipboard.setData(
              ClipboardData(text: buildHighlightShareText(parts)),
            );
          }),
        ),
        if (oneSpeaker && quote.length <= quoteImageMaxCharacters)
          ContextMenuButtonItem(
            label: 'Image',
            onPressed: () => act(() {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => QuoteImageView(
                    speech: parts.first.part(
                      id: parts.first.speechId,
                      text: quote,
                    ),
                  ),
                ),
              );
            }),
          ),
      ],
    );
  }

  /// Whether the saved section [old] shares words with the selected [part].
  bool _overlaps(SavedSpeech old, SavedSpeech part) {
    final row = part.speechId.split('#').first;
    if (!old.speechId.startsWith('$row#')) return false;
    final speech = _vm.speeches.where((s) => s.id == row).firstOrNull;
    if (speech == null) return false;
    final a = savedRanges([old], row, speech.speechText);
    final b = savedRanges([part], row, speech.speechText);
    return a.isNotEmpty &&
        b.isNotEmpty &&
        a.first.start < b.first.end &&
        b.first.start < a.first.end;
  }

  /// Opens parliamentlive.tv at the speech's timecode. When no direct event
  /// matches the debate, says so and opens the day's video search instead of
  /// implying the video starts at this speech.
  Future<void> _watchSpeechFrom(int speechIndex) async {
    final target = await _vm.parliamentLiveTargetForSpeech(speechIndex);
    if (!mounted) return;
    if (target == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No video time available for this speech')),
      );
      return;
    }
    if (!target.hasDirectEvent) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Couldn't find this debate's video — opening the day's "
            'Parliament Live search instead',
          ),
        ),
      );
    }
    await _openParliamentLiveUrl(
      target.launchUrl,
      title: target.hasDirectEvent
          ? 'Parliament Live: ${target.title}'
          : 'Parliament Live search',
    );
  }

  void _openMemberProfile(BuildContext context, Member member) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MemberView(member: member)),
    );
  }
}

class _ParliamentLiveLoadingPane extends StatelessWidget {
  const _ParliamentLiveLoadingPane();

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ),
    );
  }
}

class _ParliamentLiveInlinePlayer extends StatefulWidget {
  final Uri url;

  /// Whether the tray is open on the transcript. The player stays mounted
  /// while collapsed (so it can resume), so its media is paused when this is
  /// false.
  final bool isOpen;

  const _ParliamentLiveInlinePlayer({required this.url, required this.isOpen});

  @override
  State<_ParliamentLiveInlinePlayer> createState() =>
      _ParliamentLiveInlinePlayerState();
}

class _ParliamentLiveInlinePlayerState
    extends State<_ParliamentLiveInlinePlayer>
    with WebViewMediaGuard {
  late WebViewController _controller;
  bool _isLoading = true;
  String _urlKey = '';

  @override
  WebViewController get mediaController => _controller;

  @override
  bool get mediaHidden => !widget.isOpen;

  @override
  void initState() {
    super.initState();
    _urlKey = widget.url.toString();
    _controller = _buildController(widget.url);
    syncMedia();
  }

  @override
  void didUpdateWidget(covariant _ParliamentLiveInlinePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextUrl = widget.url.toString();
    if (nextUrl != _urlKey) {
      _urlKey = nextUrl;
      _isLoading = true;
      stopMedia(_controller);
      _controller = _buildController(widget.url);
    }
    syncMedia();
  }

  WebViewController _buildController(Uri url) {
    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    final controller = WebViewController.fromPlatformCreationParams(params);
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _isLoading = true);
          },
          onPageFinished: (_) {
            unawaited(injectWebViewPageStyles(controller));
            if (_TranscriptViewState._isEventPageUrl(url)) {
              unawaited(
                controller.runJavaScript(
                  "document.getElementById('videoContainer')?.scrollIntoView();",
                ),
              );
            }
            if (!mounted) return;
            reapplyMediaHold();
            setState(() => _isLoading = false);
          },
        ),
      );
    controller.loadRequest(url);
    unawaited(
      setWebViewBackgroundColor(controller, const Color(0x00000000)),
    );

    if (controller.platform is AndroidWebViewController) {
      (controller.platform as AndroidWebViewController)
          .setMediaPlaybackRequiresUserGesture(false);
    }
    return controller;
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          children: [
            // No gestureRecognizers: on iOS/WKWebView an EagerGestureRecognizer
            // greedily claims the pointer and swallows the single taps the
            // player's controls need. Leaving it unset lets the WebView handle
            // its own taps (matching the full-screen ParliamentLiveView).
            WebViewWidget(controller: _controller),
            if (_isLoading)
              const Align(
                alignment: Alignment.topCenter,
                child: LinearProgressIndicator(minHeight: 2),
              ),
          ],
        ),
      ),
    );
  }
}
