import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../services/division_service.dart';
import '../utils/party_colors.dart' as party_util;
import '../utils/uk_dates.dart';
import '../widgets/common/screen_app_bar.dart';

typedef DivisionLoader = Future<Division?> Function();

/// How a division went: the result, then one square per member who voted,
/// coloured by party, the winning side first.
class DivisionView extends StatefulWidget {
  final bool lords;

  /// The sitting day, `YYYY-MM-DD`.
  final String date;

  /// The division's number in that day.
  final int number;

  /// Replaces the votes service in tests.
  final DivisionLoader? loader;

  const DivisionView({
    super.key,
    required this.lords,
    required this.date,
    required this.number,
    this.loader,
  });

  /// "Defeated on 14 December", with the year once it isn't this one.
  static String resultLine(Division division, {DateTime? now}) {
    final result =
        division.ayeCount == division.noCount
            ? 'Tied'
            : division.ayeCount > division.noCount
            ? 'Passed'
            : 'Defeated';
    return '$result on ${dayMonth(division.date, today: now)}';
  }

  /// [voters] with each party together, the largest first.
  static List<Voter> byParty(List<Voter> voters) {
    final counts = <String, int>{};
    for (final voter in voters) {
      counts[voter.party] = (counts[voter.party] ?? 0) + 1;
    }
    return [...voters]..sort((a, b) {
      final size = counts[b.party]!.compareTo(counts[a.party]!);
      return size != 0 ? size : a.party.compareTo(b.party);
    });
  }

  static Color colourOf(Voter voter) {
    final own = int.tryParse(voter.colour, radix: 16);
    return party_util.partyColor(
      voter.party,
      fallback: own == null ? null : Color(0xFF000000 | own),
    );
  }

  @override
  State<DivisionView> createState() => _DivisionViewState();
}

class _DivisionViewState extends State<DivisionView> {
  late Future<Division?> _division = _load();

  Future<Division?> _load() =>
      widget.loader?.call() ??
      fetchDivision(
        lords: widget.lords,
        date: widget.date,
        number: widget.number,
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Division?>(
      future: _division,
      builder: (context, snapshot) {
        final done = snapshot.connectionState == ConnectionState.done;
        final division = done ? snapshot.data : null;
        return Scaffold(
          appBar: ScreenAppBar(
            title: 'Vote',
            actions: [
              if (division != null)
                IconButton(
                  icon: const Icon(Icons.share),
                  tooltip: 'Share',
                  onPressed:
                      () => Share.share('${division.title}\n${division.url}'),
                ),
            ],
          ),
          body:
              !done
                  ? const Center(child: CircularProgressIndicator())
                  : division == null
                  ? _failed(context, snapshot.hasError)
                  : _result(context, division),
        );
      },
    );
  }

  Widget _failed(BuildContext context, bool unreachable) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              unreachable
                  ? "Couldn't load this vote"
                  : "This vote hasn't been published yet",
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed:
                  () => setState(() {
                    _division = _load();
                  }),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _result(BuildContext context, Division division) {
    final theme = Theme.of(context);
    final aye = _Side(
      label: division.lords ? 'Content' : 'Aye',
      count: division.ayeCount,
      voters: DivisionView.byParty(division.ayes),
    );
    final no = _Side(
      label: division.lords ? 'Not content' : 'No',
      count: division.noCount,
      voters: DivisionView.byParty(division.noes),
      tilt: true,
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                division.title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                DivisionView.resultLine(division),
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        ...division.noCount > division.ayeCount ? [no, aye] : [aye, no],
      ],
    );
  }
}

/// One side of the vote, on a slip of paper cut out by hand.
class _Side extends StatelessWidget {
  final String label;
  final int count;
  final List<Voter> voters;
  final bool tilt;

  const _Side({
    required this.label,
    required this.count,
    required this.voters,
    this.tilt = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parties = <String, int>{};
    for (final voter in voters) {
      final name = voter.party.isEmpty ? 'No party' : voter.party;
      parties[name] = (parties[name] ?? 0) + 1;
    }
    return Semantics(
      container: true,
      label: [
        '$label $count',
        for (final party in parties.entries) '${party.key} ${party.value}',
      ].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: ClipPath(
          clipper: _SlipClipper(tilt),
          child: ColoredBox(
            color: theme.cardTheme.color ?? theme.colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        '$count',
                        style: theme.textTheme.displaySmall?.copyWith(
                          fontSize: 40,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  VoteSquares([
                    for (final voter in voters) DivisionView.colourOf(voter),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A block of small squares, as many to a row as fit.
class VoteSquares extends StatelessWidget {
  static const side = 11.0;
  static const gap = 2.0;

  final List<Color> colours;

  const VoteSquares(this.colours, {super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final perRow = ((constraints.maxWidth + gap) ~/ (side + gap)).clamp(
          1,
          1000,
        );
        final rows = (colours.length + perRow - 1) ~/ perRow;
        return CustomPaint(
          size: Size(
            constraints.maxWidth,
            rows == 0 ? 0 : rows * (side + gap) - gap,
          ),
          painter: _SquaresPainter(colours, perRow),
        );
      },
    );
  }
}

class _SquaresPainter extends CustomPainter {
  final List<Color> colours;
  final int perRow;

  const _SquaresPainter(this.colours, this.perRow);

  @override
  void paint(Canvas canvas, Size size) {
    const step = VoteSquares.side + VoteSquares.gap;
    final paint = Paint();
    for (var i = 0; i < colours.length; i++) {
      paint.color = colours[i];
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            (i % perRow) * step,
            (i ~/ perRow) * step,
            VoteSquares.side,
            VoteSquares.side,
          ),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SquaresPainter old) =>
      old.perRow != perRow || old.colours != colours;
}

/// Straight snips with slightly uneven corners.
class _SlipClipper extends CustomClipper<Path> {
  final bool tilt;

  const _SlipClipper(this.tilt);

  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    final points =
        tilt
            ? [
              const Offset(1, 5), Offset(w * 0.4, 0), Offset(w * 0.74, 3), //
              Offset(w - 1, 1), Offset(w - 3, h * 0.55), Offset(w, h - 4),
              Offset(w * 0.62, h), Offset(w * 0.28, h - 3), Offset(4, h - 1),
              Offset(0, h * 0.48),
            ]
            : [
              const Offset(4, 1), Offset(w * 0.33, 3), Offset(w * 0.7, 0), //
              Offset(w, 4), Offset(w - 1, h * 0.5), Offset(w - 4, h - 1),
              Offset(w * 0.68, h - 3), Offset(w * 0.22, h), Offset(0, h - 2),
              Offset(3, h * 0.44),
            ];
    return Path()..addPolygon(points, true);
  }

  @override
  bool shouldReclip(_SlipClipper old) => old.tilt != tilt;
}
