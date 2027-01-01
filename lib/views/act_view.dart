import 'dart:async';

import 'package:flutter/material.dart';

import '../models/act.dart';
import '../services/legislation_service.dart';
import '../utils/act_text.dart';
import '../utils/house_colors.dart';
import '../utils/uk_dates.dart';
import '../widgets/common/plain_row.dart';
import '../widgets/common/section_heading.dart';
import 'document_reader_view.dart';

/// An Act: what it covers, when it takes effect and how long it took.
class ActView extends StatefulWidget {
  final Act act;

  /// For tests.
  final LegislationService? service;

  const ActView({super.key, required this.act, this.service});

  @override
  State<ActView> createState() => _ActViewState();
}

class _ActViewState extends State<ActView> {
  static const _shownHeadings = 6;

  late final LegislationService _service;
  ActText? _text;
  bool _textFailed = false;
  List<PassageSitting> _passage = const [];
  bool _allHeadings = false;

  Act get act => widget.act;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? LegislationService();
    unawaited(_loadText());
    unawaited(_loadPassage());
  }

  @override
  void dispose() {
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  Future<void> _loadText() async {
    setState(() => _textFailed = false);
    try {
      final text = await _service.fetchActText(act);
      if (mounted) setState(() => _text = text);
    } catch (_) {
      if (mounted) setState(() => _textFailed = true);
    }
  }

  Future<void> _loadPassage() async {
    try {
      final passage = await _service.fetchPassage(act);
      if (mounted) setState(() => _passage = passage);
    } catch (_) {
      // The section is left out.
    }
  }

  void _read(String title, Uri url) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BillDocumentReaderView(title: title, url: url),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = _text;
    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  act.title,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Law since ${longDate(act.date)}',
                  style: theme.textTheme.bodyLarge?.copyWith(fontSize: 15),
                ),
              ],
            ),
          ),
          if (text == null && !_textFailed)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_textFailed)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Text("Couldn't load what the Act says."),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => unawaited(_loadText()),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          if (text != null) ...[..._covers(text), ..._takesEffect(text)],
          ..._timeTaken(),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: FilledButton(
              onPressed: () => _read(act.title, act.url),
              child: const Text('Read the Act'),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _covers(ActText text) {
    final headings = text.headings;
    if (headings.isEmpty) return const [];
    // Don't offer a button to reveal just one or two more.
    final collapse = !_allHeadings && headings.length > _shownHeadings + 2;
    return [
      const SectionHeading('What it covers'),
      for (final h in collapse ? headings.take(_shownHeadings) : headings)
        PlainRow(
          title: h.title,
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _read(act.title, h.url),
        ),
      if (collapse)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: OutlinedButton(
            onPressed: () => setState(() => _allHeadings = true),
            child: Text('Show all ${headings.length}'),
          ),
        ),
    ];
  }

  List<Widget> _takesEffect(ActText text) {
    if (text.commencement.isEmpty) return const [];
    final rows = parseCommencement(text.commencement, act.date);
    final theme = Theme.of(context);
    return [
      const SectionHeading('When it takes effect'),
      if (rows == null)
        // Not a form that can be summarised safely: the Act's own words.
        for (final wording in text.commencement)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              wording,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
          )
      else
        for (final row in rows)
          PlainRow(
            title: row.title,
            detail: row.detail,
            leading: Icon(
              row.inForce ? Icons.check_circle_outline : Icons.schedule,
              color: row.inForce
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outline,
            ),
          ),
    ];
  }

  List<Widget> _timeTaken() {
    final runs = passageRuns(_passage);
    if (runs.isEmpty) return const [];
    final start = runs.first.start;
    return [
      SectionHeading(timeToPass(start, act.date)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: PassageBar(runs: runs, assent: act.date),
      ),
    ];
  }
}

/// A timeline from first reading to Royal Assent, coloured by House.
class PassageBar extends StatelessWidget {
  final List<PassageRun> runs;
  final DateTime assent;

  const PassageBar({super.key, required this.runs, required this.assent});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final commons = dark ? const Color(0xFF4CB57A) : HouseColors.commons;
    final lords = dark ? const Color(0xFFE5677F) : HouseColors.lords;
    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final start = runs.first.start;
    Widget key(Color colour, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 10, height: 10, color: colour),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 12.5)),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        Semantics(
          label: [
            for (final r in runs)
              '${r.house} from ${shortDate(r.start)} to ${shortDate(r.end)}',
            'Royal Assent ${shortDate(assent)}',
          ].join(', '),
          child: CustomPaint(
            size: const Size(double.infinity, 16),
            painter: _PassagePainter(
              runs: runs,
              assent: assent,
              commons: commons,
              lords: lords,
              gap: scheme.outlineVariant,
              ink: scheme.onSurface,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(shortDate(start), style: small),
            Text(shortDate(assent), style: small),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            key(commons, 'Commons'),
            key(lords, 'Lords'),
            key(scheme.onSurface, 'Royal Assent'),
          ],
        ),
      ],
    );
  }
}

class _PassagePainter extends CustomPainter {
  final List<PassageRun> runs;
  final DateTime assent;
  final Color commons;
  final Color lords;
  final Color gap;
  final Color ink;

  _PassagePainter({
    required this.runs,
    required this.assent,
    required this.commons,
    required this.lords,
    required this.gap,
    required this.ink,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final start = runs.first.start;
    final span = assent.difference(start).inHours + 24;
    double x(DateTime d) => size.width * d.difference(start).inHours / span;
    void bar(double left, double width, Color colour) => canvas.drawRect(
          Rect.fromLTWH(left, 0, width, size.height),
          Paint()..color = colour,
        );
    bar(0, size.width, gap);
    for (final run in runs) {
      final left = x(run.start);
      final width = x(run.end.add(const Duration(days: 1))) - left;
      // A single day still needs to be seen.
      bar(left, width < 2 ? 2 : width - 1,
          run.house == 'Lords' ? lords : commons);
    }
    bar(size.width - 2, 2, ink);
  }

  @override
  bool shouldRepaint(_PassagePainter old) =>
      old.runs != runs || old.assent != assent || old.commons != commons;
}
