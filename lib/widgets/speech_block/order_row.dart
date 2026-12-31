import 'package:flutter/material.dart';

import '../../models/member.dart';
import '../../models/speech.dart';
import '../../utils/speaker_identity.dart';
import '../common/party_cutout.dart';
import 'highlighted_text.dart';

/// The Chair calling the House to order: a quiet, compact row with a small
/// cutout instead of a full contribution.
class OrderRow extends StatelessWidget {
  final Speech speech;
  final Member? member;
  final VoidCallback? onMemberTap;
  final String searchQuery;

  const OrderRow({
    super.key,
    required this.speech,
    required this.member,
    this.onMemberTap,
    this.searchQuery = '',
  });

  static final _opening = RegExp(r'^Order[.!,;—]');

  /// Longer interventions are rulings, and read as ordinary speeches.
  static const _maxLength = 400;

  static bool matches(Speech speech, Member? member) {
    final text = speech.speechText.trim();
    return text.length <= _maxLength &&
        _opening.hasMatch(text) &&
        isSpeakerRole(speakerIdentityFor(speech, member));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final speaker = speakerIdentityFor(speech, member);
    final text = speech.speechText.trim();
    const bold = TextStyle(fontWeight: FontWeight.w700);
    return Container(
      constraints: const BoxConstraints(minHeight: 72),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (member != null) ...[
            const SizedBox(width: 12),
            GestureDetector(
              onTap: onMemberTap,
              child: SizedBox(
                width: 52,
                height: 60,
                child: PartyCutout(
                  memberId: speech.memberId ?? member!.id,
                  colour: const Color(0xFF6E7678),
                  imageUrl: member!.thumbnailUrl,
                  name: speaker.name,
                ),
              ),
            ),
            const SizedBox(width: 12),
          ] else
            const SizedBox(width: 16),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
              child: Text.rich(
                TextSpan(
                  children: [
                    ...highlightedSpans(
                      text: text.substring(0, 6),
                      query: searchQuery,
                      style: bold,
                      highlightStyle: _highlight(scheme),
                    ),
                    ...highlightedSpans(
                      text: text.substring(6),
                      query: searchQuery,
                      highlightStyle: _highlight(scheme),
                    ),
                  ],
                ),
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static TextStyle _highlight(ColorScheme scheme) => TextStyle(
    backgroundColor: scheme.tertiaryContainer,
    color: scheme.onTertiaryContainer,
  );
}
