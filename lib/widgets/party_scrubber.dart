import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../utils/reader_extents.dart';
import '../utils/reader_sections.dart';
import 'common/motion.dart';

/// Which rows of the transcript are on screen, as row positions: 3.5 is half
/// way down row 3.
typedef ScrubView = ({double top, double bottom});

/// The strip down the right of the transcript: the debate in miniature, one
/// party-coloured stretch per speech at a fixed fraction of its height on the
/// page, with a mark where each subject, question and vote starts. A long
/// debate makes a strip much taller than the screen.
///
/// It moves along by itself as the page is read, keeping the place being read at
/// its top. A drag or flick scrolls it alone, to look ahead; it goes back to
/// following when the page is next scrolled. A tap goes there. Press and hold,
/// then drag, to take the page with the finger, catching lightly on the marks.
class PartyScrubber extends StatefulWidget {
  final List<Color> colors;

  /// Where each row begins and the last one ends, in page pixels: one more
  /// entry than [colors].
  final List<double> starts;

  final List<ReaderSection> sections;

  final ValueListenable<ScrubView> view;

  /// True while the page is being scrolled.
  final ValueListenable<bool> scrolling;

  /// Fires each time a new scroll of the page begins.
  final Listenable pageScrolls;

  /// Who is speaking on a row and when, e.g. "Lisa Nandy, 09:45".
  final String Function(int row) detailFor;

  /// Asks for the top of the screen to move to this row position.
  final ValueChanged<double> onScrub;

  /// Asks for the top of the screen to move to the start of this row.
  final ValueChanged<int> onJump;

  const PartyScrubber({
    super.key,
    required this.colors,
    required this.starts,
    required this.sections,
    required this.view,
    required this.scrolling,
    required this.pageScrolls,
    required this.detailFor,
    required this.onScrub,
    required this.onJump,
  });

  /// Width of the touch area; the bar itself is thinner.
  static const double width = 44;

  static const double restWidth = 6;
  static const double activeWidth = 16;

  /// Strip pixels for each page pixel.
  static const double scale = 1 / 16;

  /// How near the finger must be, on the strip, to catch on a mark.
  static const double snap = 6;

  /// How near a tap must be to a mark to mean it.
  static const double tapReach = 10;

  /// How long a press lasts before a drag moves the page.
  static const Duration hold = Duration(milliseconds: 300);

  /// How near an end of the screen a held finger moves the strip along.
  static const double edge = 56;

  @override
  State<PartyScrubber> createState() => _PartyScrubberState();
}

class _PartyScrubberState extends State<PartyScrubber>
    with SingleTickerProviderStateMixin {
  final ScrollController _strip = ScrollController();

  /// False once the strip has been scrolled by hand.
  bool _following = true;

  /// A finger is on the strip.
  bool _touching = false;

  /// The strip is moving from a drag or flick of its own.
  bool _flicked = false;

  /// Held, ready to drag the page along.
  bool _scrubbing = false;

  /// The held finger has moved the page.
  bool _tookPage = false;

  /// The finger came down to stop a flick, so lifting it is not a tap.
  bool _stopping = false;

  /// Where the finger is on screen, from the top of the strip.
  double _fingerY = 0;

  /// The mark the finger has caught on.
  int? _caught;

  Ticker? _edgeTicker;
  Duration _ticked = Duration.zero;

  /// The layout the strip is drawn from. Rows are measured as they come on
  /// screen, so this is held still while anything is moving.
  late List<double> _starts = widget.starts;

  List<ReaderSection> _marks = const [];
  Object? _marksFor;

  /// Height of the part of the strip on screen.
  double _height = 0;

  bool get _moving =>
      _touching || _flicked || _scrubbing || widget.scrolling.value;

  double get _length =>
      _starts.isEmpty ? 0 : _starts.last * PartyScrubber.scale;

  double _yOf(double row) => fractionOfRow(_starts, row) * _length;

  double _rowAt(double y) =>
      rowAtFraction(_starts, _length <= 0 ? 0 : y / _length);

  double get _offset => _strip.hasClients ? _strip.offset : 0;

  double get _maxOffset => math.max(0, _length - _height);

  @override
  void initState() {
    super.initState();
    widget.scrolling.addListener(_settle);
    widget.view.addListener(_follow);
    widget.pageScrolls.addListener(_resume);
  }

  @override
  void didUpdateWidget(PartyScrubber old) {
    super.didUpdateWidget(old);
    if (old.scrolling != widget.scrolling) {
      old.scrolling.removeListener(_settle);
      widget.scrolling.addListener(_settle);
    }
    if (old.view != widget.view) {
      old.view.removeListener(_follow);
      widget.view.addListener(_follow);
    }
    if (old.pageScrolls != widget.pageScrolls) {
      old.pageScrolls.removeListener(_resume);
      widget.pageScrolls.addListener(_resume);
    }
    if (!_moving || widget.starts.length != _starts.length) {
      _adopt(widget.starts);
    }
  }

  @override
  void dispose() {
    widget.scrolling.removeListener(_settle);
    widget.view.removeListener(_follow);
    widget.pageScrolls.removeListener(_resume);
    _edgeTicker?.dispose();
    _strip.dispose();
    super.dispose();
  }

  /// Takes up new measurements without moving what is being looked at: the
  /// place being read or, if the strip has been scrolled away, its middle.
  void _adopt(List<double> next) {
    if (listEquals(next, _starts)) return;
    if (!_strip.hasClients || next.length != _starts.length) {
      _starts = next;
      _followAfterLayout();
      return;
    }
    final position = _strip.position;
    final anchor =
        _following ? widget.view.value.top : _rowAt(_offset + _height / 2);
    final onScreen = _yOf(anchor) - position.pixels;
    _starts = next;
    position.correctPixels((_yOf(anchor) - onScreen).clamp(0, _maxOffset));
    // A glide under way was aimed at the old layout.
    if (position.isScrollingNotifier.value) _followAfterLayout();
  }

  /// Takes up the latest measurements once nothing is moving.
  void _settle() {
    if (!mounted) return;
    setState(() {
      if (!_moving) _adopt(widget.starts);
    });
  }

  /// Keeps the place being read at the top of the strip.
  void _follow() {
    if (!mounted || !_following || _touching || _scrubbing) return;
    if (!_strip.hasClients) return;
    final target = _yOf(widget.view.value.top).clamp(0.0, _maxOffset);
    final gap = (target - _strip.offset).abs();
    if (gap < 0.5) return;
    // Reading moves it a few pixels at a time; a jump is glided over.
    if (gap <= 24 || reduceMotion(context)) {
      _strip.jumpTo(target);
    } else {
      _strip.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _followAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
  }

  /// The page has been scrolled again.
  void _resume() {
    _following = true;
    _follow();
  }

  /// Only a drag or flick counts: following also moves the strip.
  bool _onStripScroll(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _following = false;
      setState(() => _flicked = true);
    } else if (notification is ScrollEndNotification && _flicked) {
      // After the pointer that ended it has been seen by [_down].
      scheduleMicrotask(() {
        if (!mounted) return;
        _flicked = false;
        _settle();
      });
    }
    // Nothing above should take this for the page moving.
    return true;
  }

  void _down(PointerDownEvent event) {
    _stopping = _flicked;
    setState(() {
      _touching = true;
      _fingerY = event.localPosition.dy;
    });
  }

  void _up(PointerEvent event) {
    _touching = false;
    _settle();
    // Lets a tap or drag decide first whether the strip should still follow.
    _followAfterLayout();
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// The marks there is room for on the strip.
  List<ReaderSection> _marksOn() {
    final key = (widget.sections, _starts);
    if (key != _marksFor) {
      _marksFor = key;
      _marks = thinSections(
        widget.sections,
        at: (s) => fractionOfRow(_starts, s.row.toDouble()),
        height: _length,
      );
    }
    return _marks;
  }

  /// The drawn mark within [reach] of [y] on the strip, if any.
  ReaderSection? _markNear(double y, double reach) {
    ReaderSection? mark;
    var nearest = reach;
    for (final section in _marksOn()) {
      final gap = (_yOf(section.row.toDouble()) - y).abs();
      if (gap <= nearest) {
        nearest = gap;
        mark = section;
      }
    }
    return mark;
  }

  void _tap(double y) {
    final at = _offset + y;
    // Below the end of a short debate there is nothing to go to.
    if (_stopping || at > _length || widget.colors.isEmpty) return;
    final row =
        _markNear(at, PartyScrubber.tapReach)?.row ??
        math.min(_rowAt(at).floor(), widget.colors.length - 1);
    HapticFeedback.selectionClick();
    _following = true;
    widget.onJump(row);
  }

  void _startScrub(LongPressStartDetails details) {
    // The page stays under the finger until it moves.
    _caught =
        _markNear(_offset + details.localPosition.dy, PartyScrubber.snap)?.row;
    HapticFeedback.mediumImpact();
    setState(() {
      _scrubbing = true;
      _fingerY = details.localPosition.dy;
    });
    _tookPage = false;
  }

  /// Runs the edge timer only while the finger is near an end.
  void _watchEdge() {
    final near = _push != 0;
    if (near == (_edgeTicker?.isActive ?? false)) return;
    if (near) {
      _ticked = Duration.zero;
      (_edgeTicker ??= createTicker(_moveAlong)).start();
    } else {
      _edgeTicker!.stop();
    }
  }

  /// From -1 at the top end to 1 at the bottom, 0 away from both.
  double get _push {
    const edge = PartyScrubber.edge;
    return _fingerY < edge
        ? -((edge - _fingerY) / edge).clamp(0.0, 1.0)
        : ((_fingerY - (_height - edge)) / edge).clamp(0.0, 1.0);
  }

  void _dragPage(double y) {
    _tookPage = true;
    _scrubTo(y);
    _watchEdge();
  }

  void _scrubTo(double y) {
    if (!_scrubbing || widget.colors.isEmpty) return;
    setState(() => _fingerY = y);
    final at = (_offset + y.clamp(0.0, _height)).clamp(0.0, _length);
    final mark = _markNear(at, PartyScrubber.snap);
    if (mark == null) {
      _caught = null;
      widget.onScrub(_rowAt(at));
    } else if (mark.row != _caught) {
      _caught = mark.row;
      HapticFeedback.selectionClick();
      widget.onJump(mark.row);
    }
  }

  /// While a held finger is near an end, the strip moves under it.
  void _moveAlong(Duration elapsed) {
    final seconds = (elapsed - _ticked).inMicroseconds / 1e6;
    _ticked = elapsed;
    if (!_strip.hasClients) return;
    final next = (_strip.offset + _push * 600 * seconds).clamp(0.0, _maxOffset);
    if (next == _strip.offset) return;
    _strip.jumpTo(next);
    _scrubTo(_fingerY);
  }

  void _endScrub() {
    if (!_scrubbing) return;
    _edgeTicker?.stop();
    _scrubbing = false;
    _caught = null;
    // A hold to read the label leaves the strip where it was scrolled to.
    if (_tookPage) _following = true;
    _settle();
    _follow();
  }

  void _step(int pages) {
    final view = widget.view.value;
    final top = fractionOfRow(_starts, view.top);
    final extent = fractionOfRow(_starts, view.bottom) - top;
    _following = true;
    widget.onScrub(rowAtFraction(_starts, top + pages * extent));
  }

  /// The section that row position [at] is in.
  int _sectionAt(double at) {
    var found = -1;
    for (var i = 0; i < widget.sections.length; i++) {
      if (widget.sections[i].row > at) break;
      found = i;
    }
    return found;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        _height = constraints.maxHeight;
        final marks = _marksOn();
        return ValueListenableBuilder<ScrubView>(
          valueListenable: widget.view,
          builder: (context, view, _) {
            // Nothing to move through: no strip.
            if (view.top <= 0.001 &&
                view.bottom >= widget.colors.length - 0.01) {
              return const SizedBox.shrink();
            }
            if (!_strip.hasClients) _followAfterLayout();
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Semantics(
                  slider: true,
                  label: 'Position in debate',
                  onIncrease: () => _step(1),
                  onDecrease: () => _step(-1),
                  child: Listener(
                    onPointerDown: _down,
                    onPointerUp: _up,
                    onPointerCancel: _up,
                    child: RawGestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      gestures: {
                        TapGestureRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                              TapGestureRecognizer
                            >(
                              TapGestureRecognizer.new,
                              (tap) =>
                                  tap.onTapUp = (d) => _tap(d.localPosition.dy),
                            ),
                        LongPressGestureRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                              LongPressGestureRecognizer
                            >(
                              () => LongPressGestureRecognizer(
                                duration: PartyScrubber.hold,
                              ),
                              (press) =>
                                  press
                                    ..onLongPressStart = _startScrub
                                    ..onLongPressMoveUpdate =
                                        ((d) => _dragPage(d.localPosition.dy))
                                    ..onLongPressEnd = ((_) => _endScrub())
                                    ..onLongPressCancel = _endScrub,
                            ),
                      },
                      child: SizedBox(
                        width: PartyScrubber.width,
                        height: _height,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: _onStripScroll,
                          child: ScrollConfiguration(
                            behavior: ScrollConfiguration.of(
                              context,
                            ).copyWith(scrollbars: false, overscroll: false),
                            child: SingleChildScrollView(
                              controller: _strip,
                              physics: const ClampingScrollPhysics(),
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(end: _moving ? 1.0 : 0.0),
                                duration:
                                    reduceMotion(context)
                                        ? Duration.zero
                                        : const Duration(milliseconds: 180),
                                curve: Curves.easeOutCubic,
                                builder:
                                    (context, grown, _) => CustomPaint(
                                      size: Size(PartyScrubber.width, _length),
                                      painter: ScrubberPainter(
                                        colors: widget.colors,
                                        starts: _starts,
                                        marks: marks,
                                        view: view,
                                        grown: grown,
                                        ink: scheme.onSurface,
                                        paper: scheme.surface,
                                      ),
                                    ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (_touching || _scrubbing) _readout(context, marks),
              ],
            );
          },
        );
      },
    );
  }

  /// Beside the finger while it is on the strip: the section, speaker and time
  /// there, with the marks either side so there is something to aim at.
  Widget _readout(BuildContext context, List<ReaderSection> marks) {
    final scheme = Theme.of(context).colorScheme;
    final height = _height;
    final at = _rowAt((_offset + _fingerY.clamp(0.0, height)));
    final current = _sectionAt(at);
    final section = current < 0 ? null : widget.sections[current];
    final row = section?.row ?? 0;
    final before = marks.where((m) => m.row < row).lastOrNull;
    final after = marks.where((m) => m.row > at && m.row != row).firstOrNull;
    final detail = widget.detailFor(
      math.min(at.floor(), widget.colors.length - 1),
    );
    final ink = scheme.onInverseSurface;
    Widget neighbour(ReaderSection? mark) => SizedBox(
      height: 18,
      child: Text(
        mark?.title ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 12),
      ),
    );
    const tall = 140.0;
    return Positioned(
      right: PartyScrubber.width - 4,
      top: (_fingerY - tall / 2).clamp(0.0, math.max(0.0, height - tall)),
      width: math.min(260, MediaQuery.sizeOf(context).width - 80),
      height: tall,
      child: IgnorePointer(
        child: Center(
          child: Material(
            color: scheme.inverseSurface,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    neighbour(before),
                    const SizedBox(height: 4),
                    if (section != null)
                      Text(
                        section.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: 15,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    if (detail.isNotEmpty)
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: ink, fontSize: 13),
                      ),
                    const SizedBox(height: 4),
                    neighbour(after),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

@visibleForTesting
class ScrubberPainter extends CustomPainter {
  final List<Color> colors;
  final List<double> starts;
  final List<ReaderSection> marks;
  final ScrubView view;

  /// From 0, slim at rest, to 1.
  final double grown;
  final Color ink;
  final Color paper;

  ScrubberPainter({
    required this.colors,
    required this.starts,
    required this.marks,
    required this.view,
    required this.grown,
    required this.ink,
    required this.paper,
  });

  static const double _right = 6;

  double get barWidth =>
      PartyScrubber.restWidth +
      (PartyScrubber.activeWidth - PartyScrubber.restWidth) * grown;

  @override
  void paint(Canvas canvas, Size size) {
    if (colors.isEmpty || starts.length != colors.length + 1) return;
    final total = starts.last;
    // Before any row is measured there is nothing worth drawing.
    if (total <= 0 || size.height < 2) return;
    final width = barWidth;
    final left = size.width - _right - width;
    double yOf(double row) => fractionOfRow(starts, row) * size.height;

    // A long debate's strip is mostly off screen.
    final seen = canvas.getLocalClipBounds();
    final first = rowAtFraction(
      starts,
      seen.top / size.height,
    ).floor().clamp(0, colors.length - 1);
    final paint = Paint();
    for (var i = first; i < colors.length; i++) {
      final top = starts[i] / total * size.height;
      if (top > seen.bottom) break;
      final full = (starts[i + 1] - starts[i]) / total * size.height;
      final height = math.max(1.0, full - math.min(2.0, full * 0.3));
      paint.color = colors[i];
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, width, height),
          const Radius.circular(2),
        ),
        paint,
      );
    }

    // Marks stand out to the left of the bar, and cut across it.
    final reach = 4 + 3 * grown;
    for (final mark in marks) {
      final y = yOf(mark.row.toDouble()).clamp(1.0, size.height - 1);
      if (y < seen.top - 4 || y > seen.bottom + 4) continue;
      canvas.drawRect(
        Rect.fromLTWH(left, y - 1, width, 2),
        Paint()..color = paper,
      );
      final vote = mark.kind == SectionKind.division;
      canvas.drawRect(
        vote
            ? Rect.fromLTWH(left - reach - 1, y - 3, 6, 6)
            : Rect.fromLTWH(left - reach, y - 1, reach, 2),
        Paint()..color = ink,
      );
    }

    // What is on the page now.
    final top = yOf(view.top);
    final shape = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        left - 2,
        top,
        width + 4,
        math.max(8, yOf(view.bottom) - top),
      ),
      const Radius.circular(3),
    );
    canvas
      ..drawRRect(shape, Paint()..color = ink.withValues(alpha: 0.14))
      ..drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 + 0.5 * grown
          ..color = ink,
      );
  }

  @override
  bool shouldRepaint(ScrubberPainter old) =>
      old.view != view ||
      old.grown != grown ||
      old.ink != ink ||
      old.paper != paper ||
      !listEquals(old.marks, marks) ||
      !listEquals(old.colors, colors) ||
      !listEquals(old.starts, starts);
}
