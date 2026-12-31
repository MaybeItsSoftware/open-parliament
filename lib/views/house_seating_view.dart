import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/member.dart';
import '../services/front_bench_service.dart';
import '../services/parliamentary_data_service.dart';
import '../utils/seat_layout.dart';
import '../viewmodels/house_seating_viewmodel.dart';
import '../widgets/common/party_cutout.dart';
import '../widgets/common/motion.dart';
import '../widgets/common/screen_app_bar.dart';
import '../widgets/common/underline_tabs.dart';
import '../widgets/person_avatar.dart';
import 'member_view.dart';

/// The chamber seen from the Speaker's chair: one square per member,
/// government left and opposition right. Tap a party to pick it out, or a seat
/// for the member.
class HouseSeatingView extends StatefulWidget {
  /// Replaces the Members API posts lookup in tests.
  final Future<FrontBench> Function()? frontBench;

  const HouseSeatingView({super.key, this.frontBench});

  @override
  State<HouseSeatingView> createState() => _HouseSeatingViewState();
}

class _HouseSeatingViewState extends State<HouseSeatingView> {
  late final ParliamentaryDataService _service;
  late final HouseSeatingViewModel _vm;
  FrontBench _front = (primeMinister: null, opposition: null);

  /// The highlighted tally's party ('' is Others), or null for none.
  String? _focus;
  int? _selected;

  @override
  void initState() {
    super.initState();
    _service = context.read<ParliamentaryDataService>();
    _vm = HouseSeatingViewModel(_service);
    unawaited(_vm.load(HouseType.commons));
    unawaited(_loadFrontBench());
  }

  Future<void> _loadFrontBench() async {
    final front = await (widget.frontBench ?? fetchFrontBench)();
    if (mounted) setState(() => _front = front);
  }

  @override
  void dispose() {
    _vm.dispose();
    super.dispose();
  }

  void _showHouse(int index) {
    setState(() {
      _focus = null;
      _selected = null;
    });
    unawaited(_vm.load(HouseType.values[index]));
  }

  Future<void> _search() async {
    final seat = await showSearch<SeatingSeat?>(
      context: context,
      delegate: _SeatSearch(_vm.seats),
    );
    if (seat != null && mounted) await _open(seat);
  }

  Future<void> _open(SeatingSeat seat) async {
    setState(() => _selected = seat.member.id);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      clipBehavior: Clip.antiAlias,
      barrierColor: Colors.black26,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder:
          (_) => _MemberSheet(
            seat: seat,
            house: _vm.house,
            service: _service,
          ),
    );
    if (mounted) setState(() => _selected = null);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final commons = _vm.house == HouseType.commons;
        return Scaffold(
          appBar: ScreenAppBar(
            title: commons ? 'Commons' : 'Lords',
            actions: [
              IconButton(
                icon: const Icon(Icons.search),
                tooltip: commons ? 'Find an MP' : 'Find a peer',
                onPressed: _vm.seats.isEmpty ? null : _search,
              ),
            ],
            bottom: UnderlineTabs(
              labels: const ['Commons', 'Lords'],
              selected: _vm.house.index,
              onSelected: _showHouse,
            ),
          ),
          body: TabTransition(
            index: _vm.house.index,
            sideways: true,
            child: _body(context),
          ),
          bottomNavigationBar:
              _vm.seats.isEmpty ? null : _tallyBar(context),
        );
      },
    );
  }

  Widget _body(BuildContext context) {
    if (_vm.seats.isNotEmpty) return _chamber(context);
    if (_vm.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "Couldn't load the seats",
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => unawaited(_vm.refresh()),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  /// [seats] with the leader [id] moved to the fourth row by the aisle.
  static List<SeatingSeat> _seatLeader(
    List<SeatingSeat> seats,
    int? id,
    int columns,
  ) {
    final from = seats.indexWhere((s) => s.member.id == id);
    if (from < 0) return seats;
    final moved = [...seats];
    final leader = moved.removeAt(from);
    moved.insert(math.min(3 * columns, moved.length), leader);
    return moved;
  }

  Widget _chamber(BuildContext context) {
    final government = _vm.bench(Bench.government);
    final opposition = _vm.bench(Bench.opposition);
    final crossbench = _vm.bench(Bench.crossbench);
    final speaker = _vm.bench(Bench.chair).firstOrNull;
    final focus = _vm.tallies.where((t) => t.party == _focus).firstOrNull;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      children: [
        _Chair(
          label:
              speaker == null ? null : 'The Speaker, ${speaker.member.name}',
          onTap: speaker == null ? null : () => _open(speaker),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final plan = planChamber(
                  government: government.length,
                  opposition: opposition.length,
                  crossbench: crossbench.length,
                  width: constraints.maxWidth,
                  height: constraints.maxHeight,
                );
                final leftSide = _seatLeader(
                  government,
                  _front.primeMinister,
                  plan.columns,
                );
                final rightSide = _seatLeader(
                  opposition,
                  _front.opposition,
                  plan.columns,
                );
                final placed = <(SeatingSeat, Rect)>[
                  for (final (seats, positions) in [
                    (leftSide, plan.government),
                    (rightSide, plan.opposition),
                    (crossbench, plan.crossbench),
                  ])
                    for (var i = 0; i < seats.length; i++)
                      (seats[i], positions[i] & Size.square(plan.seat)),
                ];
                return InteractiveViewer(
                  maxScale: 4,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) {
                      final seat = _nearest(
                        placed,
                        details.localPosition,
                        plan.cell,
                      );
                      if (seat != null) unawaited(_open(seat));
                    },
                    child: SizedBox.expand(
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: Semantics(
                              label:
                                  '${_vm.totalMembers} seats. '
                                  'Use search to find a member.',
                              child: CustomPaint(
                                key: const ValueKey('chamber'),
                                painter: _ChamberPainter(
                                  seats: placed,
                                  lit: {
                                    for (final (seat, _) in placed)
                                      if (focus == null ||
                                          _vm.counts(focus, seat))
                                        seat.member.id,
                                  },
                                  selected: _selected,
                                  ring: Theme.of(context).colorScheme.onSurface,
                                  dark: dark,
                                ),
                              ),
                            ),
                          ),
                          // The table, with the Dispatch Boxes on it.
                          Positioned(
                            left: constraints.maxWidth / 2 - 7,
                            top: 12,
                            width: 14,
                            height: math.min(92, plan.size.height),
                            child: const DecoratedBox(
                              decoration: BoxDecoration(
                                color: Color(0xFFB9A58C),
                                borderRadius: BorderRadius.all(
                                  Radius.circular(3),
                                ),
                              ),
                            ),
                          ),
                          if (focus == null && _selected == null)
                            for (final (seat, rect) in placed)
                              if (seat.member.id == _front.primeMinister ||
                                  seat.member.id == _front.opposition)
                                Positioned(
                                  left: rect.center.dx - 13,
                                  top: rect.center.dy - 13,
                                  child: PersonAvatar(
                                    imageUrl: seat.member.thumbnailUrl,
                                    name: seat.member.name,
                                    color: seat.color,
                                    size: 26,
                                  ),
                                ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  /// The seat closest to [tap], if it is within a seat or so of it.
  static SeatingSeat? _nearest(
    List<(SeatingSeat, Rect)> placed,
    Offset tap,
    double cell,
  ) {
    SeatingSeat? best;
    var distance = math.max(cell * 1.5, 14.0);
    for (final (seat, rect) in placed) {
      final d = (rect.center - tap).distance;
      if (d < distance) {
        best = seat;
        distance = d;
      }
    }
    return best;
  }

  Widget _tallyBar(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      top: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final tally in _vm.tallies)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: _focus == tally.party,
                    child: Material(
                      color:
                          _focus == tally.party
                              ? scheme.secondaryContainer
                              : scheme.surface,
                      child: InkWell(
                        onTap:
                            () => setState(
                              () =>
                                  _focus =
                                      _focus == tally.party
                                          ? null
                                          : tally.party,
                            ),
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border(
                              top: BorderSide(color: tally.color, width: 5),
                            ),
                          ),
                          padding: const EdgeInsets.fromLTRB(2, 12, 2, 14),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${tally.count}',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _shortParty(tally.label),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _shortParty(String party) =>
      party == 'Liberal Democrat' || party == 'Liberal Democrats'
          ? 'Lib Dem'
          : party;
}

/// The Speaker's chair (the Woolsack in the Lords) at the head of the room.
class _Chair extends StatelessWidget {
  final String? label;
  final VoidCallback? onTap;

  const _Chair({this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 96,
          height: 48,
          child: Center(
            child: Container(
              width: 60,
              height: 18,
              decoration: BoxDecoration(
                color: const Color(0xFF5B4636),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChamberPainter extends CustomPainter {
  final List<(SeatingSeat, Rect)> seats;

  /// Members drawn at full strength.
  final Set<int> lit;
  final int? selected;
  final Color ring;
  final bool dark;

  const _ChamberPainter({
    required this.seats,
    required this.lit,
    required this.selected,
    required this.ring,
    required this.dark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    Rect? chosen;
    for (final (seat, rect) in seats) {
      var colour = seat.color;
      // Navy and black parties would vanish on the dark background.
      if (dark && colour.computeLuminance() < 0.04) {
        colour = Color.lerp(colour, Colors.white, 0.35)!;
      }
      final on =
          selected == null
              ? lit.contains(seat.member.id)
              : selected == seat.member.id;
      // With one seat picked, its own side stays solid around it.
      final dim = selected != null && !on ? 0.3 : (on ? 1.0 : 0.16);
      paint.color = colour.withValues(alpha: dim);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(rect.width / 4)),
        paint,
      );
      if (selected == seat.member.id) chosen = rect;
    }
    if (chosen != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(chosen.inflate(2.5), const Radius.circular(5)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = ring,
      );
    }
  }

  @override
  bool shouldRepaint(_ChamberPainter old) => true;
}

/// Name, party and seat, current post, and the cutout.
class _MemberSheet extends StatefulWidget {
  final SeatingSeat seat;
  final HouseType house;
  final ParliamentaryDataService service;

  const _MemberSheet({
    required this.seat,
    required this.house,
    required this.service,
  });

  @override
  State<_MemberSheet> createState() => _MemberSheetState();
}

class _MemberSheetState extends State<_MemberSheet> {
  late final Future<String?> _post = _currentPost();

  /// The government or opposition post held now, if it can be fetched.
  Future<String?> _currentPost() async {
    try {
      final biography = await widget.service.fetchMemberBiography(
        widget.seat.member.id,
      );
      for (final list in ['governmentPosts', 'oppositionPosts']) {
        for (final post in biography?[list] as List? ?? const []) {
          if (post['endDate'] == null) return post['name'] as String?;
        }
      }
    } catch (_) {
      // The post is extra detail; the sheet works without it.
    }
    return null;
  }

  String get _role {
    final member = widget.seat.member;
    final party = member.party.isEmpty ? 'Independent' : member.party;
    if (widget.house == HouseType.lords) {
      return party == 'Bishops' || party == 'Bishop' ? 'Bishop' : '$party peer';
    }
    return '$party MP for ${member.constituency}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final member = widget.seat.member;
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 236),
        child: Stack(
          children: [
            Positioned(
              right: 0,
              bottom: 0,
              width: 170,
              height: 216,
              child: PartyCutout(
                memberId: member.id,
                colour: widget.seat.color,
                alignment: Alignment.bottomRight,
                imageUrl: member.thumbnailUrl,
                name: member.name,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 22, 172, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    member.name,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(_role, style: theme.textTheme.bodyMedium),
                  FutureBuilder<String?>(
                    future: _post,
                    builder:
                        (context, snapshot) =>
                            snapshot.data == null
                                ? const SizedBox.shrink()
                                : Text(
                                  snapshot.data!,
                                  style: theme.textTheme.bodyMedium,
                                ),
                  ),
                  const SizedBox(height: 40),
                  FilledButton(
                    onPressed: () {
                      final navigator = Navigator.of(context);
                      navigator.pop();
                      navigator.push(
                        MaterialPageRoute<void>(
                          builder: (_) => MemberView(member: member),
                        ),
                      );
                    },
                    child: const Text('Open profile'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SeatSearch extends SearchDelegate<SeatingSeat?> {
  final List<SeatingSeat> seats;

  _SeatSearch(this.seats) : super(searchFieldLabel: 'Name, seat or party');

  @override
  List<Widget> buildActions(BuildContext context) => [
    if (query.isNotEmpty)
      IconButton(
        icon: const Icon(Icons.clear),
        tooltip: 'Clear',
        onPressed: () => query = '',
      ),
  ];

  @override
  Widget buildLeading(BuildContext context) =>
      BackButton(onPressed: () => close(context, null));

  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    final wanted = query.trim().toLowerCase();
    bool matches(Member m) => [
      m.name,
      m.constituency,
      m.party,
    ].any((text) => text.toLowerCase().contains(wanted));
    final found = [
      for (final seat in seats)
        if (matches(seat.member)) seat,
    ]..sort((a, b) => a.member.name.compareTo(b.member.name));
    return ListView.separated(
      itemCount: found.length,
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (context, i) {
        final member = found[i].member;
        return ListTile(
          title: Text(member.name),
          subtitle: Text(
            member.constituency.isEmpty ? member.party : member.constituency,
          ),
          onTap: () => close(context, found[i]),
        );
      },
    );
  }
}
