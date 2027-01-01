import 'dart:math' as math;

/// How tall each row of a lazily built list is, so a scrollbar can be
/// proportional to the page. A row's height is measured once it has been on
/// screen; until then it is an estimate, corrected by how far out the
/// estimates have been for the rows already seen.
class ReaderExtents {
  final List<double> _estimates;
  final Map<int, double> _measured = {};
  List<double>? _starts;

  ReaderExtents(this._estimates);

  int get length => _estimates.length;

  void measure(int index, double height) {
    if (index < 0 || index >= length || height <= 0) return;
    final old = _measured[index];
    if (old != null && (old - height).abs() < 0.5) return;
    _measured[index] = height;
    _starts = null;
  }

  /// Where each row begins, followed by where the last one ends.
  List<double> get starts => _starts ??= _layOut();

  List<double> _layOut() {
    var seen = 0.0, guessed = 0.0;
    _measured.forEach((index, height) {
      seen += height;
      guessed += _estimates[index];
    });
    final correction = guessed > 0 ? seen / guessed : 1.0;
    var at = 0.0;
    return [
      0,
      for (var i = 0; i < length; i++)
        at += _measured[i] ?? _estimates[i] * correction,
    ];
  }

  double get total => starts.last;

  /// The row at [offset] from the top, and how far into it that is.
  (int, double) locate(double offset) {
    if (length == 0) return (0, 0);
    final at = starts;
    var lo = 0, hi = length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (at[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return (lo, math.max(0, offset - at[lo]));
  }
}

/// A place in the list as a row position (3.5 is half way down row 3) turned
/// into a fraction of the whole height, given [starts] as laid out above.
double fractionOfRow(List<double> starts, double position) {
  final rows = starts.length - 1;
  if (rows <= 0 || starts.last <= 0) return 0;
  final at = position.clamp(0.0, rows.toDouble());
  final row = math.min(at.floor(), rows - 1);
  return (starts[row] + (at - row) * (starts[row + 1] - starts[row])) /
      starts.last;
}

/// The opposite of [fractionOfRow].
double rowAtFraction(List<double> starts, double fraction) {
  final rows = starts.length - 1;
  if (rows <= 0 || starts.last <= 0) return 0;
  final offset = fraction.clamp(0.0, 1.0) * starts.last;
  var lo = 0, hi = rows - 1;
  while (lo < hi) {
    final mid = (lo + hi + 1) ~/ 2;
    if (starts[mid] <= offset) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  final height = starts[lo + 1] - starts[lo];
  return lo + (height <= 0 ? 0 : ((offset - starts[lo]) / height).clamp(0, 1));
}
