import 'package:flutter/material.dart';

import '../models/member.dart';
import '../models/speech.dart';
import '../utils/committee_roster.dart';
import '../utils/party_colors.dart' as party_util;
import '../utils/speaker_identity.dart';
import '../utils/standing_order_helpers.dart';
import 'speech_block/committee_roster_card.dart';
import 'speech_block/division_result_card.dart';
import 'speech_block/highlighted_text.dart';
import 'speech_block/in_chair_banner.dart';
import 'speech_block/order_row.dart';
import 'speech_block/procedural_card.dart';
import 'speech_block/speaker_contribution_card.dart';

/// A transcript block that adapts style to Hansard item structure:
/// - Named speaker contributions: avatar + party tint.
/// - Interpolated time shown inline after the speaker name.
/// - Unattributed/procedural rows: italic text with no avatar.
///
/// This is a dispatcher: it inspects flags on [Speech] to pick the right
/// sub-widget under `lib/widgets/speech_block/`. The variants in this file
/// (prayers, event tags, collective speakers, procedural text, actions,
/// procedure outcomes) are small enough that inlining keeps them findable.
class SpeechBlock extends StatelessWidget {
  final Speech speech;
  final Member? member;
  final String? timeLabel;
  final VoidCallback? onMemberTap;

  /// Active find-in-transcript search term; matches are highlighted inline.
  /// Empty when not searching.
  final String searchQuery;

  /// The speech was made in the Lords, which words its votes differently.
  final bool lords;

  /// The next row is more of this speech, so no rule is drawn between them.
  final bool continuesBelow;

  /// First row of words repeated from the Commons, so it says whose they are.
  final bool opensQuote;

  /// Opens the voting list for a division, given its number that day.
  final ValueChanged<int>? onSeeVotes;

  /// Opens save and send choices for the whole speech.
  final VoidCallback? onMore;

  /// These words are a question.
  final bool isQuestion;

  const SpeechBlock({
    super.key,
    required this.speech,
    this.member,
    this.timeLabel,
    this.onMemberTap,
    this.searchQuery = '',
    this.lords = false,
    this.onSeeVotes,
    this.continuesBelow = false,
    this.opensQuote = false,
    this.onMore,
    this.isQuestion = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (speech.isDivision) {
      return DivisionResultCard(
        rawSpeechText: speech.speechText,
        lords: lords,
        onSeeVotes: onSeeVotes,
      );
    }
    if (speech.isPrayers) {
      return _buildPrayersBanner(theme);
    }
    if (speech.isEventTag || speech.isProcedureOutcome) {
      return _buildProcedureOutcome(context, theme);
    }
    if (speech.isAction) {
      return _buildActionRow(theme);
    }
    if (speech.isCollectiveSpeaker) {
      return _buildCollectiveSpeaker(theme);
    }
    if (speech.isQuotedText) {
      return _buildQuotedText(theme);
    }
    if (speech.isProceduralText) {
      return _buildProceduralRow(context, theme);
    }
    if (OrderRow.matches(speech, member)) {
      return OrderRow(
        speech: speech,
        member: member,
        onMemberTap: onMemberTap,
        searchQuery: searchQuery,
      );
    }
    return SpeakerContributionCard(
      speech: speech,
      member: member,
      timeLabel: timeLabel,
      onMemberTap: onMemberTap,
      searchQuery: searchQuery,
      continuesBelow: continuesBelow,
      lords: lords,
      onMore: onMore,
      isQuestion: isQuestion,
    );
  }

  /// Spoken words with nobody to put them to: a statement repeated from the
  /// other House.
  Widget _buildQuotedText(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (opensQuote && speech.quotedFrom.isNotEmpty) ...[
              Text(
                'Words of ${_midSentence(speech.quotedFrom)}, in the Commons',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
            ],
            HighlightedText(
              speech.speechText.trim(),
              query: searchQuery,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 14.5,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _midSentence(String attribution) =>
      attribution.startsWith('The ')
          ? 'the ${attribution.substring(4)}'
          : attribution;

  Widget _buildProceduralRow(BuildContext context, ThemeData theme) {
    final chairName = speech.inChairName;
    if (chairName != null) {
      return InChairBanner(
        chairName: chairName,
        member: member,
        onMemberTap: onMemberTap,
      );
    }

    final roster = CommitteeRoster.tryParse(speech.speechText);
    if (roster != null) {
      return CommitteeRosterCard(roster: roster);
    }

    if (speech.isTabledBy) {
      // "Moved by" / "Asked by"; the name follows on its own row.
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        child: HighlightedText(
          speech.speechText.trim(),
          query: searchQuery,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ProceduralCard(
      lords: lords,
      speech: speech,
      searchQuery: searchQuery,
      member: member,
      onMemberTap: onMemberTap,
    );
  }

  /// Centred divider banner for the Prayers entry at the start of a sitting.
  Widget _buildPrayersBanner(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        children: [
          Expanded(child: Divider(color: theme.dividerColor)),
          const SizedBox(width: 12),
          Icon(Icons.self_improvement,
              size: 16, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(
            'Prayers',
            style: theme.textTheme.labelMedium?.copyWith(
              fontStyle: FontStyle.italic,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Divider(color: theme.dividerColor)),
        ],
      ),
    );
  }



  /// Compact row for collective/anonymous entities like "Hon. Members",
  /// "Several hon. Members rose—", "An hon. Member".
  Widget _buildCollectiveSpeaker(ThemeData theme) {
    final text = speech.speechText.trim();
    final entity = speech.attributedTo.trim();

    if (text.isEmpty || speech.isAction) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
        child: HighlightedText(
          text.isNotEmpty ? '$entity $text' : entity,
          query: searchQuery,
          style: theme.textTheme.bodySmall?.copyWith(
            fontStyle: FontStyle.italic,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    // Not a person, so no portrait circle: the words take the width.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            HighlightedText(
              entity,
              query: searchQuery,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            HighlightedText(
              text,
              query: searchQuery,
              style: theme.textTheme.bodySmall?.copyWith(
                fontStyle: FontStyle.italic,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Compact italic row for stage-direction actions like "rose—", "resumed—".
  Widget _buildActionRow(ThemeData theme) {
    final speaker = speakerIdentityFor(speech, member);
    final partyKey = member?.partyAbbreviation.isNotEmpty == true
        ? member!.partyAbbreviation
        : (member?.party.isNotEmpty == true
            ? member!.party
            : speaker.partyFromAttribution);
    final partyColor =
        party_util.partyColor(partyKey, fallback: const Color(0xFF6C757D));
    final nameColor =
        isSpeakerRole(speaker) ? theme.colorScheme.onSurface : partyColor;

    // Convert "rose—" → "rose." etc. for display
    final raw = speech.speechText.trim();
    final actionText = raw.endsWith('—')
        ? '${raw.substring(0, raw.length - 1).trim()}.'
        : raw;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Row(
        children: [
          GestureDetector(
            onTap: onMemberTap,
            child: SpeakerPortrait(
              member: member,
              fallbackName: speaker.name,
              partyColor: partyColor,
              size: 32,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: onMemberTap,
              child: RichText(
                text: TextSpan(
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontStyle: FontStyle.italic,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  children: [
                    ...highlightedSpans(
                      text: speaker.name,
                      query: searchQuery,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontStyle: FontStyle.normal,
                        color: nameColor,
                      ),
                      highlightStyle: TextStyle(
                        backgroundColor: theme.colorScheme.tertiaryContainer,
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                    ),
                    ...highlightedSpans(
                      text: ' $actionText',
                      query: searchQuery,
                      highlightStyle: TextStyle(
                        backgroundColor: theme.colorScheme.tertiaryContainer,
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Outcome line for procedure results like "Motion agreed.", "Bill passed.".
  Widget _buildProcedureOutcome(BuildContext context, ThemeData theme) {
    final text = speech.speechText.trim();
    final lower = text.toLowerCase();
    final standingOrders =
        StandingOrderHelpers.detectStandingOrders(
      text,
      house: lords ? 'Lords' : 'Commons',
    );

    final isNegatived =
        lower.contains('negatived') || lower.contains('disagreed');
    final isOrder =
        lower.startsWith('ordered,') || lower.startsWith('resolved,');

    final icon = isNegatived
        ? Icons.cancel_outlined
        : (isOrder ? Icons.gavel_outlined : Icons.check_circle_outline);
    final color = isNegatived
        ? theme.colorScheme.error
        : theme.colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 14,
                color: color,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: HighlightedText(
                  text,
                  query: searchQuery,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          if (standingOrders.isNotEmpty) ...[
            const SizedBox(height: 4),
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
