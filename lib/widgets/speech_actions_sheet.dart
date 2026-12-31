import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/saved_speech.dart';
import '../services/saved_speeches_service.dart';
import '../utils/quote_image.dart';
import '../utils/speech_share.dart';
import '../views/quote_image_view.dart';
import '../views/speech_highlight_view.dart';

/// Bottom sheet for saving or sending a speech. [speech] is the whole of it;
/// [paragraph], when the speech has more than one, is the one pressed. The
/// person can send either, or highlight any section instead.
///
/// The sheet stays decoupled from services: the caller decides whether a
/// timecode exists and owns resolving/opening the video. [watchFromHereLabel]
/// is shown under "Watch from here" (the estimated clock time).
Future<void> showSpeechActionsSheet(
  BuildContext context, {
  required SavedSpeech speech,
  SavedSpeech? paragraph,
  bool canHighlight = true,
  VoidCallback? onWatchFromHere,
  String? watchFromHereLabel,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => SpeechActionsSheet(
      speech: speech,
      paragraph: paragraph,
      canHighlight: canHighlight,
      onWatchFromHere: onWatchFromHere,
      watchFromHereLabel: watchFromHereLabel,
    ),
  );
}

/// Content of [showSpeechActionsSheet]. Public so it can be pumped directly
/// in widget tests.
class SpeechActionsSheet extends StatefulWidget {
  final SavedSpeech speech;
  final SavedSpeech? paragraph;

  /// Off when what is being sent is already a highlighted section.
  final bool canHighlight;

  /// Invoked (after the sheet is dismissed) when "Watch from here" is tapped.
  /// The action is hidden when null.
  final VoidCallback? onWatchFromHere;

  final String? watchFromHereLabel;

  const SpeechActionsSheet({
    super.key,
    required this.speech,
    this.paragraph,
    this.canHighlight = true,
    this.onWatchFromHere,
    this.watchFromHereLabel,
  });

  @override
  State<SpeechActionsSheet> createState() => _SpeechActionsSheetState();
}

class _SpeechActionsSheetState extends State<SpeechActionsSheet> {
  bool _paragraphOnly = false;

  SavedSpeech get _chosen =>
      _paragraphOnly ? widget.paragraph! : widget.speech;

  String get _shareText => buildSpeechShareText(
        speakerName: _chosen.speakerName,
        speechText: _chosen.speechText,
        debateTitle: _chosen.debateTitle,
        displayDate: _chosen.displayDate,
        sourceUrl: _chosen.sourceUrl,
      );

  String get _subject => _chosen.debateTitle.isNotEmpty
      ? '${_chosen.debateTitle}, Hansard'
      : 'Hansard';

  /// Closes the sheet and hands [text] to the system share sheet.
  Future<void> _share(String text) async {
    // Capture before the async gap so we don't touch the popped tree.
    final box = context.findRenderObject() as RenderBox?;
    final origin =
        box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    final subject = _subject;
    Navigator.of(context).pop();
    // iPad requires an anchor rect for the share popover.
    await Share.share(text, subject: subject, sharePositionOrigin: origin);
  }

  void _open(Widget screen) {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  void _done(String message) {
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _action(IconData icon, String label, VoidCallback onTap,
          {Color? iconColor, String? detail}) =>
      ListTile(
        leading: Icon(icon, color: iconColor),
        title: Text(label),
        subtitle: detail == null ? null : Text(detail),
        onTap: onTap,
      );

  @override
  Widget build(BuildContext context) {
    final saved = context.watch<SavedSpeechesService>();
    final isSaved = saved.holds(_chosen);
    final theme = Theme.of(context);
    final whole = widget.speech;

    return SafeArea(
      // Scrollable so the action list never overflows the sheet's height cap
      // on short (e.g. landscape) viewports.
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (whole.speakerName.trim().isNotEmpty)
                    Text(
                      whole.speakerName,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  const SizedBox(height: 2),
                  Text(
                    _chosen.speechText.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (widget.paragraph != null) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: false,
                            label: Text('Whole speech'),
                          ),
                          ButtonSegment(
                            value: true,
                            label: Text('This paragraph'),
                          ),
                        ],
                        selected: {_paragraphOnly},
                        onSelectionChanged: (selection) =>
                            setState(() => _paragraphOnly = selection.single),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            if (widget.canHighlight)
              _action(
                Icons.border_color_outlined,
                'Highlight a section',
                () => _open(SpeechHighlightView(speech: whole)),
              ),
            _action(
              Icons.share_outlined,
              'Share text',
              () => _share(_shareText),
            ),
            _action(
              Icons.image_outlined,
              'Share as image',
              () => _open(
                _chosen.speechText.length <= quoteImageMaxCharacters
                    ? QuoteImageView(speech: _chosen)
                    : SpeechHighlightView(
                        speech: _chosen,
                        notice: 'That is too long for one picture. Highlight '
                            'a shorter section.',
                      ),
              ),
            ),
            if (_chosen.sourceUrl.isNotEmpty)
              _action(
                Icons.link,
                'Share Hansard link',
                () => _share(
                  buildSpeechAttribution(
                    speakerName: _chosen.speakerName,
                    debateTitle: _chosen.debateTitle,
                    displayDate: _chosen.displayDate,
                    sourceUrl: _chosen.sourceUrl,
                  ),
                ),
              ),
            _action(Icons.copy_outlined, 'Copy', () async {
              await Clipboard.setData(ClipboardData(text: _shareText));
              if (mounted) _done('Copied to clipboard');
            }),
            _action(
              isSaved ? Icons.bookmark : Icons.bookmark_border,
              isSaved ? 'Remove from saved' : 'Save in app',
              () async {
                final nowSaved = await saved.toggle(_chosen);
                if (mounted) _done(nowSaved ? 'Saved' : 'Removed from saved');
              },
              iconColor: isSaved ? theme.colorScheme.primary : null,
            ),
            if (widget.onWatchFromHere != null)
              _action(
                Icons.smart_display_outlined,
                'Watch from here',
                () {
                  Navigator.of(context).pop();
                  widget.onWatchFromHere!();
                },
                detail: widget.watchFromHereLabel,
              ),
          ],
        ),
      ),
    );
  }
}
