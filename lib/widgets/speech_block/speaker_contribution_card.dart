import 'package:flutter/material.dart';

import '../../models/member.dart';
import '../../models/speech.dart';
import '../../utils/party_colors.dart' as party_util;
import '../../utils/questions.dart';
import '../../utils/speaker_identity.dart';
import '../../utils/standing_order_helpers.dart';
import '../person_avatar.dart';
import 'highlighted_text.dart';

/// The standard named-contribution card: party-tinted left border, avatar,
/// speaker name + title + constituency, and the speech body.
class SpeakerContributionCard extends StatelessWidget {
  final Speech speech;
  final Member? member;
  final String? timeLabel;
  final VoidCallback? onMemberTap;

  /// Active find-in-transcript search term; matches are highlighted inline
  /// within the speaker name and speech body. Empty when not searching.
  final String searchQuery;

  /// The next row is more of this speech, so the two are drawn as one.
  final bool continuesBelow;

  /// Which House's Standing Orders a mention refers to.
  final bool lords;

  /// Opens save and send choices for the whole speech.
  final VoidCallback? onMore;

  /// These words are a question, to be set apart from the answers to it.
  final bool isQuestion;

  const SpeakerContributionCard({
    super.key,
    required this.speech,
    required this.member,
    this.timeLabel,
    this.onMemberTap,
    this.searchQuery = '',
    this.continuesBelow = false,
    this.lords = false,
    this.onMore,
    this.isQuestion = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final speaker = speakerIdentityFor(speech, member);
    final standingOrders = StandingOrderHelpers.detectStandingOrders(
      speech.speechText,
      house: lords ? 'Lords' : 'Commons',
    );
    // Prefer the party Hansard actually printed that day over the member's
    // current cached party, so debates stay accurate for MPs who have since
    // defected, lost the whip, or otherwise changed party.
    final partyKey = speaker.partyFromAttribution.isNotEmpty
        ? speaker.partyFromAttribution
        : (member?.partyAbbreviation.isNotEmpty == true
            ? member!.partyAbbreviation
            : (member?.party ?? ''));
    final partyColor =
        party_util.partyColor(partyKey, fallback: const Color(0xFF6C757D));

    return Container(
      // A short paragraph with no name row above it must still start at the
      // left.
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        16,
        speech.isContinuation ? 0 : 12,
        10,
        continuesBelow ? 10 : 14,
      ),
      decoration: continuesBelow
          ? null
          : BoxDecoration(
              border: Border(
                bottom: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!speech.isContinuation) ...[
            // Only what was said can be selected, not who said it.
            SelectionContainer.disabled(
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onMemberTap,
                      child: Row(
                        children: [
                          // No circle for a speaker we can't match to a person.
                          if (member != null) ...[
                            SpeakerPortrait(
                              member: member,
                              fallbackName: speaker.name,
                              partyColor: partyColor,
                              size: 38,
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: _NameLine(
                              speaker: speaker,
                              timeLabel: timeLabel,
                              searchQuery: searchQuery,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (onMore != null)
                    IconButton(
                      tooltip: 'Save or share speech',
                      icon: const Icon(Icons.more_vert, size: 20),
                      color: theme.colorScheme.onSurfaceVariant,
                      visualDensity: VisualDensity.compact,
                      onPressed: onMore,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          HighlightedText(
            speech.speechText,
            query: searchQuery,
            style: textTheme.bodyMedium?.copyWith(
              fontSize: 14.5,
              height: 1.5,
              fontStyle: speech.isQuote ? FontStyle.italic : null,
              fontWeight: isQuestion ? FontWeight.w600 : null,
            ),
            lead: isQuestion ? questionNumber(speech.speechText).length : 0,
            leadStyle: TextStyle(
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.primary,
            ),
          ),
          // Hansard prints a Commons question's reference number beside it. It
          // is not part of what was said, so it stays out of the selection.
          if (isQuestion && !lords && (speech.uin?.isNotEmpty ?? false))
            SelectionContainer.disabled(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '[${speech.uin}]',
                  style: textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          if (standingOrders.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final order in standingOrders)
                  Tooltip(
                    message: order.title,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.gavel_outlined, size: 16),
                      label: Text(order.shortCode),
                      onPressed: () =>
                          StandingOrderHelpers.showStandingOrderSheet(
                        context,
                        order,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Circular portrait for a speaker. Falls back to initials when no
/// [Member.thumbnailUrl] is available or the network image fails to load.
class SpeakerPortrait extends StatelessWidget {
  final Member? member;
  final String fallbackName;
  final Color partyColor;
  final double size;

  const SpeakerPortrait({
    super.key,
    required this.member,
    required this.fallbackName,
    required this.partyColor,
    this.size = 40,
  });

  @override
  Widget build(BuildContext context) {
    return PersonAvatar(
      imageUrl: member?.thumbnailUrl,
      name: fallbackName,
      color: partyColor,
      size: size,
    );
  }
}

class _NameLine extends StatelessWidget {
  final SpeakerIdentity speaker;
  final String? timeLabel;
  final String searchQuery;

  const _NameLine({
    required this.speaker,
    required this.timeLabel,
    this.searchQuery = '',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final small = textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    // One line under the name: the office if they spoke from one, else
    // the seat.
    final role = speaker.title.isNotEmpty
        ? speaker.title
        : (speaker.constituency.isNotEmpty
            ? 'MP for ${speaker.constituency}'
            : '');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              HighlightedText(
                speaker.name,
                query: searchQuery,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (role.isNotEmpty) Text(role, style: small),
            ],
          ),
        ),
        if (timeLabel != null && timeLabel!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Text(timeLabel!, style: small),
          ),
      ],
    );
  }
}
