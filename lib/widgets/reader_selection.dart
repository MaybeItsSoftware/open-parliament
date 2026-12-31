import 'dart:math' as math;

import 'package:flutter/material.dart';

/// What is selected in one row of the reader: the words, and where they start
/// in the piece of text they came from (when it is a single piece).
typedef RowSelection = ({int row, String text, int? start});

/// Knows which rows of the transcript the selection passes through, so what is
/// shared can say who spoke it. The platform's selection only reports one run
/// of characters.
class ReaderSelection {
  final Set<_RowDelegate> _rows = {};

  /// Selected rows, top to bottom.
  List<RowSelection> get selected {
    final found = [
      for (final row in _rows)
        if (row.selection case final selection?) selection,
    ];
    return found..sort((a, b) => a.row.compareTo(b.row));
  }
}

/// A row of the transcript whose text can be selected along with its
/// neighbours'. Wrap anything that is not the speaker's words in
/// [SelectionContainer.disabled].
class SelectableRow extends StatefulWidget {
  final ReaderSelection selection;
  final int row;
  final Widget child;

  const SelectableRow({
    super.key,
    required this.selection,
    required this.row,
    required this.child,
  });

  @override
  State<SelectableRow> createState() => _SelectableRowState();
}

class _SelectableRowState extends State<SelectableRow> {
  late final _RowDelegate _delegate = _RowDelegate(widget.row);

  @override
  void initState() {
    super.initState();
    widget.selection._rows.add(_delegate);
  }

  @override
  void didUpdateWidget(SelectableRow old) {
    super.didUpdateWidget(old);
    _delegate.row = widget.row;
  }

  @override
  void dispose() {
    widget.selection._rows.remove(_delegate);
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SelectionContainer(delegate: _delegate, child: widget.child);
}

class _RowDelegate extends StaticSelectionContainerDelegate {
  int row;

  _RowDelegate(this.row);

  RowSelection? get selection {
    final pieces = <String>[];
    int? start;
    for (final selectable in selectables) {
      final text = selectable.getSelectedContent()?.plainText ?? '';
      if (text.trim().isEmpty) continue;
      final range = selectable.getSelection();
      start = pieces.isEmpty && range != null
          ? math.min(range.startOffset, range.endOffset)
          : null;
      pieces.add(text);
    }
    if (pieces.isEmpty) return null;
    return (row: row, text: pieces.join('\n'), start: start);
  }
}

/// Saved highlights within one row, for the text widgets under it to mark.
class SavedMarks extends InheritedWidget {
  /// The words the [ranges] refer to.
  final String text;
  final List<TextRange> ranges;

  const SavedMarks({
    super.key,
    required this.text,
    required this.ranges,
    required super.child,
  });

  /// The ranges to mark in [shown], if it is the text they belong to.
  static List<TextRange> of(BuildContext context, String shown) {
    final marks = context.dependOnInheritedWidgetOfExactType<SavedMarks>();
    if (marks == null || shown.trim() != marks.text.trim()) return const [];
    return marks.ranges;
  }

  @override
  bool updateShouldNotify(SavedMarks old) =>
      old.text != text || !_same(old.ranges, ranges);

  static bool _same(List<TextRange> a, List<TextRange> b) =>
      a.length == b.length &&
      Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);
}
