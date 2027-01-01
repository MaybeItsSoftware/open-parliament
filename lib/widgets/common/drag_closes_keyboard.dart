import 'package:flutter/material.dart';

/// Puts the keyboard away as soon as the list inside is dragged, including a
/// list too short to scroll, which [ScrollViewKeyboardDismissBehavior.onDrag]
/// misses on Android.
class DragClosesKeyboard extends StatelessWidget {
  final Widget child;

  const DragClosesKeyboard({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollStartNotification>(
      onNotification: (notification) {
        if (notification.dragDetails != null) {
          FocusManager.instance.primaryFocus?.unfocus();
        }
        return false;
      },
      child: child,
    );
  }
}
