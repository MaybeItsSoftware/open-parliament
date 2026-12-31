import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Thin bar down the right of the transcript: the whole debate at once, one
/// party-coloured stretch per speech. Tap or drag to move; while dragging it
/// names the speaker under the finger.
class PartyScrubber extends StatefulWidget {
  final List<Color> colors;

  /// Relative height of each speech, same length as [colors].
  final List<double> weights;

  /// Index of the speech at the top of the transcript.
  final ValueListenable<int> current;

  /// Preview text for a speech, e.g. "Lisa Nandy, 09:45".
  final String Function(int index) labelFor;
  final ValueChanged<int> onScrub;

  const PartyScrubber({
    super.key,
    required this.colors,
    required this.weights,
    required this.current,
    required this.labelFor,
    required this.onScrub,
  });

  /// Width of the touch area; the bar itself is much thinner.
  static const double width = 28;

  @override
  State<PartyScrubber> createState() => _PartyScrubberState();
}

class _PartyScrubberState extends State<PartyScrubber> {
  int? _dragIndex;
  double _dragY = 0;

  /// Cumulative fractions of the bar, one per speech plus the closing 1.
  List<double> get _stops {
    final total = widget.weights.fold<double>(0, (a, b) => a + b);
    final stops = <double>[0];
    var sum = 0.0;
    for (final weight in widget.weights) {
      sum += weight;
      stops.add(total <= 0 ? 0 : sum / total);
    }
    return stops;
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

  void _scrubTo(double y, double height, List<double> stops) {
    if (widget.colors.isEmpty || height <= 0) return;
    final index = _indexAt((y / height).clamp(0.0, 1.0), stops);
    final changed = index != _dragIndex;
    setState(() {
      _dragIndex = index;
      _dragY = y.clamp(0.0, height);
    });
    if (changed) widget.onScrub(index);
  }

  void _end() => setState(() => _dragIndex = null);

  void _step(int by) {
    final last = widget.colors.length - 1;
    if (last < 0) return;
    widget.onScrub((widget.current.value + by).clamp(0, last));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stops = _stops;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final drag = _dragIndex;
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
                  _scrubTo(d.localPosition.dy, height, stops);
                  _end();
                },
                onVerticalDragStart:
                    (d) => _scrubTo(d.localPosition.dy, height, stops),
                onVerticalDragUpdate:
                    (d) => _scrubTo(d.localPosition.dy, height, stops),
                onVerticalDragEnd: (_) => _end(),
                onVerticalDragCancel: _end,
                child: ValueListenableBuilder<int>(
                  valueListenable: widget.current,
                  builder:
                      (context, current, _) => CustomPaint(
                        size: Size(PartyScrubber.width, height),
                        painter: _ScrubberPainter(
                          colors: widget.colors,
                          stops: stops,
                          current: drag ?? current,
                          handle: scheme.onSurface,
                        ),
                      ),
                ),
              ),
            ),
            if (drag != null && drag < widget.colors.length)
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
                        child: Text(
                          widget.labelFor(drag),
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
          ],
        );
      },
    );
  }
}

class _ScrubberPainter extends CustomPainter {
  final List<Color> colors;
  final List<double> stops;
  final int current;
  final Color handle;

  const _ScrubberPainter({
    required this.colors,
    required this.stops,
    required this.current,
    required this.handle,
  });

  static const double _barWidth = 6;
  static const double _right = 9;

  @override
  void paint(Canvas canvas, Size size) {
    if (colors.isEmpty) return;
    final left = size.width - _right - _barWidth;
    // Long debates have more speeches than room for gaps between them.
    final gap = math.min(2.0, size.height / colors.length * 0.3);
    final paint = Paint();
    for (var i = 0; i < colors.length; i++) {
      final top = stops[i] * size.height;
      final height = math.max(0.5, (stops[i + 1] - stops[i]) * size.height - gap);
      paint.color = colors[i];
      canvas.drawRect(Rect.fromLTWH(left, top, _barWidth, height), paint);
    }
    if (current < 0 || current >= colors.length) return;
    final top = stops[current] * size.height;
    final height = math.max(20.0, (stops[current + 1] - stops[current]) * size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          left - 4,
          math.min(top, size.height - height),
          _barWidth + 8,
          height,
        ),
        const Radius.circular(4),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = handle,
    );
  }

  @override
  bool shouldRepaint(_ScrubberPainter old) =>
      old.current != current ||
      old.handle != handle ||
      !listEquals(old.colors, colors) ||
      !listEquals(old.stops, stops);
}
