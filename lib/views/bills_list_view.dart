import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/legislation_service.dart';
import '../services/parliamentary_data_service.dart';
import '../utils/uk_dates.dart';
import '../viewmodels/bills_list_viewmodel.dart';
import '../widgets/common/motion.dart';
import '../widgets/common/plain_row.dart';
import '../widgets/common/screen_app_bar.dart';
import '../widgets/common/underline_tabs.dart';
import 'acts_tab.dart';
import 'bill_view.dart';
import 'search_view.dart';

/// Bills before Parliament, those coming up, and the Acts they became.
class BillsListView extends StatefulWidget {
  /// For tests.
  final LegislationService? legislation;

  const BillsListView({super.key, this.legislation});

  @override
  State<BillsListView> createState() => _BillsListViewState();
}

class _BillsListViewState extends State<BillsListView> {
  int _tab = 0;
  final Set<int> _opened = {0};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: ScreenAppBar(
        title: 'Bills',
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: 'Search',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SearchView()),
            ),
          ),
        ],
        bottom: UnderlineTabs(
          labels: const ['Recent', 'Coming up', 'Acts'],
          selected: _tab,
          onSelected: (i) => setState(() {
            _tab = i;
            _opened.add(i);
          }),
        ),
      ),
      // Each tab loads when first opened and keeps its scroll position.
      body: TabTransition(
        index: _tab,
        sideways: true,
        child: IndexedStack(
          index: _tab,
          children: [
            const _BillList(comingUp: false),
            _opened.contains(1)
                ? const _BillList(comingUp: true)
                : const SizedBox.shrink(),
            _opened.contains(2)
                ? ActsTab(service: widget.legislation)
                : const SizedBox.shrink(),
          ],
        ),
      ),
    );
  }
}

class _BillList extends StatefulWidget {
  final bool comingUp;
  const _BillList({required this.comingUp});

  @override
  State<_BillList> createState() => _BillListState();
}

class _BillListState extends State<_BillList> {
  late BillsListViewModel _vm;
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _vm = BillsListViewModel(context.read<ParliamentaryDataService>());
    _scrollController.addListener(_onScroll);
    if (widget.comingUp) {
      _vm.toggleComingUp(true);
    } else {
      unawaited(_vm.load());
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _vm.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      unawaited(_vm.loadMore());
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        if (_vm.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }
        if (_vm.bills.isEmpty) return _buildEmpty();
        return RefreshIndicator(
          onRefresh: _vm.load,
          child: SettleScope(
            child: ListView.builder(
            controller: _scrollController,
            itemCount: _vm.bills.length + (_vm.hasMore ? 1 : 0),
            itemBuilder: (context, i) {
              if (i == _vm.bills.length) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              return SettleIn(index: i, child: _buildRow(_vm.bills[i]));
            },
            ),
          ),
        );
      },
    );
  }

  Widget _buildRow(BillListItem bill) {
    final stage = bill.stageDescription ?? '';
    final detail = [
      if (bill.house.isNotEmpty && bill.house != 'Unassigned') bill.house,
      if (stage.isNotEmpty) '${stage[0].toLowerCase()}${stage.substring(1)}',
    ].join(', ');
    final date = widget.comingUp ? bill.nextSitting : bill.lastUpdate;
    return PlainRow(
      title: bill.title,
      detail: detail.isEmpty
          ? null
          : detail[0].toUpperCase() + detail.substring(1),
      trailing: date == null ? null : Text(shortDate(date)),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BillView(billTitle: bill.title, billId: bill.id),
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_vm.error ?? 'No bills found.', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => unawaited(_vm.load()),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
