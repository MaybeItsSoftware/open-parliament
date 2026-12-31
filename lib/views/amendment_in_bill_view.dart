import 'dart:async';

import 'package:flutter/material.dart';

import '../models/amendment.dart';
import '../utils/amendment_placement.dart';
import '../utils/bill_text.dart';
import '../utils/party_colors.dart' as party_util;
import '../widgets/amendment_change.dart';
import '../widgets/common/screen_app_bar.dart';
import '../widgets/person_avatar.dart';

enum BillTextMode { changes, current, ifPassed }

/// One amendment shown inside the clause it changes.
class AmendmentInBillView extends StatefulWidget {
  final String billTitle;
  final List<BillLine> lines;

  /// Amendments that can all be placed in [lines], for previous and next.
  final List<Amendment> amendments;
  final int initial;

  /// Fetches the full text and explanatory statement.
  final Future<Amendment> Function(Amendment) load;

  const AmendmentInBillView({
    super.key,
    required this.billTitle,
    required this.lines,
    required this.amendments,
    required this.load,
    this.initial = 0,
  });

  @override
  State<AmendmentInBillView> createState() => _AmendmentInBillViewState();
}

class _AmendmentInBillViewState extends State<AmendmentInBillView> {
  late int _index = widget.initial;
  BillTextMode _mode = BillTextMode.changes;
  final _anchor = GlobalKey();
  Amendment? _full;
  bool _failed = false;

  Amendment get _listed => widget.amendments[_index];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final wanted = _listed;
    setState(() {
      _full = null;
      _failed = false;
    });
    try {
      final full = await widget.load(wanted);
      if (!mounted || wanted != _listed) return;
      setState(() => _full = full);
    } catch (_) {
      if (!mounted || wanted != _listed) return;
      setState(() => _failed = true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _anchor.currentContext;
      if (target != null) Scrollable.ensureVisible(target, alignment: 0.25);
    });
  }

  void _go(int step) {
    _index += step;
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    // The listed record has only two lines, enough to say where it goes.
    final amendment = _full ?? _listed;
    final placement = placeAmendment(widget.lines, amendment) ??
        placeAmendment(widget.lines, _listed)!;
    final anchor = widget.lines[placement.anchor];
    final part = anchor.clause != null
        ? 'clause ${anchor.clause}'
        : anchor.schedule != null
            ? 'schedule ${anchor.schedule}'
            : 'page ${anchor.page}';
    return Scaffold(
      appBar: ScreenAppBar(title: '${widget.billTitle}, $part'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<BillTextMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: BillTextMode.changes,
                    label: Text('Changes'),
                  ),
                  ButtonSegment(
                    value: BillTextMode.current,
                    label: Text('Current text'),
                  ),
                  ButtonSegment(
                    value: BillTextMode.ifPassed,
                    label: Text('If passed'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
            ),
          ),
          Expanded(
            child: _full == null && !_failed
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _text(placement, anchor),
                    ),
                  ),
          ),
          _panel(amendment),
        ],
      ),
    );
  }

  List<Widget> _text(AmendmentPlacement p, BillLine anchor) {
    // The whole clause or schedule, else the page.
    bool sameSection(BillLine l) => anchor.clause != null
        ? l.clause == anchor.clause
        : anchor.schedule != null
            ? l.schedule == anchor.schedule
            : l.page == anchor.page;
    final rows = <Widget>[];
    for (var i = 0; i < widget.lines.length; i++) {
      final line = widget.lines[i];
      if (!sameSection(line)) continue;
      final row = _line(i, line, p);
      if (row != null) {
        rows.add(
          i == p.anchor ? KeyedSubtree(key: _anchor, child: row) : row,
        );
      }
      if (p.insertAt?.line == i &&
          p.block.isNotEmpty &&
          _mode != BillTextMode.current) {
        rows.add(_block(p.block, line.indent));
      }
    }
    return rows;
  }

  TextStyle get _billStyle => TextStyle(
        fontFamily: 'serif',
        fontSize: 15,
        height: 1.55,
        color: Theme.of(context).colorScheme.onSurface,
      );

  /// A printed line with the change applied, or null if nothing is left of it.
  Widget? _line(int i, BillLine line, AmendmentPlacement p) {
    final length = line.text.length;
    var from = 0;
    var to = 0;
    final start = p.deleteFrom;
    final end = p.deleteTo;
    if (start != null && end != null && i >= start.line && i <= end.line) {
      from = i == start.line ? start.offset : 0;
      to = i == end.line ? end.offset : length;
    }
    // New words, when they run into this line.
    final at = p.insertAt != null && p.insertAt!.line == i && p.inline.isNotEmpty
        ? p.insertAt!.offset
        : null;
    final changes = _mode == BillTextMode.changes;

    final spans = <InlineSpan>[];
    void plain(int a, int b) {
      if (b > a) spans.add(TextSpan(text: line.text.substring(a, b)));
    }

    void removed() {
      if (to <= from || _mode == BillTextMode.ifPassed) return;
      spans.add(TextSpan(
        text: line.text.substring(from, to),
        style: changes ? removedStyle(context) : null,
      ));
    }

    void added() {
      if (at == null || _mode == BillTextMode.current) return;
      if (at > 0 && line.text[at - 1] != ' ') {
        spans.add(const TextSpan(text: ' '));
      }
      spans.add(TextSpan(
        text: p.inline,
        style: changes ? addedStyle(context) : null,
      ));
      if (at < length && !RegExp(r'[\s.,;:—]').hasMatch(line.text[at])) {
        spans.add(const TextSpan(text: ' '));
      }
    }

    final cuts = {0, length, from, to, if (at != null) at}.toList()..sort();
    for (var c = 0; c < cuts.length; c++) {
      final here = cuts[c];
      if (here == at) added();
      if (c + 1 == cuts.length) break;
      final next = cuts[c + 1];
      if (to > from && here >= from && next <= to) {
        if (here == from) removed();
      } else {
        plain(here, next);
      }
    }
    if (spans.every((s) => (s as TextSpan).text!.trim().isEmpty)) return null;
    return _printed(
      number: '${line.line}',
      indent: line.indent,
      child: Text.rich(
        TextSpan(children: spans),
        style: line.heading
            ? _billStyle.copyWith(fontWeight: FontWeight.w700)
            : _billStyle,
      ),
    );
  }

  Widget _block(List<AmendmentLine> block, int indent) {
    final style = _mode == BillTextMode.changes
        ? _billStyle.merge(addedStyle(context))
        : _billStyle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final l in block)
          _printed(
            number: '',
            indent: indent + l.indentation.clamp(0, 4),
            child: Text(
              [
                if (l.hangingIndentation != null)
                  amendmentText(l.hangingIndentation!),
                amendmentText(l.text),
              ].join(' '),
              style: l.text.contains('<b>')
                  ? style.copyWith(fontWeight: FontWeight.w700)
                  : style,
            ),
          ),
      ],
    );
  }

  Widget _printed({
    required String number,
    required int indent,
    required Widget child,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 26,
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              number,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        SizedBox(width: 10 + indent.clamp(0, 5) * 12.0),
        Expanded(child: child),
      ],
    );
  }

  Widget _panel(Amendment a) {
    final theme = Theme.of(context);
    final party = a.leadParty ?? '';
    final standing = a.decisionLabel?.toLowerCase() ?? 'not yet decided';
    final statement = amendmentText(a.explanatoryText ?? '');
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (a.leadMemberId != null || a.leadPhotoUrl != null) ...[
                    PersonAvatar(
                      imageUrl: a.leadPhotoUrl,
                      name: a.sponsors.firstOrNull ?? '',
                      color: party_util.partyColor(party),
                      size: 40,
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.sponsors.firstOrNull ?? 'No sponsor named',
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          party.isEmpty
                              ? '${standing[0].toUpperCase()}${standing.substring(1)}'
                              : '$party, $standing',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_failed)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => unawaited(_load()),
                    icon: const Icon(Icons.refresh),
                    label: const Text("Couldn't load it all. Try again"),
                  ),
                ),
              if (statement.isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.18,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(statement, style: theme.textTheme.bodyMedium),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _index > 0 ? () => _go(-1) : null,
                      icon: const Icon(Icons.chevron_left),
                      label: const Text('Previous'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _index < widget.amendments.length - 1
                          ? () => _go(1)
                          : null,
                      icon: const Icon(Icons.chevron_right),
                      iconAlignment: IconAlignment.end,
                      label: const Text('Next change'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
