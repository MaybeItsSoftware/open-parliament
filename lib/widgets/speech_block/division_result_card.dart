import 'package:flutter/material.dart';

/// A vote in the transcript: the outcome, an Ayes/Noes bar and a button
/// through to how members voted.
///
/// The raw `Speech.speechText` for a division is encoded by Hansard as a
/// pipe-delimited string: `number|time|ayes|noes|description|result||…`.
class DivisionResultCard extends StatelessWidget {
  final String rawSpeechText;

  /// The Lords votes Content / Not content.
  final bool lords;

  /// Called with the division's number in its sitting day.
  final ValueChanged<int>? onSeeVotes;

  const DivisionResultCard({
    super.key,
    required this.rawSpeechText,
    this.lords = false,
    this.onSeeVotes,
  });

  static String outcome(String result, int? ayes, int? noes) {
    final text = result.toLowerCase();
    if (text.contains('negatived') || text.contains('disagreed')) {
      return 'defeated';
    }
    if (text.contains('agreed')) return 'passed';
    if (ayes == null || noes == null) return '';
    return ayes > noes ? 'passed' : 'defeated';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final parts = rawSpeechText.trim().split('|');
    final number = int.tryParse(parts.first);
    final ayes = parts.length > 2 ? int.tryParse(parts[2]) : null;
    final noes = parts.length > 3 ? int.tryParse(parts[3]) : null;
    final result = parts.length > 5 ? parts[5].trim() : '';
    final verdict = outcome(result, ayes, noes);
    final chamber = lords ? 'The Lords voted' : 'The House voted';
    final ayeColor = dark ? const Color(0xFF8BD8A6) : const Color(0xFF006B3C);
    final noColor = dark ? const Color(0xFFFFB4AB) : const Color(0xFF8C1D18);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            verdict.isEmpty ? chamber : '$chamber: $verdict',
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (ayes != null && noes != null) ...[
            const SizedBox(height: 10),
            ExcludeSemantics(
              child: SizedBox(
                height: 14,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (ayes > 0)
                      Expanded(flex: ayes, child: ColoredBox(color: ayeColor)),
                    if (ayes > 0 && noes > 0) const SizedBox(width: 3),
                    if (noes > 0)
                      Expanded(flex: noes, child: ColoredBox(color: noColor)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${lords ? 'Contents' : 'Ayes'} $ayes',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  '${lords ? 'Not contents' : 'Noes'} $noes',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ],
          if (onSeeVotes != null && number != null) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => onSeeVotes!(number),
              child: Text(
                lords ? 'See how peers voted' : 'See how MPs voted',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
