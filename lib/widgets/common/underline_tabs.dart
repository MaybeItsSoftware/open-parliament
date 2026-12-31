import 'package:flutter/material.dart';

/// Plain equal-width text tabs with an underline. Every tab fits on screen;
/// long labels shrink rather than being cut off.
///
/// Drive it with [selected] and [onSelected], or use
/// [UnderlineTabs.controlled] alongside a [TabBarView]. Fits `AppBar.bottom`.
class UnderlineTabs extends StatelessWidget implements PreferredSizeWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int>? onSelected;
  final TabController? controller;

  const UnderlineTabs({
    super.key,
    required this.labels,
    required this.selected,
    required ValueChanged<int> this.onSelected,
  }) : controller = null;

  const UnderlineTabs.controlled({
    super.key,
    required this.labels,
    required TabController this.controller,
  }) : selected = 0,
       onSelected = null;

  @override
  Size get preferredSize => const Size.fromHeight(49);

  @override
  Widget build(BuildContext context) {
    final tabs = controller;
    if (tabs == null) return _row(context, selected, onSelected!);
    return AnimatedBuilder(
      animation: tabs,
      builder: (context, _) => _row(context, tabs.index, tabs.animateTo),
    );
  }

  Widget _row(BuildContext context, int current, ValueChanged<int> onTap) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: theme.tabBarTheme.dividerColor ?? scheme.outlineVariant,
            ),
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == current,
                    child: InkWell(
                      onTap: () => onTap(i),
                      child: Container(
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              width: 3,
                              color:
                                  i == current
                                      ? scheme.primary
                                      : Colors.transparent,
                            ),
                          ),
                        ),
                        padding: const EdgeInsets.fromLTRB(2, 3, 2, 0),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            labels[i],
                            maxLines: 1,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color:
                                  i == current
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
