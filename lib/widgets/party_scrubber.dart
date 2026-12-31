import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/reader_extents.dart';
import '../utils/reader_sections.dart';
import 'common/motion.dart';

/// Which rows of the transcript are on screen, as row positions: 3.5 is half
/// way down row 3.
typedef ScrubView = ({double top, double bottom});

/// The bar down the right of the transcript: the whole debate at once, drawn to
/// scale, one party-coloured stretch per speech, with a mark where each subject,
/// question and vote starts. It is slim until touched or the page is scrolling.
/// Drag it to move, catching lightly on the marks; tap a mark to go to it.
class PartyScrubber extends StatefulWidget {
  final List<Color> colors;

  /// Where each row begins and the last one ends, in any unit: one more entry
  /// than [colors].
  final List<double> starts;

  final List<ReaderSection> sections;

  final ValueListenable<ScrubView> view;

  /// True while the page is being scrolled.
  final ValueListenable<bool> scrolling;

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
    required this.detailFor,
    required this.onScrub,
    required this.onJump,
  });

  /// Width of the touch area; the bar itself is thinner.
  static const double width = 44;

  static const double restWidth = 6;
  static const double activeWidth = 16;

  /// Smallest handle that can still be grabbed.
  static const double minHandle = 48;

  /// How near the finger must be, on the bar, to catch on a mark.
  static const double snap = 6;

  /// How near a tap must be to a mark to mean it.
  static const double tapReach = 18;

  @override
  State<PartyScrubber> createState() => _PartyScrubberState();
}

class _PartyScrubberState extends State<PartyScrubber> {
  /// Where on the handle the finger took hold; null when not dragging.
  double? _grip;
  double _dragY = 0;

  /// The row position the finger is on, and the mark it has caught on.
  double _at = 0;
  int? _caught;

  /// How much of the whole the screen showed when the drag began.
  double _extent = 0;

  /// The layout the bar is drawn from. Rows are measured as they come on
  /// screen, so this is held still while the reader is moving.
  late List<double> _starts = widget.starts;

  List<ReaderSection> _marks = const [];
  Object? _marksFor;

  bool get _moving => _grip != null || widget.scrolling.value;

  @override
  void initState() {
    super.initState();
    widget.scrolling.addListener(_settle);
  }

  @override
  void didUpdateWidget(PartyScrubber old) {
    super.didUpdateWidget(old);
    if (old.scrolling != widget.scrolling) {
      old.scrolling.removeListener(_settle);
      widget.scrolling.addListener(_settle);
    }
    if (!_moving || widget.starts.length != _starts.length) {
      _starts = widget.starts;
    }
  }

  @override
  void dispose() {
    widget.scrolling.removeListener(_settle);
    super.dispose();
  }

  /// Takes up the latest measurements once nothing is moving.
  void _settle() {
    if (!mounted) return;
    setState(() {
      if (!_moving) _starts = widget.starts;
    });
  }

  /// The marks there is room for on a bar [height] tall.
  List<ReaderSection> _marksOn(double height) {
    final key = (widget.sections, _starts, height);
    if (key != _marksFor) {
      _marksFor = key;
      _marks = thinSections(
        widget.sections,
        at: (s) => fractionOfRow(_starts, s.row.toDouble()),
        height: height,
      );
    }
    return _marks;
  }

  double _extentOf(ScrubView view) =>
      (fractionOfRow(_starts, view.bottom) - fractionOfRow(_starts, view.top))
          .clamp(0.0, 1.0);

  void _start(double y, double height) {
    final view = widget.view.value;
    _extent = _extentOf(view);
    _at = view.top;
    // A mark already under the handle has been caught: no buzz for holding it.
    _caught =
        _markNear(
          fractionOfRow(_starts, view.top),
          height,
          PartyScrubber.snap,
        )?.row;
    final (top, size) = _handle(_starts, view, height);
    // Taking hold of the handle leaves it where it is; anywhere else brings
    // its middle to the finger.
    _grip = y >= top && y <= top + size ? y - top : size / 2;
    _scrubTo(y, height);
  }

  void _scrubTo(double y, double height) {
    final grip = _grip;
    if (grip == null || widget.colors.isEmpty || height <= 0) return;
    final size = _handleSize(_extent, height);
    final room = height - size;
    final at = room <= 0 ? 0.0 : ((y - grip) / room).clamp(0.0, 1.0);
    final fraction = at * math.max(0.0, 1 - _extent);

    final mark = _markNear(fraction, height, PartyScrubber.snap);
    setState(() {
      _dragY = y.clamp(0.0, height);
      _at = mark?.row.toDouble() ?? rowAtFraction(_starts, fraction);
    });
    if (mark == null) {
      _caught = null;
      widget.onScrub(_at);
    } else if (mark.row != _caught) {
      _caught = mark.row;
      HapticFeedback.selectionClick();
      widget.onJump(mark.row);
    }
  }

  void _end() {
    if (_grip == null) return;
    _grip = null;
    _caught = null;
    _settle();
  }

  /// The drawn mark within [reach] of [fraction] of the way down, if any.
  ReaderSection? _markNear(double fraction, double height, double reach) {
    ReaderSection? mark;
    var nearest = reach;
    for (final section in _marksOn(height)) {
      final gap =
          (fractionOfRow(_starts, section.row.toDouble()) - fraction).abs() *
          height;
      if (gap <= nearest) {
        nearest = gap;
        mark = section;
      }
    }
    return mark;
  }

  void _tap(double y, double height) {
    final mark = _markNear(y / height, height, PartyScrubber.tapReach);
    if (mark != null) {
      HapticFeedback.selectionClick();
      widget.onJump(mark.row);
    } else {
      _start(y, height);
      _end();
    }
  }

  void _step(int pages) {
    final view = widget.view.value;
    final top = fractionOfRow(_starts, view.top);
    widget.onScrub(rowAtFraction(_starts, top + pages * _extentOf(view)));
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
        final height = constraints.maxHeight;
        final marks = _marksOn(height);
        return ValueListenableBuilder<ScrubView>(
          valueListenable: widget.view,
          builder: (context, view, _) {
            // Nothing to move through: no bar.
            if (view.top <= 0.001 &&
                view.bottom >= widget.colors.length - 0.01) {
              return const SizedBox.shrink();
            }
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Semantics(
                  slider: true,
                  label: 'Position in debate',
                  onIncrease: () => _step(1),
                  onDecrease: () => _step(-1),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => _tap(d.localPosition.dy, height),
                    onVerticalDragDown: (d) => _dragY = d.localPosition.dy,
                    // From where the finger went down, not where the drag was
                    // recognised, or the handle would lag by the touch slop.
                    onVerticalDragStart: (d) => _start(_dragY, height),
                    onVerticalDragUpdate:
                        (d) => _scrubTo(d.localPosition.dy, height),
                    onVerticalDragEnd: (_) => _end(),
                    onVerticalDragCancel: _end,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: _moving ? 1.0 : 0.0),
                      duration:
                          reduceMotion(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      builder:
                          (context, grown, _) => CustomPaint(
                            size: Size(PartyScrubber.width, height),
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
                if (_grip != null) _readout(context, height, marks),
              ],
            );
          },
        );
      },
    );
  }

  /// Beside the finger while dragging: the section, speaker and time there,
  /// with the marks either side so there is something to aim at.
  Widget _readout(
    BuildContext context,
    double height,
    List<ReaderSection> marks,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final current = _sectionAt(_at);
    final section = current < 0 ? null : widget.sections[current];
    final row = section?.row ?? 0;
    final before = marks.where((m) => m.row < row).lastOrNull;
    final after = marks.where((m) => m.row > _at && m.row != row).firstOrNull;
    final detail = widget.detailFor(_at.floor());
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
      top: (_dragY - tall / 2).clamp(0.0, math.max(0.0, height - tall)),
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

double _handleSize(double extent, double height) =>
    math.min(height, math.max(PartyScrubber.minHandle, extent * height));

/// The handle's top and height on a bar [height] tall.
(double, double) _handle(List<double> starts, ScrubView view, double height) {
  final top = fractionOfRow(starts, view.top);
  final extent = (fractionOfRow(starts, view.bottom) - top).clamp(0.0, 1.0);
  final size = _handleSize(extent, height);
  final travel = 1 - extent;
  final at = travel <= 0 ? 0.0 : (top / travel).clamp(0.0, 1.0);
  return (at * (height - size), size);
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
    if (total <= 0) return;
    final width = barWidth;
    final left = size.width - _right - width;
    // Long debates have more speeches than room for gaps between them.
    final gap = math.min(1.5, size.height / colors.length * 0.3);
    final paint = Paint();
    for (var i = 0; i < colors.length; i++) {
      final top = starts[i] / total * size.height;
      final height = math.max(
        0.5,
        (starts[i + 1] - starts[i]) / total * size.height - gap,
      );
      paint.color = colors[i];
      canvas.drawRect(Rect.fromLTWH(left, top, width, height), paint);
    }

    // Marks stand out to the left of the bar, and cut across it.
    final reach = 4 + 3 * grown;
    for (final mark in marks) {
      final y = (fractionOfRow(starts, mark.row.toDouble()) * size.height)
          .clamp(1.0, size.height - 1);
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

    final (top, height) = _handle(starts, view, size.height);
    final shape = RRect.fromRectAndRadius(
      Rect.fromLTWH(left - 2, top, width + 4, height),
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
