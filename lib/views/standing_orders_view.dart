import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/standing_order.dart';
import '../utils/standing_order_helpers.dart';
import '../utils/standing_orders_data.dart';

/// Where Parliament keeps the current wording of each House's orders.
const Map<String, String> _currentText = {
  'Commons':
      'https://www.parliament.uk/business/publications/commons/standing-orders-public11/',
  'Lords':
      'https://www.parliament.uk/business/publications/house-of-lords-publications/rules-and-guides-for-business/',
};

/// The orders in [house] matching [query]: a number ("24", "SO 24") finds that
/// order and its lettered neighbours; words are matched against titles and
/// section headings.
List<StandingOrder> searchStandingOrders(String query, String house) {
  final q = query.trim().toLowerCase();
  final number = RegExp(
    r'^(?:standing order|s\.o\.|so)?\s*(?:no\.?)?\s*(\d+[a-z]?)$',
  ).firstMatch(q)?.group(1);
  final words = q.split(RegExp(r'\s+'));
  return [
    for (final order in StandingOrdersData.allOrders)
      if (order.house == house &&
          (q.isEmpty ||
              (number != null
                  ? RegExp('^$number[a-z]?\$').hasMatch(
                      order.number.toLowerCase(),
                    )
                  : words.every(
                      '${order.title} ${order.section}'.toLowerCase().contains,
                    ))))
        order,
  ];
}

/// Directory of both Houses' Standing Orders, linking to the official text.
class StandingOrdersView extends StatefulWidget {
  const StandingOrdersView({super.key});

  @override
  State<StandingOrdersView> createState() => _StandingOrdersViewState();
}

class _StandingOrdersViewState extends State<StandingOrdersView> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Standing Orders'),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(112),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onTapOutside: (_) => FocusScope.of(context).unfocus(),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Number or subject',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(_search.clear),
                            ),
                      isDense: true,
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const TabBar(
                  tabs: [Tab(text: 'Commons'), Tab(text: 'Lords')],
                ),
              ],
            ),
          ),
        ),
        body: TabBarView(
          children: [
            for (final house in _currentText.keys)
              _HouseList(house: house, query: _search.text),
          ],
        ),
      ),
    );
  }
}

class _HouseList extends StatelessWidget {
  final String house;
  final String query;

  const _HouseList({required this.house, required this.query});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final orders = searchStandingOrders(query, house);

    // Section headings are strings; everything else is an order.
    final rows = <Object>[];
    var section = '';
    for (final order in orders) {
      if (order.section != section) rows.add(section = order.section);
      rows.add(order);
    }

    return ListView.builder(
      key: PageStorageKey(house),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(
        bottom: 24 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: rows.length + 1,
      itemBuilder: (context, index) {
        if (index == rows.length) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  orders.isEmpty
                      ? 'No $house Standing Order matches “${query.trim()}”.'
                      : 'Numbers and titles as Parliament published them on '
                          '${StandingOrdersData.asAt[house]}. Later changes '
                          'are in the current edition.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => unawaited(
                    launchUrl(
                      Uri.parse(_currentText[house]!),
                      mode: LaunchMode.inAppBrowserView,
                    ),
                  ),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('Current edition'),
                ),
              ],
            ),
          );
        }
        final row = rows[index];
        if (row is String) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
            child: Semantics(
              header: true,
              child: Text(
                row,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          );
        }
        final order = row as StandingOrder;
        return InkWell(
          onTap: () => unawaited(StandingOrderHelpers.read(order)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                SizedBox(
                  width: 52,
                  child: Text(
                    order.number,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Expanded(
                  child: Text(order.title, style: theme.textTheme.bodyLarge),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
