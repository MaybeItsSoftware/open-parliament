import 'package:flutter/material.dart';

import '../models/member.dart';
import '../models/register_interest.dart';
import '../services/interests_service.dart';
import '../utils/party_colors.dart' as party_util;
import '../widgets/common/underline_tabs.dart';
import '../widgets/contribution_tile.dart' show formatContributionDate;
import '../widgets/person_avatar.dart';

/// An MP's earnings, gifts, visits and donations.
class MemberMoneyView extends StatefulWidget {
  final Member member;
  final String? constituency;
  final InterestsService? service;

  const MemberMoneyView({
    super.key,
    required this.member,
    this.constituency,
    this.service,
  });

  @override
  State<MemberMoneyView> createState() => _MemberMoneyViewState();
}

class _MemberMoneyViewState extends State<MemberMoneyView> {
  late final InterestsService _service = widget.service ?? InterestsService();
  late Future<MoneyRegister> _register = _load();

  Future<MoneyRegister> _load() => _service.fetchRegister(widget.member.id);

  @override
  Widget build(BuildContext context) {
    final member = widget.member;
    final colour = party_util.partyColor(
      member.partyAbbreviation.isNotEmpty
          ? member.partyAbbreviation
          : member.party,
    );
    final seat = widget.constituency ?? member.constituency;
    final theme = Theme.of(context);
    return DefaultTabController(
      length: MoneyKind.values.length,
      child: Scaffold(
        appBar: AppBar(),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  PersonAvatar(
                    imageUrl: member.thumbnailUrl,
                    name: member.name,
                    color: colour,
                    size: 52,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          member.name,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          [
                            member.party,
                            if (seat.isNotEmpty) 'MP for $seat',
                          ].where((s) => s.isNotEmpty).join(', '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Builder(
              builder:
                  (context) => UnderlineTabs.controlled(
                    labels: const [
                      'Earnings',
                      'Gifts',
                      'Visits',
                      'Donations',
                    ],
                    controller: DefaultTabController.of(context),
                  ),
            ),
            Expanded(
              child: FutureBuilder<MoneyRegister>(
                future: _register,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final register = snapshot.data;
                  if (register == null) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Could not load the register.'),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed:
                                () => setState(() {
                                  _register = _load();
                                }),
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    );
                  }
                  return TabBarView(
                    children: [
                      for (final kind in MoneyKind.values)
                        _MoneyTab(
                          kind: kind,
                          register: register,
                          colour: colour,
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoneyTab extends StatefulWidget {
  final MoneyKind kind;
  final MoneyRegister register;
  final Color colour;

  const _MoneyTab({
    required this.kind,
    required this.register,
    required this.colour,
  });

  @override
  State<_MoneyTab> createState() => _MoneyTabState();
}

class _MoneyTabState extends State<_MoneyTab>
    with AutomaticKeepAliveClientMixin {
  static const _preview = 6;
  bool _showAll = false;

  @override
  bool get wantKeepAlive => true;

  String _note(int count) {
    String n(String one, String many) => '$count ${count == 1 ? one : many}';
    return switch (widget.kind) {
      MoneyKind.earnings =>
        'Outside earnings registered since July 2024. '
            'Regular payments are counted once.',
      MoneyKind.gifts =>
        '${n('gift', 'gifts')} and hospitality on the current register',
      MoneyKind.visits =>
        '${n('visit', 'visits')} paid for by others, on the current register',
      MoneyKind.donations =>
        '${n('donation', 'donations')} on the current register',
    };
  }

  String get _empty => switch (widget.kind) {
    MoneyKind.earnings => 'No outside earnings on the current register.',
    MoneyKind.gifts => 'No gifts on the current register.',
    MoneyKind.visits => 'No visits on the current register.',
    MoneyKind.donations => 'No donations on the current register.',
  };

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final entries = widget.register.entries(widget.kind);
    final shown = _showAll ? entries : entries.take(_preview).toList();
    final largest = entries.fold<double>(
      0,
      (max, e) => (e.amount ?? 0) > max ? e.amount! : max,
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (entries.isEmpty)
          Padding(padding: const EdgeInsets.all(16), child: Text(_empty))
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatPounds(widget.register.total(widget.kind)),
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontSize: 40,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                  ),
                ),
                Text(_note(entries.length), style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        for (final entry in shown)
          _MoneyRow(
            entry: entry,
            barColour: widget.colour,
            fraction:
                widget.kind == MoneyKind.earnings && largest > 0
                    ? (entry.amount ?? 0) / largest
                    : null,
          ),
        if (shown.length < entries.length)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: OutlinedButton(
              onPressed: () => setState(() => _showAll = true),
              child: Text('Show ${entries.length - shown.length} more'),
            ),
          ),
        if (widget.kind == MoneyKind.gifts)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(
              'Official gifts to ministers are not on this register. The '
              'government publishes them separately.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ),
      ],
    );
  }
}

/// Payer and amount, then detail and date. Tap to read a long detail in full.
class _MoneyRow extends StatefulWidget {
  final MoneyEntry entry;
  final Color barColour;

  /// Share of the largest earning, drawn as a bar; null for no bar.
  final double? fraction;

  const _MoneyRow({
    required this.entry,
    required this.barColour,
    this.fraction,
  });

  @override
  State<_MoneyRow> createState() => _MoneyRowState();
}

class _MoneyRowState extends State<_MoneyRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entry = widget.entry;
    final small = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12.5,
      height: 1.35,
      color: theme.colorScheme.onSurfaceVariant,
    );
    final title = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 14.5,
      fontWeight: FontWeight.w500,
    );
    final amount = entry.amount;
    final date = entry.date;
    final fraction = widget.fraction;
    return InkWell(
      onTap: () => setState(() => _open = !_open),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(entry.title, style: title)),
                if (amount != null) ...[
                  const SizedBox(width: 12),
                  Text(
                    formatPounds(amount),
                    style: title?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ],
            ),
            if (entry.detail.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  entry.detail,
                  style: small,
                  maxLines: _open ? null : 2,
                  overflow: _open ? null : TextOverflow.ellipsis,
                ),
              ),
            // An earning covers many payments, so its date waits for a tap.
            if (date != null && (fraction == null || _open))
              Text(
                fraction == null
                    ? formatContributionDate(date)
                    : 'Latest payment ${formatContributionDate(date)}',
                style: small,
              ),
            if (fraction != null && fraction > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: fraction.clamp(0.015, 1.0),
                  child: Container(height: 6, color: widget.barColour),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
