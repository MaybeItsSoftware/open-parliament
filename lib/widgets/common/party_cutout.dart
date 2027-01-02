import 'package:flutter/material.dart';

import '../person_avatar.dart';
import 'cutout_index.dart';

/// A member's greyscale cutout portrait backed by a scissor-cut shape in
/// [colour]. Members without a cutout get a plain round portrait.
///
/// Give it a bounded width and/or height; it scales according to [fit].
class PartyCutout extends StatelessWidget {
  final int memberId;
  final Color colour;
  final BoxFit fit;
  final Alignment alignment;

  /// Picks an extra photo, see [MemberCutout.image]. Null is the main portrait.
  final int? variant;

  /// Used only by the round fallback.
  final String? imageUrl;

  /// Caps the round fallback and places it, where filling the space would cover
  /// what is behind. Defaults to filling it at [alignment].
  final double? fallbackSize;
  final Alignment? fallbackAlignment;
  final String name;

  const PartyCutout({
    super.key,
    required this.memberId,
    required this.colour,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.bottomCenter,
    this.variant,
    this.imageUrl,
    this.fallbackSize,
    this.fallbackAlignment,
    this.name = '',
  });

  @override
  Widget build(BuildContext context) {
    final bundle = DefaultAssetBundle.of(context);
    return FutureBuilder<CutoutIndex>(
      future: CutoutIndex.load(bundle),
      initialData: CutoutIndex.peek(bundle),
      builder: (context, snapshot) {
        final index = snapshot.data;
        // Stay blank while loading so the fallback doesn't flash up first.
        if (index == null) return const SizedBox.shrink();
        final cutout = index.members[memberId]?.image(variant);
        return Semantics(
          image: true,
          label: name.isEmpty ? null : name,
          excludeSemantics: true,
          child: cutout == null ? _fallback() : _cutout(cutout),
        );
      },
    );
  }

  Widget _cutout(CutoutImage cutout) {
    final frame = cutout.frame;
    return FittedBox(
      fit: fit,
      alignment: alignment,
      clipBehavior: Clip.hardEdge,
      child: SizedBox.fromSize(
        size: frame.size,
        child: ClipRect(
          child: CustomPaint(
            painter: CutoutOutlinePainter(
              outline: cutout.outline,
              origin: frame.topLeft,
              colour: colour,
            ),
            child: Stack(
              children: [
                Positioned(
                  left: -frame.left,
                  top: -frame.top,
                  width: cutout.size.width,
                  height: cutout.size.height,
                  child: Image.asset(
                    cutout.asset,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _fallback() {
    return LayoutBuilder(
      builder: (context, constraints) {
        var side = constraints.biggest.shortestSide;
        if (!side.isFinite) side = 40;
        final cap = fallbackSize;
        if (cap != null && cap < side) side = cap;
        return Align(
          alignment: fallbackAlignment ?? alignment,
          widthFactor: constraints.hasBoundedWidth ? null : 1,
          heightFactor: constraints.hasBoundedHeight ? null : 1,
          child: PersonAvatar(
            imageUrl: imageUrl,
            name: name,
            color: colour,
            size: side,
          ),
        );
      },
    );
  }
}

/// Fills the scissor-cut polygon, shifted so [origin] is the top left.
class CutoutOutlinePainter extends CustomPainter {
  final List<Offset> outline;
  final Offset origin;
  final Color colour;

  const CutoutOutlinePainter({
    required this.outline,
    required this.origin,
    required this.colour,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (outline.isEmpty) return;
    final path =
        Path()..addPolygon([for (final p in outline) p - origin], true);
    canvas.drawPath(path, Paint()..color = colour);
  }

  @override
  bool shouldRepaint(CutoutOutlinePainter old) =>
      old.colour != colour ||
      old.origin != origin ||
      old.outline != outline;
}
