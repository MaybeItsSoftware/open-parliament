import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/member.dart';
import '../services/parliamentary_data_service.dart';
import '../utils/party_colors.dart' as party_util;
import '../viewmodels/member_viewmodel.dart';
import '../widgets/common/motion.dart';
import '../widgets/amendment_sheet.dart';
import '../widgets/common/party_cutout.dart';
import '../widgets/common/plain_row.dart';
import '../widgets/common/section_heading.dart';
import '../widgets/constituency_shape.dart';
import '../widgets/contribution_tile.dart' show formatContributionDate;
import 'bill_view.dart';
import 'constituency_view.dart';
import 'member_money_view.dart';
import 'member_speeches_view.dart';
import 'party_view.dart';

/// Profile page for a single parliamentary member.
///
/// Shows the portrait over the constituency's shape (Commons MPs), posts held,
/// recent speeches by debate, the register of interests and the voting record.
class MemberView extends StatefulWidget {
  final Member member;

  const MemberView({super.key, required this.member});

  @override
  State<MemberView> createState() => _MemberViewState();
}

class _MemberViewState extends State<MemberView> {
  late MemberViewModel _vm;
  final ScrollController _scrollController = ScrollController();
  bool _titleVisible = false;

  // Bill groups the user has collapsed in the voting record.
  final Set<String> _collapsedVoteGroups = {};

  bool _showEarlierPosts = false;

  // The app bar title appears once the header's name has scrolled away.
  static const double _collapseThreshold = 280;

  // Distance from the bottom at which the next page of votes is requested.
  static const double _loadMoreThreshold = 600;

  @override
  void initState() {
    super.initState();
    _vm = MemberViewModel(
      context.read<ParliamentaryDataService>(),
      member: widget.member,
    );
    unawaited(_vm.load());
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    final collapsed = _scrollController.offset > _collapseThreshold;
    if (collapsed != _titleVisible) {
      setState(() => _titleVisible = collapsed);
    }

    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - _loadMoreThreshold) {
      unawaited(_vm.loadMoreVotes());
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _vm,
      child: Consumer<MemberViewModel>(
        builder: (context, vm, _) {
          final pColor = party_util.partyColor(
            vm.member.partyAbbreviation.isNotEmpty
                ? vm.member.partyAbbreviation
                : vm.member.party,
          );

          return Scaffold(
            body: CustomScrollView(
              controller: _scrollController,
              slivers: [
                SliverAppBar(
                  pinned: true,
                  title: AnimatedOpacity(
                    opacity: _titleVisible ? 1 : 0,
                    duration:
                        reduceMotion(context) ? Duration.zero : motionDuration,
                    child: ExcludeSemantics(
                      excluding: !_titleVisible,
                      child: Text(vm.member.name),
                    ),
                  ),
                ),
                if (vm.isLoading)
                  const SliverFillRemaining(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (vm.error != null)
                  SliverFillRemaining(child: _buildError(vm))
                else ...[
                  SliverToBoxAdapter(
                    child: _buildHeader(context, vm, pColor),
                  ),
                  SliverToBoxAdapter(child: _buildActions(context, vm)),
                  if (vm.governmentPosts.isNotEmpty ||
                      vm.oppositionPosts.isNotEmpty)
                    SliverToBoxAdapter(child: _buildPostsSection(context, vm)),
                  if (vm.contributions.isNotEmpty) ...[
                    const SliverToBoxAdapter(
                      child: SectionHeading('Recent speeches'),
                    ),
                    SliverToBoxAdapter(child: _buildSpeeches(context, vm)),
                    if (vm.contributionsTotal > 1)
                      SliverToBoxAdapter(
                        child: _buildAllSpeechesRow(context, vm),
                      ),
                  ],
                  if (vm.votes.isNotEmpty) ...[
                    const SliverToBoxAdapter(
                      child: SectionHeading('Voting record'),
                    ),
                    _buildVotingList(context, vm),
                    if (vm.isLoadingMoreVotes)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        ),
                      ),
                  ],
                  if (vm.contributions.isEmpty &&
                      vm.governmentPosts.isEmpty &&
                      vm.oppositionPosts.isEmpty &&
                      vm.votes.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Center(
                          child: Text(
                            'No additional information available.',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 40)),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  // ─── Header ───────────────────────────────────────────────────────────────

  Widget _buildHeader(
    BuildContext context,
    MemberViewModel vm,
    Color pColor,
  ) {
    final member = vm.member;
    final since = vm.membershipStartDate?.year;
    final seat = vm.constituency;
    final role = vm.isLord
        ? 'member of the House of Lords'
        : seat != null && seat.isNotEmpty
            ? 'MP for $seat'
            : 'MP';
    var line = [member.party, role].where((s) => s.isNotEmpty).join(' ');
    if (since != null) line = '$line since $since';

    return Column(
      children: [
        SizedBox(
          height: 260,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (vm.constituencyBoundaries.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(32, 0, 32, 24),
                  child: ConstituencyShape(
                    boundaries: vm.constituencyBoundaries,
                    colour: pColor,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: PartyCutout(
                  memberId: member.id,
                  colour: pColor,
                  imageUrl: member.thumbnailUrl,
                  name: member.name,
                  // A full-height circle would hide the constituency map.
                  fallbackSize: vm.constituencyBoundaries.isEmpty ? null : 96,
                  fallbackAlignment: vm.constituencyBoundaries.isEmpty
                      ? null
                      : const Alignment(0.9, 1),
                ),
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          // The name opens the party page.
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Material(
              color: const Color(0xFF171D19),
              child: InkWell(
                onTap: member.party.isEmpty
                    ? null
                    : () => _openPartyPage(context, member.party),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 18, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        member.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      Text(
                        line,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The constituency and register buttons, both for Commons MPs only.
  Widget _buildActions(BuildContext context, MemberViewModel vm) {
    final seat = vm.constituency;
    if (vm.house != 1) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (seat != null && seat.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () => _openConstituency(context, vm),
              icon: const Icon(Icons.location_on_outlined),
              label: Text('$seat constituency', textAlign: TextAlign.center),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MemberMoneyView(
                  member: vm.member,
                  constituency: seat,
                ),
              ),
            ),
            icon: const Icon(Icons.payments_outlined),
            label: const Text(
              'Earnings and gifts',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  // ─── Posts section ────────────────────────────────────────────────────────

  /// Current posts, with earlier ones behind a button.
  Widget _buildPostsSection(BuildContext context, MemberViewModel vm) {
    final posts = [...vm.governmentPosts, ...vm.oppositionPosts]
      ..sort((a, b) {
        final aDate = a.startDate;
        final bDate = b.startDate;
        if (aDate == null && bDate == null) return 0;
        if (aDate == null) return 1;
        if (bDate == null) return -1;
        return bDate.compareTo(aDate); // newest first
      });
    final current = posts.where((p) => p.isCurrent).toList();
    final earlier = posts.where((p) => !p.isCurrent).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading('Posts'),
        for (final post in [...current, if (_showEarlierPosts) ...earlier])
          PlainRow(title: post.name, detail: _postYears(post)),
        if (!_showEarlierPosts && earlier.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: OutlinedButton(
              onPressed: () => setState(() => _showEarlierPosts = true),
              child: Text(
                'Show ${earlier.length} earlier '
                'post${earlier.length == 1 ? '' : 's'}',
              ),
            ),
          ),
      ],
    );
  }

  static String? _postYears(BiographyPost post) {
    final start = post.startDate?.year;
    final end = post.isCurrent ? 'now' : post.endDate?.year.toString();
    if (start == null) return null;
    return '$start to $end';
  }

  // ─── Speeches ─────────────────────────────────────────────────────────────

  Widget _buildSpeeches(BuildContext context, MemberViewModel vm) {
    return Column(
      children: [
        for (final debate in vm.recentDebates)
          PlainRow(
            title: debate.title,
            detail: debate.speeches.length == 1
                ? formatContributionDate(debate.date)
                : '${formatContributionDate(debate.date)}, '
                    '${debate.speeches.length} speeches',
            trailing: const Icon(Icons.chevron_right),
            // The oldest of them, so reading carries on from there.
            onTap: () => openContribution(context, debate.speeches.last),
          ),
      ],
    );
  }

  Widget _buildAllSpeechesRow(BuildContext context, MemberViewModel vm) {
    final total = vm.contributionsTotal.toString().replaceAllMapped(
          RegExp(r'\B(?=(\d{3})+(?!\d))'),
          (_) => ',',
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MemberSpeechesView(member: vm.member),
            ),
          ),
          child: Text('All speeches ($total)'),
        ),
      ),
    );
  }

  // ─── Voting record ────────────────────────────────────────────────────────

  /// Flattens the grouped voting record into a single sliver of header and
  /// vote rows, honouring which bill groups the user has collapsed.
  Widget _buildVotingList(BuildContext context, MemberViewModel vm) {
    final rows = <_VoteRow>[];
    for (final group in vm.voteGroups) {
      rows.add(_VoteHeaderRow(group));
      if (_collapsedVoteGroups.contains(group.title)) continue;
      for (var i = 0; i < group.votes.length; i++) {
        rows.add(
          _VoteEntryRow(group.votes[i], isLast: i == group.votes.length - 1),
        );
      }
    }

    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, i) {
          final row = rows[i];
          return switch (row) {
            _VoteHeaderRow(:final group) =>
            _buildVoteGroupHeader(context, vm, group),
            _VoteEntryRow(:final vote, :final isLast) =>
              _buildVoteRow(context, vm, vote, showDivider: !isLast),
          };
        },
        childCount: rows.length,
      ),
    );
  }

  Widget _buildVoteGroupHeader(
    BuildContext context,
    MemberViewModel vm,
    VoteGroup group,
  ) {
    final theme = Theme.of(context);
    final collapsed = _collapsedVoteGroups.contains(group.title);
    final count = group.votes.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => setState(() {
                // Toggle: remove returns false if it wasn't present, so add it.
                if (!_collapsedVoteGroups.remove(group.title)) {
                  _collapsedVoteGroups.add(group.title);
                }
              }),
              child: Row(
                children: [
                  Icon(
                    collapsed ? Icons.chevron_right : Icons.expand_more,
                    size: 22,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      group.title,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$count division${count == 1 ? '' : 's'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: () => unawaited(_openBillForVoteGroup(context, vm, group)),
            icon: const Icon(Icons.article_outlined),
            tooltip: 'Open bill',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildVoteRow(
    BuildContext context,
    MemberViewModel vm,
    MemberVote vote, {
    required bool showDivider,
  }) {
    final theme = Theme.of(context);
    // Aye = green, No = red; tellers supervise a lobby rather than casting a
    // counted vote, and "absent" covers divisions the member did not attend.
    final dark = theme.brightness == Brightness.dark;
    final (label, color) = switch (vote.position) {
      VotePosition.aye => ('Aye', theme.colorScheme.primary),
      VotePosition.no => (
        'No',
        dark ? const Color(0xFFFFB3B6) : const Color(0xFFB50938),
      ),
      VotePosition.teller => ('Teller', theme.colorScheme.onSurfaceVariant),
      VotePosition.absent => ('Absent', theme.colorScheme.onSurfaceVariant),
    };

    // The bill name lives in the group header; show only the per-division part
    // (after the colon) inside the group, falling back to the date alone.
    final colon = vote.title.indexOf(':');
    final detail =
        colon >= 0 ? vote.title.substring(colon + 1).trim() : null;
    final result = (vote.ayeCount != null && vote.noCount != null)
        ? 'Ayes ${vote.ayeCount}, Noes ${vote.noCount}'
        : null;
    final meta = result != null
        ? '${_formatDate(vote.date)}. $result'
        : _formatDate(vote.date);

    final tappable = vm.canShowAmendment(vote);
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(34, 8, 16, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 52),
            child: Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (detail != null && detail.isNotEmpty) ...[
                  Text(
                    detail,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w500),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  meta,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (showDivider) const Divider(height: 20),
                if (!showDivider) const SizedBox(height: 8),
              ],
            ),
          ),
          if (tappable)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 2),
              child: Icon(
                Icons.chevron_right,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
    if (!tappable) return row;
    return InkWell(
      onTap: () => _openAmendment(context, vm, vote, meta),
      child: row,
    );
  }

  void _openAmendment(
    BuildContext context,
    MemberViewModel vm,
    MemberVote vote,
    String meta,
  ) {
    final position = switch (vote.position) {
      VotePosition.aye => 'Voted Aye',
      VotePosition.no => 'Voted No',
      VotePosition.teller => 'Teller',
      VotePosition.absent => 'Did not vote',
    };
    unawaited(showAmendmentSheet(
      context,
      title: vote.title,
      subtitle: '$meta. $position',
      future: vm.amendmentFor(vote),
      onOpenBill: (billId) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BillView(
            billTitle: vote.title.split(':').first.trim(),
            billId: billId,
          ),
        ),
      ),
    ));
  }

  // ─── Error state ──────────────────────────────────────────────────────────

  Widget _buildError(MemberViewModel vm) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: 48,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 12),
            const Text('Could not load member details.'),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => unawaited(vm.load()),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Navigation ───────────────────────────────────────────────────────────

  void _openConstituency(BuildContext context, MemberViewModel vm) {
    final name = vm.constituency;
    if (name == null || name.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConstituencyView(
          constituencyName: name,
          member: vm.member,
          boundaries: vm.constituencyBoundaries,
        ),
      ),
    );
  }

  void _openPartyPage(BuildContext context, String partyName) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PartyView(partyName: partyName),
      ),
    );
  }

  Future<void> _openBillForVoteGroup(
    BuildContext context,
    MemberViewModel vm,
    VoteGroup group,
  ) async {
    final id = await vm.findBillIdForVoteGroup(group.title);
    if (!context.mounted) return;
    if (id == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No matching bill found.')),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BillView(billTitle: group.title, billId: id),
      ),
    );
  }

  // ─── Helpers ──────────────────────────────────────────────────────────────

  static String _formatDate(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }
}

/// A flattened row in the voting record: either a bill group header or a single
/// division beneath it.
sealed class _VoteRow {
  const _VoteRow();
}

class _VoteHeaderRow extends _VoteRow {
  final VoteGroup group;
  const _VoteHeaderRow(this.group);
}

class _VoteEntryRow extends _VoteRow {
  final MemberVote vote;
  final bool isLast;
  const _VoteEntryRow(this.vote, {required this.isLast});
}
