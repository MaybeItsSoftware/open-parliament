import 'package:flutter/material.dart';

/// Plain screen title bar: left-aligned, flat, title up to two lines.
/// Colours and type come from the app's [AppBarTheme].
class ScreenAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;

  const ScreenAppBar({
    super.key,
    required this.title,
    this.actions,
    this.bottom,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
      actions: actions,
      bottom: bottom,
    );
  }
}
