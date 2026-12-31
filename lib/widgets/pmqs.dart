import 'package:flutter/material.dart';

import '../utils/party_colors.dart' as party_util;
import '../viewmodels/transcript_viewmodel.dart';
import 'common/party_cutout.dart';
import 'common/section_heading.dart';

/// Which of the Prime Minister's extra photos to use: a different one each
/// week, the same one every time that day is opened.
int pmPortraitVariant(String date) {
  final day = DateTime.tryParse('${date}T00:00:00Z');
  return day == null
      ? 0
      : day.millisecondsSinceEpoch ~/ (7 * Duration.millisecondsPerDay);
}

/// White behind the cutouts; near black in dark mode.
Color pmqsPanelColor(ThemeData theme) => theme.colorScheme.surfaceContainerLowest;

Color _colourFor(FloorSpeaker speaker) => party_util.partyColor(
  speaker.party,
  fallback: const Color(0xFF6C757D),
);

Widget _cutout(FloorSpeaker speaker, {int? variant}) => PartyCutout(
  memberId: speaker.memberId ?? -1,
  colour: _colourFor(speaker),
  variant: variant,
  imageUrl: speaker.member?.thumbnailUrl,
  name: speaker.name,
);

/// Top of the PMQs transcript: the title beside the Prime Minister.
class PmqsHeader extends StatelessWidget {
  final FloorSpeaker? primeMinister;
  final String date;

  const PmqsHeader({
    super.key,
    required this.primeMinister,
    required this.date,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pm = primeMinister;
    return Container(
      constraints: const BoxConstraints(minHeight: 156),
      decoration: BoxDecoration(
        color: pmqsPanelColor(theme),
        border: Border(
          bottom: BorderSide(
            width: 4,
            color: pm == null ? theme.colorScheme.primary : _colourFor(pm),
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 14),
              child: Semantics(
                header: true,
                child: Text(
                  "Prime Minister's Questions",
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontSize: 23,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          if (pm != null)
            SizedBox(
              width: 150,
              height: 156,
              child: _cutout(pm, variant: pmPortraitVariant(date)),
            ),
        ],
      ),
    );
  }
}

/// The screen PMQs opens on: the two leaders face to face, then how many
/// words each got.
class PmqsOpener extends StatelessWidget {
  /// Prime Minister first, then by words. See
  /// [TranscriptViewModel.pmqsFloor].
  final List<FloorSpeaker> floor;
  final String date;

  /// E.g. "Wed 9 December".
  final String dateLabel;
  final VoidCallback onRead;

  const PmqsOpener({
    super.key,
    required this.floor,
    required this.date,
    required this.dateLabel,
    required this.onRead,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final panel = pmqsPanelColor(theme);
    final shown = floor.take(3).toList();
    final most = shown.fold<int>(1, (m, s) => s.words > m ? s.words : m);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: panel,
        centerTitle: true,
        // Balances the back button so the title sits in the middle.
        actions: const [SizedBox(width: kToolbarHeight)],
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('PMQs', style: TextStyle(fontWeight: FontWeight.w700)),
            Text(dateLabel, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          children: [
            ColoredBox(
              color: panel,
              child: SizedBox(
                height: 300,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < 2; i++)
                      Expanded(
                        child:
                            i < shown.length
                                ? _cutout(
                                  shown[i],
                                  variant:
                                      shown[i].isPrimeMinister
                                          ? pmPortraitVariant(date)
                                          : null,
                                )
                                : const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
            ),
            const SectionHeading('Who got the floor'),
            for (final speaker in shown)
              MergeSemantics(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              speaker.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text('${thousands(speaker.words)} words'),
                        ],
                      ),
                      const SizedBox(height: 6),
                      FractionallySizedBox(
                        widthFactor: (speaker.words / most).clamp(0.04, 1.0),
                        child: ColoredBox(
                          color: _colourFor(speaker),
                          child: const SizedBox(
                            height: 18,
                            width: double.infinity,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
              child: FilledButton(
                onPressed: onRead,
                child: const Text('Read the exchange'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// `3453` as "3,453".
  static String thousands(int value) => value.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => ',',
  );
}
