import 'dart:async';

import 'package:flutter/material.dart';

import '../models/act.dart';
import '../services/legislation_service.dart';
import '../utils/act_text.dart';
import '../utils/uk_dates.dart';
import '../widgets/common/motion.dart';
import 'act_view.dart';

/// Acts by month of Royal Assent, newest first.
class ActsTab extends StatefulWidget {
  /// For tests.
  final LegislationService? service;

  const ActsTab({super.key, this.service});

  @override
  State<ActsTab> createState() => _ActsTabState();
}

class _ActsTabState extends State<ActsTab> {
  late final LegislationService _service;
  final _scroll = ScrollController();
  final List<Act> _acts = [];
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? LegislationService();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 300 && !_failed) unawaited(_more());
    });
    unawaited(_more());
  }

  @override
  void dispose() {
    _scroll.dispose();
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  Future<void> _more() async {
    if (_loading || !_hasMore) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final next = await _service.fetchActs(page: _page + 1);
      if (!mounted) return;
      _page++;
      _acts.addAll(next.acts);
      _hasMore = next.hasMore;
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _refresh() async {
    try {
      final first = await _service.fetchActs();
      if (!mounted) return;
      setState(() {
        _acts
          ..clear()
          ..addAll(first.acts);
        _page = 1;
        _hasMore = first.hasMore;
        _failed = false;
      });
    } catch (_) {
      // Keep what is shown.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_acts.isEmpty) {
      if (_loading) return const Center(child: CircularProgressIndicator());
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_failed ? "Couldn't load Acts." : 'No Acts found.'),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () {
                _hasMore = true;
                unawaited(_more());
              },
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: SettleScope(
        child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _acts.length + (_hasMore ? 1 : 0),
        itemBuilder: (context, i) => SettleIn(
          index: i,
          child: Builder(builder: (context) {
          if (i == _acts.length) return _footer();
          final act = _acts[i];
          final previous = i == 0 ? null : _acts[i - 1].date;
          final row = _ActRow(act);
          if (previous != null &&
              previous.year == act.date.year &&
              previous.month == act.date.month) {
            return row;
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: Theme.of(context).colorScheme.surfaceContainer,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 7),
                child: Semantics(
                  header: true,
                  child: Text(
                    '${monthNames[act.date.month - 1]} ${act.date.year}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              row,
            ],
          );
          }),
        ),
        ),
      ),
    );
  }

  Widget _footer() => Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: _loading
              ? const CircularProgressIndicator()
              : OutlinedButton(
                  onPressed: () => unawaited(_more()),
                  child: const Text('Show older Acts'),
                ),
        ),
      );
}

class _ActRow extends StatelessWidget {
  final Act act;
  const _ActRow(this.act);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final line = plainActLine(act.longTitle);
    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ActView(act: act)),
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 34),
              child: Column(
                children: [
                  Text(
                    '${act.date.day}',
                    style: const TextStyle(
                      fontSize: 22,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    shortMonth(act.date),
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    act.shortName,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (line.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        line,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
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
