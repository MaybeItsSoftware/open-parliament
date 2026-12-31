import 'dart:async';

import 'package:flutter/material.dart';

import '../models/amendment.dart';
import '../services/bill_text_service.dart';
import '../utils/amendment_placement.dart';
import '../utils/bill_text.dart';
import '../widgets/amendment_change.dart';
import '../widgets/amendment_sheet.dart';
import '../widgets/common/drag_closes_keyboard.dart';
import '../widgets/common/section_heading.dart';
import '../widgets/common/underline_tabs.dart';
import 'amendment_in_bill_view.dart';

/// All the amendments tabled at a bill's current stage.
class BillAmendmentsView extends StatefulWidget {
  final String billTitle;
  final int billId;
  final int stageId;

  /// The bill's text as a web page, when there is one.
  final Uri? textUrl;

  /// For tests.
  final BillTextService? service;

  const BillAmendmentsView({
    super.key,
    required this.billTitle,
    required this.billId,
    required this.stageId,
    this.textUrl,
    this.service,
  });

  @override
  State<BillAmendmentsView> createState() => _BillAmendmentsViewState();
}

class _BillAmendmentsViewState extends State<BillAmendmentsView> {
  late final BillTextService _service;
  late Future<(List<Amendment>, List<BillLine>)> _loading;
  int _tab = 0;
  String? _query;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? BillTextService();
    _loading = _load();
  }

  @override
  void dispose() {
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  Future<(List<Amendment>, List<BillLine>)> _load() async {
    final url = widget.textUrl;
    // Without the text, every amendment is still readable on its own.
    final text = url == null
        ? Future.value(const <BillLine>[])
        : _service
            .fetchBillText(url)
            .catchError((Object _) => const <BillLine>[]);
    final amendments =
        _service.fetchAmendments(widget.billId, widget.stageId);
    return (await amendments, await text);
  }

  Future<Amendment> _detail(Amendment a) =>
      _service.fetchAmendment(widget.billId, widget.stageId, a.amendmentId);

  void _open(
    Amendment amendment,
    List<Amendment> shown,
    List<BillLine> text,
  ) {
    // Otherwise the keyboard comes back on returning here.
    FocusManager.instance.primaryFocus?.unfocus();
    if (placeAmendment(text, amendment) == null) {
      unawaited(showAmendmentSheet(
        context,
        title: widget.billTitle,
        subtitle: amendmentPlace(amendment),
        future: _detail(amendment).then(
          (full) => DivisionAmendment(
            amendment: full,
            billId: widget.billId,
          ),
        ),
      ));
      return;
    }
    final placeable = [
      for (final a in shown)
        if (placeAmendment(text, a) != null) a,
    ];
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AmendmentInBillView(
          billTitle: widget.billTitle,
          lines: text,
          amendments: placeable,
          initial: placeable.indexOf(amendment),
          load: _detail,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(List<Amendment>, List<BillLine>)>(
      future: _loading,
      builder: (context, snapshot) {
        final data = snapshot.data;
        return Scaffold(
          appBar: AppBar(
            title: _query == null
                ? Text(data == null
                    ? 'Amendments'
                    : 'Amendments (${data.$1.length})')
                : TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Search amendments',
                      border: InputBorder.none,
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
            actions: [
              IconButton(
                icon: Icon(_query == null ? Icons.search : Icons.close),
                tooltip: _query == null ? 'Search' : 'Close search',
                onPressed: () =>
                    setState(() => _query = _query == null ? '' : null),
              ),
            ],
            bottom: UnderlineTabs(
              labels: const ['By clause', 'By person', 'Decided'],
              selected: _tab,
              onSelected: (i) {
                FocusManager.instance.primaryFocus?.unfocus();
                setState(() => _tab = i);
              },
            ),
          ),
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: snapshot.connectionState != ConnectionState.done
                ? const Center(child: CircularProgressIndicator())
                : data == null
                    ? _error()
                    : DragClosesKeyboard(child: _list(data.$1, data.$2)),
          ),
        );
      },
    );
  }

  Widget _error() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text("Couldn't load the amendments."),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => setState(() {
                _loading = _load();
              }),
              child: const Text('Try again'),
            ),
          ],
        ),
      );

  Widget _list(List<Amendment> all, List<BillLine> text) {
    final query = (_query ?? '').trim().toLowerCase();
    var shown = [
      for (final a in all)
        if (_tab != 2 || a.decision != 'NoDecision')
          if (query.isEmpty ||
              [
                ...a.lines.map((l) => amendmentText(l.text)),
                ...a.sponsors,
                amendmentPlace(a),
              ].join(' ').toLowerCase().contains(query))
            a,
    ];
    final byPerson = _tab == 1;
    String person(Amendment a) =>
        a.sponsors.isEmpty ? 'No sponsor named' : a.sponsors.first;
    if (byPerson) {
      // Stable, so each person's amendments stay in bill order.
      final order = {for (var i = 0; i < shown.length; i++) shown[i]: i};
      shown = [...shown]..sort((a, b) {
          final names = person(a).compareTo(person(b));
          return names != 0 ? names : order[a]!.compareTo(order[b]!);
        });
    }
    if (shown.isEmpty) {
      return Center(
        child: Text(
          query.isNotEmpty
              ? 'No amendments match.'
              : _tab == 2
                  ? 'None decided yet.'
                  : 'No amendments.',
        ),
      );
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: shown.length,
      itemBuilder: (context, i) {
        final a = shown[i];
        final row = _row(a, shown, text, withSponsor: !byPerson);
        if (byPerson && (i == 0 || person(shown[i - 1]) != person(a))) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [SectionHeading(person(a)), row],
          );
        }
        return row;
      },
    );
  }

  Widget _row(
    Amendment a,
    List<Amendment> shown,
    List<BillLine> text, {
    required bool withSponsor,
  }) {
    final theme = Theme.of(context);
    final detail = [
      amendmentPlace(a, withSponsor: withSponsor),
      if (_tab == 2 && a.decisionLabel != null) a.decisionLabel!.toLowerCase(),
    ].join(', ');
    return InkWell(
      onTap: () => _open(a, shown, text),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    amendmentSnippet(context, a),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                      letterSpacing: 0,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: theme.colorScheme.outline),
          ],
        ),
      ),
    );
  }
}
