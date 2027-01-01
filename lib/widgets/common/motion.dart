import 'package:flutter/material.dart';

/// The app's motion: short, decelerating, and off when the system asks.
const Duration motionDuration = Duration(milliseconds: 220);
const Curve motionCurve = Curves.easeOutCubic;

/// Android reports "remove animations" one way and iOS "reduce motion" another.
bool reduceMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    View.of(context).platformDispatcher.accessibilityFeatures.reduceMotion;

/// Brings [child] in each time [index] changes, without rebuilding it, so an
/// [IndexedStack] inside keeps every tab's state and scroll position.
///
/// Peer destinations (the bottom bar) rise through a fade. In-page tabs pass
/// [sideways] and arrive from the side their tab is on.
class TabTransition extends StatefulWidget {
  final int index;
  final bool sideways;
  final Widget child;

  const TabTransition({
    super.key,
    required this.index,
    required this.child,
    this.sideways = false,
  });

  @override
  State<TabTransition> createState() => _TabTransitionState();
}

class _TabTransitionState extends State<TabTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: motionDuration,
    value: 1,
  );
  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _controller,
    curve: motionCurve,
  );
  double _direction = 1;

  @override
  void didUpdateWidget(TabTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;
    _direction = widget.index > oldWidget.index ? 1 : -1;
    if (reduceMotion(context)) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offset =
        widget.sideways
            ? Offset(0.04 * _direction, 0)
            : const Offset(0, 0.012);
    return FadeTransition(
      opacity: _curved,
      child: SlideTransition(
        position: Tween(begin: offset, end: Offset.zero).animate(_curved),
        child: widget.child,
      ),
    );
  }
}

/// Marks a list's first appearance. [SettleIn] items built in the scope's
/// first frame animate; anything built later, by scrolling or by a rebuild,
/// is simply there. Give it a new key to settle new content.
class SettleScope extends StatefulWidget {
  final Widget child;

  const SettleScope({super.key, required this.child});

  @override
  State<SettleScope> createState() => _SettleScopeState();
}

class _SettleScopeState extends State<SettleScope> {
  bool _arriving = true;

  @override
  void initState() {
    super.initState();
    // Lazy lists build their items during layout, still inside this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => _arriving = false);
  }

  @override
  Widget build(BuildContext context) =>
      _SettleMarker(state: this, child: widget.child);
}

class _SettleMarker extends InheritedWidget {
  final _SettleScopeState state;

  const _SettleMarker({required this.state, required super.child});

  @override
  bool updateShouldNotify(_SettleMarker oldWidget) => false;
}

/// A list item that rises into place when its [SettleScope] first appears,
/// each a beat after the one above.
class SettleIn extends StatefulWidget {
  final int index;
  final Widget child;

  const SettleIn({super.key, required this.index, required this.child});

  @override
  State<SettleIn> createState() => _SettleInState();
}

class _SettleInState extends State<SettleIn>
    with SingleTickerProviderStateMixin {
  static const _step = 28;

  /// Past about a screenful, items share the last delay.
  static const _maxSteps = 7;

  AnimationController? _controller;
  Animation<double>? _progress;
  bool _decided = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_decided) return;
    _decided = true;
    final scope =
        context.getInheritedWidgetOfExactType<_SettleMarker>()?.state;
    if (scope == null || !scope._arriving || reduceMotion(context)) return;

    final delay = _step * widget.index.clamp(0, _maxSteps);
    final total = motionDuration.inMilliseconds + delay;
    final controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: total),
    );
    _controller = controller;
    _progress = controller.drive(
      CurveTween(curve: Interval(delay / total, 1, curve: motionCurve)),
    );
    controller.forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    if (progress == null) return widget.child;
    return FadeTransition(
      opacity: progress,
      child: AnimatedBuilder(
        animation: progress,
        builder:
            (context, child) => Transform.translate(
              offset: Offset(0, 12 * (1 - progress.value)),
              child: child,
            ),
        child: widget.child,
      ),
    );
  }
}

/// A header that tucks away while reading down a list and comes back on the
/// first scroll up.
class CollapsingHeader extends StatelessWidget {
  final bool collapsed;
  final Widget child;

  const CollapsingHeader({
    super.key,
    required this.collapsed,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      excluding: collapsed,
      child: ClipRect(
        child: AnimatedAlign(
          alignment: Alignment.bottomCenter,
          heightFactor: collapsed ? 0 : 1,
          duration: reduceMotion(context) ? Duration.zero : motionDuration,
          curve: motionCurve,
          child: child,
        ),
      ),
    );
  }
}
