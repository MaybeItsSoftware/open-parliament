import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/council.dart';
import '../models/councillor.dart';
import '../models/councillor_profile.dart';
import '../models/member.dart';
import '../services/parliamentary_data_service.dart';
import '../services/recent_searches_service.dart';
import '../utils/area_match.dart';
import '../utils/council_control.dart';
import '../utils/party_colors.dart' as party_util;
import '../viewmodels/constituency_map_viewmodel.dart';
import '../viewmodels/search_viewmodel.dart';
import '../widgets/common/drag_closes_keyboard.dart';
import '../widgets/common/plain_row.dart';
import '../widgets/common/screen_app_bar.dart';
import '../widgets/common/section_heading.dart';
import '../widgets/person_avatar.dart';
import 'bill_view.dart';
import 'constituency_map_view.dart';
import 'council_view.dart';
import 'member_view.dart';
import 'transcript_view.dart';

class SearchView extends StatefulWidget {
  /// Fires when the Search tab is selected again, to reopen the keyboard.
  final Listenable? focusRequests;

  const SearchView({super.key, this.focusRequests});

  @override
  State<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<SearchView> {
  late SearchViewModel _vm;
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final RecentSearches _recentSearches = const RecentSearches();
  List<String> _recent = const [];

  @override
  void initState() {
    super.initState();
    _vm = SearchViewModel(context.read<ParliamentaryDataService>());
    _controller.addListener(_onQueryChanged);
    widget.focusRequests?.addListener(_onFocusRequested);
    _recentSearches.load().then((recent) {
      if (mounted) setState(() => _recent = recent);
    });
  }

  void _onQueryChanged() {
    // The controller also reports cursor moves; don't search again for those.
    if (_controller.text == _vm.query) return;
    _vm.updateQuery(_controller.text);
  }

  void _onFocusRequested() {
    // Leave the keyboard down when there are results to read.
    if (_controller.text.isNotEmpty) return;
    // The tab is only focusable once it is the visible one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> _remember(String term) async {
    final recent = await _recentSearches.add(term);
    if (mounted) setState(() => _recent = recent);
  }

  void _searchAgain(String term) {
    _controller.value = TextEditingValue(
      text: term,
      selection: TextSelection.collapsed(offset: term.length),
    );
    _remember(term);
  }

  /// Opens a search result, keeping its name in the recent searches.
  void _openResult(String name, Widget Function() screen) {
    _remember(name);
    _focusNode.unfocus();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen()));
  }

  @override
  void dispose() {
    widget.focusRequests?.removeListener(_onFocusRequested);
    _controller.removeListener(_onQueryChanged);
    _focusNode.dispose();
    _controller.dispose();
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _vm,
      child: Consumer<SearchViewModel>(
        builder: (context, vm, _) {
          return Scaffold(
            appBar: const ScreenAppBar(title: 'Search'),
            // The keyboard covers the tab bar, so a tap on anything that isn't
            // a control has to put it away.
            body: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _focusNode.unfocus,
              child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                    controller: _controller,
                    focusNode: _focusNode,
                    autofocus: true,
                    onSubmitted: (value) {
                      if (value.trim().length >= 2) _remember(value);
                    },
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search Parliament',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: vm.query.trim().isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Icons.close),
                              onPressed: () => _controller.clear(),
                            ),
                    ),
                  ),
                      ),
                      ListenableBuilder(
                        listenable: _focusNode,
                        builder: (context, _) => _focusNode.hasFocus
                            ? IconButton(
                                tooltip: 'Close keyboard',
                                icon: const Icon(Icons.keyboard_hide_outlined),
                                onPressed: _focusNode.unfocus,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
                if (vm.isLoading)
                  const LinearProgressIndicator(minHeight: 2),
                Expanded(
                  child: DragClosesKeyboard(
                    child: _buildResults(context, vm),
                  ),
                ),
              ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildResults(BuildContext context, SearchViewModel vm) {
    if (vm.query.trim().isEmpty) return _buildRecent();
    if (vm.isQueryShort) {
      return _buildPrompt(
        context,
        'Type at least 2 characters to search.',
      );
    }

    final results = vm.results;
    final children = <Widget>[];

    if (vm.error != null) {
      children.add(_buildErrorBanner(context, vm.error!));
      children.add(const SizedBox(height: 12));
    }

    if (results.isEmpty && !vm.isLoading) {
      children.add(_buildPrompt(context, 'No results found.'));
      return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: children,
      );
    }

    _addSection(
      context,
      children,
      title: 'Members',
      count: results.members.length,
      tiles: [
        for (final member in results.members)
          _memberTile(context, member: member),
      ],
    );

    _addSection(
      context,
      children,
      title: 'Constituencies',
      count: results.constituencies.length,
      tiles: [
        for (final constituency in results.constituencies)
          _constituencyTile(context, constituency: constituency),
      ],
    );

    _addSection(
      context,
      children,
      title: 'Councils',
      count: results.councils.length,
      tiles: [
        for (final council in results.councils)
          _councilTile(context, council: council),
      ],
    );

    _addSection(
      context,
      children,
      title: 'Councillors',
      count: results.councillors.length,
      tiles: [
        for (final councillor in results.councillors)
          _councillorTile(context, vm: vm, result: councillor),
      ],
      footer: results.councillors.isNotEmpty
          ? 'Source: OpenCouncilData (CC BY-SA 4.0)'
          : null,
    );

    _addSection(
      context,
      children,
      title: 'Bills',
      count: results.bills.length,
      tiles: [
        for (final bill in results.bills) _billTile(context, bill: bill),
      ],
    );

    _addSection(
      context,
      children,
      title: 'Debates',
      count: results.debates.length,
      tiles: [
        for (final debate in results.debates)
          _debateTile(context, debate: debate),
      ],
      footer: results.debates.isNotEmpty
          ? 'Matches debate titles across Hansard, newest first.'
          : null,
    );

    if (children.isEmpty && vm.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: children,
    );
  }

  Widget _buildRecent() {
    if (_recent.isEmpty) return const SizedBox.shrink();
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SectionHeading('Recent'),
        for (final term in _recent)
          PlainRow(
            title: term,
            leading: const Icon(Icons.history),
            trailing: const Icon(Icons.north_west),
            onTap: () => _searchAgain(term),
          ),
      ],
    );
  }

  Widget _buildPrompt(BuildContext context, String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ),
    );
  }

  Widget _buildErrorBanner(BuildContext context, String message) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.error_outline,
            color: Theme.of(context).colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
            ),
          ),
        ],
      ),
    );
  }

  void _addSection(
    BuildContext context,
    List<Widget> children, {
    required String title,
    required int count,
    required List<Widget> tiles,
    String? footer,
  }) {
    if (tiles.isEmpty) return;
    children.add(_sectionHeader(context, title, count));
    children.addAll(tiles);
    if (footer != null) {
      children.add(const SizedBox(height: 6));
      children.add(
        Text(
          footer,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      );
    }
    children.add(const SizedBox(height: 16));
  }

  Widget _sectionHeader(BuildContext context, String title, int count) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        '$title ($count)',
        style: Theme.of(context)
            .textTheme
            .titleSmall
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _memberTile(BuildContext context, {required Member member}) {
    final isLord = member.constituency.isEmpty;
    final parts = <String>[];
    if (member.party.isNotEmpty) parts.add(member.party);
    if (isLord) {
      parts.add('House of Lords');
    } else if (member.constituency.isNotEmpty) {
      parts.add('MP for ${member.constituency}');
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: _memberAvatar(member),
      title: Text(member.name),
      subtitle: parts.isNotEmpty ? Text(parts.join(', ')) : null,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _openResult(
        member.name,
        () => MemberView(member: member),
      ),
    );
  }

  Widget _memberAvatar(Member member) {
    final partyKey =
        member.partyAbbreviation.isNotEmpty ? member.partyAbbreviation : member.party;
    return PersonAvatar(
      imageUrl: member.thumbnailUrl,
      name: member.name,
      color: party_util.partyColor(partyKey),
    );
  }

  Widget _constituencyTile(
    BuildContext context, {
    required ConstituencySearchResult constituency,
  }) {
    final subtitleParts = <String>[
      'MP: ${constituency.member.name}',
    ];
    if (constituency.member.party.isNotEmpty) {
      subtitleParts.add(constituency.member.party);
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(constituency.name),
      subtitle: Text(subtitleParts.join(', ')),
      trailing: const Icon(Icons.map_outlined),
      onTap: () => _openResult(
        constituency.name,
        () => ConstituencyMapView(
            focusAreaName: constituency.name,
            initialMode: MapMode.constituency,
          ),
      ),
    );
  }

  Widget _councilTile(BuildContext context, {required Council council}) {
    final subtitleParts = <String>[
      if (council.type.isNotEmpty) council.type,
      controlDisplayName(council.control),
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.account_balance_outlined),
      title: Text(council.name),
      subtitle: Text(subtitleParts.join(', ')),
      trailing: const Icon(Icons.map_outlined),
      onTap: () => _openResult(
        council.name,
        () => ConstituencyMapView(
            focusAreaName: council.name,
            initialMode: MapMode.council,
          ),
      ),
    );
  }

  Widget _councillorTile(
    BuildContext context, {
    required SearchViewModel vm,
    required CouncillorSearchResult result,
  }) {
    final councillor = result.councillor;
    final subtitleParts = <String>[];
    if (councillor.role != CouncillorRole.councillor) {
      subtitleParts.add(councillor.roleLabel);
    }
    if (councillor.council.isNotEmpty) subtitleParts.add(councillor.council);
    if (councillor.ward.isNotEmpty) subtitleParts.add(councillor.ward);
    final displayParty =
        councillor.party.isNotEmpty || !isCityOfLondonCouncil(councillor.council)
            ? councillor.party
            : 'Independent';
    if (displayParty.isNotEmpty) subtitleParts.add(displayParty);
    final council = result.council;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: FutureBuilder<CouncillorProfile?>(
        future: vm.profileFor(councillor),
        builder: (context, snapshot) {
          final profile = snapshot.data;
          return PersonAvatar(
            imageUrl: profile?.thumbnailUrl ?? profile?.imageUrl,
            name: councillor.name,
            color: party_util.partyColor(displayParty),
          );
        },
      ),
      title: Text(councillor.name),
      subtitle: subtitleParts.isNotEmpty ? Text(subtitleParts.join(', ')) : null,
      trailing:
          council != null ? const Icon(Icons.chevron_right) : const SizedBox(),
      onTap: council == null
          ? null
          : () {
              final list = vm.councillorsForCouncil(councillor.council);
              _openResult(
                councillor.name,
                () => CouncilView(
                  council: council,
                  councillors: Future<List<Councillor>>.value(list),
                ),
              );
            },
    );
  }

  Widget _billTile(BuildContext context, {required BillSearchResult bill}) {
    final subtitleParts = <String>[];
    if (bill.house.isNotEmpty) subtitleParts.add(bill.house);
    if (bill.stage?.isNotEmpty == true) subtitleParts.add(bill.stage!);
    if (bill.lastUpdate != null) {
      subtitleParts.add('Updated ${_shortDate(bill.lastUpdate!)}');
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.article_outlined),
      title: Text(bill.title),
      subtitle: subtitleParts.isNotEmpty ? Text(subtitleParts.join(', ')) : null,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _openResult(
        bill.title,
        () => BillView(billTitle: bill.title, billId: bill.id),
      ),
    );
  }

  Widget _debateTile(
    BuildContext context, {
    required DebateSearchResult debate,
  }) {
    final subtitleParts = <String>[];
    final date = debate.dateValue;
    if (date != null) subtitleParts.add(_shortDate(date));
    if (debate.house.isNotEmpty) subtitleParts.add(debate.house);
    final section = debate.section ?? '';
    // Hansard search gives "Commons Chamber" alongside house "Commons" —
    // don't repeat the house.
    if (section.isNotEmpty && !section.startsWith(debate.house)) {
      subtitleParts.add(section);
    }
    final displayDate = date != null ? _friendlyDate(date) : debate.date;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.forum_outlined),
      title: Text(debate.title),
      subtitle: subtitleParts.isNotEmpty ? Text(subtitleParts.join(', ')) : null,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _openResult(
        debate.title,
        () => TranscriptView(
            date: debate.date,
            displayDate: displayDate,
            initialDebateId: debate.debateId,
          ),
      ),
    );
  }

  static String _shortDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  static String _friendlyDate(DateTime day) {
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${weekdays[day.weekday - 1]}, ${day.day} '
        '${months[day.month - 1]} ${day.year}';
  }
}
