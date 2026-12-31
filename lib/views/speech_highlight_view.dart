import 'package:flutter/material.dart';

import '../models/saved_speech.dart';
import '../utils/speech_share.dart';
import '../widgets/common/screen_app_bar.dart';
import '../widgets/speech_actions_sheet.dart';

/// The whole speech as one selectable text, so a highlighted section can run
/// across paragraphs.
class SpeechHighlightView extends StatefulWidget {
  final SavedSpeech speech;

  /// Said once on arrival, when the person was sent here to shorten a quote.
  final String? notice;

  const SpeechHighlightView({super.key, required this.speech, this.notice});

  @override
  State<SpeechHighlightView> createState() => _SpeechHighlightViewState();
}

class _SpeechHighlightViewState extends State<SpeechHighlightView> {
  TextSelection _selection = const TextSelection.collapsed(offset: 0);

  String get _excerpt => _selection.isValid && !_selection.isCollapsed
      ? excerptOf(widget.speech.speechText, _selection.start, _selection.end)
      : '';

  void _send() {
    final excerpt = _excerpt;
    if (excerpt.isEmpty) return;
    showSpeechActionsSheet(
      context,
      speech: widget.speech.part(
        id: '${widget.speech.speechId}#${_selection.start}-${_selection.end}',
        text: excerpt,
      ),
      canHighlight: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: const ScreenAppBar(title: 'Highlight a section'),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.notice != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(widget.notice!, style: theme.textTheme.bodyMedium),
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                child: SizedBox(
                  width: double.infinity,
                  child: SelectableText(
                    widget.speech.speechText,
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.55),
                    onSelectionChanged: (selection, _) =>
                        setState(() => _selection = selection),
                    // The system's own Copy would drop who said it, so the
                    // toolbar offers the same choices as the button below.
                    contextMenuBuilder: (context, editable) =>
                        AdaptiveTextSelectionToolbar.buttonItems(
                      anchors: editable.contextMenuAnchors,
                      buttonItems: [
                        ContextMenuButtonItem(
                          label: 'Send',
                          onPressed: () {
                            editable.hideToolbar();
                            _send();
                          },
                        ),
                        ContextMenuButtonItem(
                          type: ContextMenuButtonType.selectAll,
                          onPressed: () => editable
                              .selectAll(SelectionChangedCause.toolbar),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _excerpt.isEmpty ? null : _send,
                  child: Text(
                    _excerpt.isEmpty
                        ? 'Press and hold the text to highlight'
                        : 'Send highlighted section',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
