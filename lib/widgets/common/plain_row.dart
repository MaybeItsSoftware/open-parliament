import 'package:flutter/material.dart';

/// A flat list row: optional leading widget, title, detail, trailing widget
/// and a divider underneath.
class PlainRow extends StatelessWidget {
  final String title;
  final String? detail;
  final Widget? leading;
  final Widget? trailing;

  /// Extra content under [detail], such as a party share bar.
  final Widget? below;

  /// Aligns [leading] with the first line, as for [RowTime].
  final bool leadingAtTop;
  final bool divider;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const PlainRow({
    super.key,
    required this.title,
    this.detail,
    this.leading,
    this.trailing,
    this.below,
    this.leadingAtTop = false,
    this.divider = true,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final detailText = detail;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration:
            divider
                ? BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: scheme.outlineVariant),
                  ),
                )
                : null,
        child: Row(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment:
                    leadingAtTop
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 12)],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                            letterSpacing: 0,
                          ),
                        ),
                        if (detailText != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              detailText,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12.5,
                                height: 1.35,
                                letterSpacing: 0,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        if (below != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: below,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              IconTheme.merge(
                data: IconThemeData(color: scheme.outline),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                  child: trailing!,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The narrow time column used as a [PlainRow.leading] (with `leadingAtTop`).
class RowTime extends StatelessWidget {
  final String time;

  const RowTime(this.time, {super.key});

  /// The column's usual width.
  static const double minWidth = 38;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      // A minimum, so large text widens the column instead of wrapping.
      constraints: const BoxConstraints(minWidth: minWidth),
      child: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          time,
          style: TextStyle(
            fontSize: 12.5,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
