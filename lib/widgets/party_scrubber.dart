import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Which part of the transcript is on screen, as fractions of its full height.
typedef ScrubView = ({double top, double extent});

/// The bar down the right of the transcript: the whole debate at once, drawn to
/// scale, one party-coloured stretch per speech. The handle covers the part on
/// screen. Drag it, or tap elsewhere to go there; while dragging it names the
/// speaker being passed.
class PartyScrubber extends StatefulWidget {
  final List<Color> colors;

  /// Height of each row, same length as [colors]. Any unit.
  final List<double> weights;

  final ValueListenable<ScrubView> view;

  /// Preview text for a row, e.g. "Lisa Nandy, 09:45".
  final String Function(int index) labelFor;

  /// Asks for the top of the screen to move to this fraction of the height.
  final ValueChanged<double> onScrub;

  const PartyScrubber({
    super.key,
    required this.colors,
    required this.weights,
    required this.view,
    required this.labelFor,
    required this.onScrub,
  });

  /// Width of the touch area; the bar itself is thinner.
  static const double width = 44;

  static const double barWidth = 10;

  /// Smallest handle that can still be grabbed.
  static const double minHandle = 48;

  @override
  State<PartyScrubber> createState() => _PartyScrubberState();
}

/// The handle's top and height on a bar [height] tall.
(double, double) _handle(ScrubView view, double height) {
  final size = math.min(
    height,
    math.max(PartyScrubber.minHandle, view.extent * height),
  );
  final travel = 1 - view.extent;
  final at = travel <= 0 ? 0.0 : (view.top / travel).clamp(0.0, 1.0);
  return (at * (height - size), size);
}

class _PartyScrubberState extends State<PartyScrubber> {
  /// Where on the handle the finger took hold; null when not dragging.
  double? _grip;
  double _dragY = 0;

  /// Cumulative fractions of the bar, one per row plus the closing 1.
  List<double> get _stops {
    final total = widget.weights.fold<double>(0, (a, b) => a + b);
    var sum = 0.0;
    return [
      0,
      for (final weight in widget.weights)
        total <= 0 ? 0 : (sum += weight) / total,
    ];
  }

  int _indexAt(double fraction, List<double> stops) {
    var lo = 0;
    var hi = widget.colors.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (stops[mid] <= fraction) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  void _start(double y, double height) {
    final (top, size) = _handle(widget.view.value, height);
    // Taking hold of the handle leaves it where it is; anywhere else brings
    // its middle to the finger.
    _grip = y >= top && y <= top + size ? y - top : size / 2;
    _scrubTo(y, height);
  }

  void _scrubTo(double y, double height) {
    final grip = _grip;
    if (grip == null || widget.colors.isEmpty || height <= 0) return;
    final view = widget.view.value;
    final (_, size) = _handle(view, height);
    final room = height - size;
    final at = room <= 0 ? 0.0 : ((y - grip) / room).clamp(0.0, 1.0);
    setState(() => _dragY = y.clamp(0.0, height));
    widget.onScrub(at * math.max(0, 1 - view.extent));
  }

  void _end() => setState(() => _grip = null);

  void _step(int pages) {
    final view = widget.view.value;
    widget.onScrub(
      (view.top + pages * view.extent).clamp(0.0, math.max(0, 1 - view.extent)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stops = _stops;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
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
                onTapUp: (d) {
                  _start(d.localPosition.dy, height);
                  _end();
                },
                onVerticalDragDown: (d) => _dragY = d.localPosition.dy,
                // From where the finger went down, not where the drag was
                // recognised, or the handle would lag by the touch slop.
                onVerticalDragStart: (d) => _start(_dragY, height),
                onVerticalDragUpdate:
                    (d) => _scrubTo(d.localPosition.dy, height),
                onVerticalDragEnd: (_) => _end(),
                onVerticalDragCancel: _end,
                child: CustomPaint(
                  size: Size(PartyScrubber.width, height),
                  painter: _ScrubberPainter(
                    colors: widget.colors,
                    stops: stops,
                    view: widget.view,
                    handle: scheme.onSurface,
                  ),
                ),
              ),
            ),
            if (_grip != null && widget.colors.isNotEmpty)
              Positioned(
                right: PartyScrubber.width + 2,
                top: (_dragY - 18).clamp(0.0, math.max(0.0, height - 36)),
                child: IgnorePointer(
                  child: Material(
                    color: scheme.inverseSurface,
                    borderRadius: BorderRadius.circular(8),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 240),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: ValueListenableBuilder<ScrubView>(
                          valueListenable: widget.view,
                          // Whoever is just below the top of the screen.
                          builder: (context, view, _) => Text(
                            widget.labelFor(
                              _indexAt(view.top + view.extent * 0.15, stops),
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: scheme.onInverseSurface,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ScrubberPainter extends CustomPainter {
  final List<Color> colors;
  final List<double> stops;
  final ValueListenable<ScrubView> view;
  final Color handle;

  _ScrubberPainter({
    required this.colors,
    required this.stops,
    required this.view,
    required this.handle,
  }) : super(repaint: view);

  static const double _right = 6;

  @override
  void paint(Canvas canvas, Size size) {
    if (colors.isEmpty) return;
    const width = PartyScrubber.barWidth;
    final left = size.width - _right - width;
    // Long debates have more speeches than room for gaps between them.
    final gap = math.min(2.0, size.height / colors.length * 0.3);
    final paint = Paint();
    for (var i = 0; i < colors.length; i++) {
      final top = stops[i] * size.height;
      final height =
          math.max(0.5, (stops[i + 1] - stops[i]) * size.height - gap);
      paint.color = colors[i];
      canvas.drawRect(Rect.fromLTWH(left, top, width, height), paint);
    }
    final (top, height) = _handle(view.value, size.height);
    final shape = RRect.fromRectAndRadius(
      Rect.fromLTWH(left - 4, top, width + 8, height),
      const Radius.circular(5),
    );
    canvas
      ..drawRRect(shape, Paint()..color = handle.withValues(alpha: 0.14))
      ..drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = handle,
      );
  }

  @override
  bool shouldRepaint(_ScrubberPainter old) =>
      old.view != view ||
      old.handle != handle ||
      !listEquals(old.colors, colors) ||
      !listEquals(old.stops, stops);
}
