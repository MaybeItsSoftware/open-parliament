import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/member.dart';
import '../services/bill_text_service.dart';
import '../services/parliamentary_data_service.dart';
import '../utils/party_colors.dart' as party_util;
import '../utils/uk_dates.dart';
import '../viewmodels/bill_viewmodel.dart';
import '../widgets/common/plain_row.dart';
import '../widgets/common/section_heading.dart';
import '../widgets/common/underline_tabs.dart';
import '../widgets/person_avatar.dart';
import 'bill_amendments_view.dart';
import 'document_reader_view.dart';
import 'member_view.dart';

export 'document_reader_view.dart';

/// Detail page for a single bill.
class BillView extends StatelessWidget {
  final String billTitle;
  final int? billId;

  const BillView({super.key, required this.billTitle, this.billId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          Builder(
            builder: (context) => IconButton(
              icon: const Icon(Icons.share),
              tooltip: 'Share',
              onPressed: () => unawaited(_share(context)),
            ),
          ),
        ],
      ),
      body: BillDetailPane(billTitle: billTitle, billId: billId),
    );
  }

  Future<void> _share(BuildContext context) async {
    final id = billId ??
        await context.read<ParliamentaryDataService>().findBillId(billTitle);
    final link = id == null ? '' : '\nhttps://bills.parliament.uk/bills/$id';
    await Share.share('$billTitle$link');
  }
}

/// The one plain sentence saying where a bill has got to.
String billStatusSentence(Bill bill) {
  final house = bill.currentHouse == 'Commons' || bill.currentHouse == 'Lords'
      ? ' in the ${bill.currentHouse}'
      : '';
  final stage = bill.currentStageDescription?.trim() ?? '';
  final status = switch (bill.status) {
    BillStatus.act => 'Now an Act of Parliament.',
    BillStatus.defeated => 'Defeated$house.',
    BillStatus.withdrawn => 'Withdrawn.',
    BillStatus.inProgress =>
      stage.isEmpty
          ? 'Before Parliament.'
          : 'At ${stage[0].toLowerCase()}${stage.substring(1)}$house.',
  };
  final updated = bill.lastUpdate;
  return updated == null
      ? status
      : '$status Updated ${mediumDate(updated)}.';
}

/// Reusable scrollable pane displaying a single bill: status, text, sponsors,
/// progress and documents.
///
/// Used directly as the body of [BillView] and embedded as the swipable
/// secondary page in the transcript view when viewing a debate about a bill.
class BillDetailPane extends StatefulWidget {
  final String billTitle;
  final int? billId;

  /// For tests.
  final BillTextService? textService;

  const BillDetailPane({
    super.key,
    required this.billTitle,
    this.billId,
    this.textService,
  });

  @override
  State<BillDetailPane> createState() => _BillDetailPaneState();
}

class _BillDetailPaneState extends State<BillDetailPane> {
  late BillViewModel _vm;
  late final BillTextService _texts;
  int _tab = 0;
  int _amendments = 0;

  @override
  void initState() {
    super.initState();
    _texts = widget.textService ?? BillTextService();
    _vm = BillViewModel(
      context.read<ParliamentaryDataService>(),
      billTitle: widget.billTitle,
      billId: widget.billId,
    );
    unawaited(_load());
  }

  Future<void> _load() async {
    await _vm.load();
    final id = _vm.billId;
    final stage = _vm.currentStageId;
    if (!mounted ||
        id == null ||
        stage == null ||
        _vm.bill?.status != BillStatus.inProgress) {
      return;
    }
    try {
      final count = await _texts.countAmendments(id, stage);
      if (mounted) setState(() => _amendments = count);
    } catch (_) {
      // The button just doesn't appear.
    }
  }

  @override
  void dispose() {
    _vm.dispose();
    if (widget.textService == null) _texts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _vm,
      child: Consumer<BillViewModel>(
        builder: (context, vm, _) {
          if (vm.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (vm.error != null && vm.bill == null) {
            return _buildError(vm);
          }
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              _buildHeader(context, vm),
              if (vm.bill?.sponsors.isNotEmpty == true)
                ..._buildSponsors(context, vm.bill!.sponsors),
              const SizedBox(height: 8),
              UnderlineTabs(
                labels: [
                  'Progress',
                  vm.publications.isEmpty
                      ? 'Documents'
                      : 'Documents (${vm.publications.length})',
                ],
                selected: _tab,
                onSelected: (i) => setState(() => _tab = i),
              ),
              if (_tab == 0)
                ..._buildProgress(context, vm)
              else
                ..._buildDocuments(context, vm),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader(BuildContext context, BillViewModel vm) {
    final theme = Theme.of(context);
    final bill = vm.bill;
    final title =
        bill?.shortTitle.isNotEmpty == true ? bill!.shortTitle : widget.billTitle;
    final summary = bill?.summary?.trim() ?? '';
    final about = summary.isNotEmpty ? summary : bill?.longTitle.trim() ?? '';
    final html = vm.billHtmlUrl;
    final pdf = vm.billPdfUrl;
    final body = theme.textTheme.bodyLarge?.copyWith(
      fontSize: 15,
      height: 1.45,
      letterSpacing: 0,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (bill != null) ...[
            const SizedBox(height: 8),
            Text(billStatusSentence(bill), style: body),
          ],
          if (about.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(about, style: body),
          ],
          if (html != null || pdf != null) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                if (html != null)
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _read(context, title, html),
                      icon: const Icon(Icons.menu_book_outlined, size: 20),
                      label: const Text('Read bill'),
                    ),
                  ),
                if (html != null && pdf != null) const SizedBox(width: 10),
                if (pdf != null)
                  OutlinedButton.icon(
                    onPressed: () => _openExternal(pdf),
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
                    label: const Text('PDF'),
                  ),
              ],
            ),
          ],
          if (_amendments > 0) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BillAmendmentsView(
                    billTitle: title,
                    billId: vm.billId!,
                    stageId: vm.currentStageId!,
                    textUrl: vm.billHtmlUrl,
                  ),
                ),
              ),
              icon: const Icon(Icons.difference_outlined, size: 20),
              label: Text('Amendments ($_amendments)'),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildSponsors(BuildContext context, List<BillSponsor> sponsors) {
    return [
      SectionHeading(sponsors.length > 1 ? 'Sponsors' : 'Sponsor'),
      for (final sponsor in sponsors)
        PlainRow(
          title: sponsor.name,
          detail: _sponsorDetail(sponsor),
          // A department or other body has no profile, so no circle.
          leading: sponsor.memberId == null ? null : PersonAvatar(
            imageUrl: sponsor.photoUrl,
            name: sponsor.name,
            color: party_util.partyColor(sponsor.party ?? ''),
            size: 40,
          ),
          trailing: sponsor.memberId == null
              ? null
              : const Icon(Icons.chevron_right),
          onTap: sponsor.memberId == null
              ? null
              : () => _openMember(context, sponsor),
        ),
    ];
  }

  static String? _sponsorDetail(BillSponsor sponsor) {
    final parts = [
      if (sponsor.party?.isNotEmpty == true) sponsor.party!,
      if (sponsor.constituency?.isNotEmpty == true)
        sponsor.constituency == 'Life peer'
            ? 'life peer'
            : sponsor.constituency!,
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }

  /// Stages newest first, dated by their sittings. The bill's news is one
  /// article that Parliament rewrites in place under its original date, so the
  /// newest sits under the latest stage to have sat.
  List<Widget> _buildProgress(BuildContext context, BillViewModel vm) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final latest = vm.stages.where((s) => s.lastSitting(today) != null).firstOrNull;
    final news = vm.news.firstOrNull;
    if (vm.stages.isEmpty && vm.news.isEmpty) {
      return [_notice(context, 'No progress recorded yet.')];
    }
    return [
      for (final stage in vm.stages)
        _entry(
          context,
          date: switch ((stage.lastSitting(today), stage.nextSitting(today))) {
            (final past?, _) => mediumDate(past),
            (null, final next?) => 'Scheduled ${mediumDate(next)}',
            _ => null,
          },
          title: stage.house.isEmpty || stage.house == 'Unassigned'
              ? stage.description
              : '${stage.description}, ${stage.house}',
          body: stage == latest ? news?.content : null,
        ),
      for (final item in vm.news.skip(latest == null ? 0 : 1))
        _entry(
          context,
          date: item.date == null ? null : mediumDate(item.date!),
          title: item.title,
          body: item.content,
        ),
    ];
  }

  Widget _entry(
    BuildContext context, {
    required String? date,
    required String title,
    String? body,
  }) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (date != null)
            Text(
              date,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          if (title.isNotEmpty)
            Text(
              title,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
              ),
            ),
          if (body != null && body.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                body,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildDocuments(BuildContext context, BillViewModel vm) {
    return [
      if (vm.publications.isEmpty)
        _notice(context, 'No documents published for this bill yet.'),
      for (final publication in vm.publications)
        _buildDocument(context, publication),
      if (vm.billPageUrl != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: OutlinedButton.icon(
            onPressed: () => _openExternal(vm.billPageUrl!),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('View on bills.parliament.uk'),
          ),
        ),
    ];
  }

  Widget _buildDocument(BuildContext context, BillPublication pub) {
    final web = pub.htmlFile != null
        ? Uri.parse(pub.htmlFile!.getDownloadUrl(pub.id))
        : pub.htmlLink != null
            ? Uri.parse(pub.htmlLink!.url)
            : null;
    final pdf = pub.pdfFile != null
        ? Uri.parse(pub.pdfFile!.getDownloadUrl(pub.id))
        : pub.pdfLink != null
            ? Uri.parse(pub.pdfLink!.url)
            : null;
    final other = pub.links.where((l) => l.url.isNotEmpty).firstOrNull;
    final VoidCallback? open = web != null
        ? () => _read(context, pub.title, web)
        : pdf != null
            ? () => _openExternal(pdf)
            : other != null
                ? () => _openExternal(Uri.parse(other.url))
                : null;
    final detail = [
      if (pub.publicationType != null) pub.publicationType!.name,
      if (pub.house.isNotEmpty) pub.house,
      if (pub.displayDate != null) mediumDate(pub.displayDate!),
    ].join(', ');
    return PlainRow(
      title: pub.title,
      detail: detail.isEmpty ? null : detail,
      onTap: open,
      trailing: web != null && pdf != null
          ? IconButton(
              icon: const Icon(Icons.picture_as_pdf_outlined),
              tooltip: 'PDF',
              onPressed: () => _openExternal(pdf),
            )
          : null,
    );
  }

  Widget _notice(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );

  void _openExternal(Uri url) =>
      unawaited(launchUrl(url, mode: LaunchMode.externalApplication));

  void _read(BuildContext context, String title, Uri url) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BillDocumentReaderView(title: title, url: url),
      ),
    );
  }

  void _openMember(BuildContext context, BillSponsor sponsor) {
    final member = Member(
      id: sponsor.memberId!,
      name: sponsor.name,
      party: sponsor.party ?? '',
      partyAbbreviation: '',
      thumbnailUrl: sponsor.photoUrl,
    );
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MemberView(member: member)),
    );
  }

  Widget _buildError(BillViewModel vm) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              vm.error ?? 'Could not load bill details.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => unawaited(_load()),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
