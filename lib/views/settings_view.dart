import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/parliamentary_data_service.dart';
import '../services/startup_prefetch_service.dart';
import '../services/theme_service.dart';
import '../viewmodels/settings_viewmodel.dart';
import '../widgets/common/plain_row.dart';
import '../widgets/common/screen_app_bar.dart';
import '../widgets/common/section_heading.dart';

class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeService>();
    final startupPrefetch = context.watch<StartupPrefetchService>();

    return Scaffold(
      appBar: const ScreenAppBar(title: 'Settings'),
      body: ListView(
        children: [
          const SectionHeading('Theme'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: SegmentedButton<ThemeMode>(
              expandedInsets: EdgeInsets.zero,
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('System')),
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
              ],
              selected: {theme.themeMode},
              onSelectionChanged: (modes) => theme.setThemeMode(modes.first),
            ),
          ),
          const SectionHeading('Data'),
          MergeSemantics(
            child: PlainRow(
              title: 'Preload latest bills and debates',
              detail: 'At launch',
              trailing: Switch(
                value: startupPrefetch.prefetchOnStartup,
                onChanged: startupPrefetch.setPrefetchOnStartup,
              ),
              onTap:
                  () => startupPrefetch.setPrefetchOnStartup(
                    !startupPrefetch.prefetchOnStartup,
                  ),
            ),
          ),
          PlainRow(
            title: 'Clear cached data',
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _chooseCache(context),
          ),
          if (kDebugMode) ...[
            const SectionHeading('Debug'),
            PlainRow(
              title: 'Verify Sentry setup',
              onTap:
                  () =>
                      throw StateError(
                        'Sentry verification: this is a test exception',
                      ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _chooseCache(BuildContext context) async {
    final option = await showModalBottomSheet<_CacheOption>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder:
          (sheetContext) => SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final option in _cacheOptions)
                    PlainRow(
                      title: option.title,
                      onTap: () => Navigator.of(sheetContext).pop(option),
                    ),
                ],
              ),
            ),
          ),
    );
    if (option == null || !context.mounted) return;
    await _confirmClear(context, option);
  }

  Future<void> _confirmClear(BuildContext context, _CacheOption option) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${option.title}?'),
        content: Text(option.confirmBody),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!context.mounted) return;

    final vm = SettingsViewModel(context.read<ParliamentaryDataService>());
    final count = await option.clear(vm);

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(option.resultMessage(count))),
    );
  }
}

/// One clearable cache, describing how it appears in the list, what its
/// confirmation says, the action that clears it, and how to report the result.
class _CacheOption {
  final String title;
  final String confirmBody;
  final Future<int> Function(SettingsViewModel) clear;
  final String Function(int count) resultMessage;

  const _CacheOption({
    required this.title,
    required this.confirmBody,
    required this.clear,
    required this.resultMessage,
  });
}

const List<_CacheOption> _cacheOptions = [
  _CacheOption(
    title: 'Clear cached debates',
    confirmBody: 'All downloaded transcripts will be deleted from this device. '
        'They can be re-fetched from the internet.',
    clear: _clearDebates,
    resultMessage: _debatesResult,
  ),
  _CacheOption(
    title: 'Clear cached maps',
    confirmBody: 'Stored map boundaries will be deleted. They will be '
        're-downloaded the next time you open the map.',
    clear: _clearMaps,
    resultMessage: _mapsResult,
  ),
  _CacheOption(
    title: 'Clear cached councillors',
    confirmBody: 'Stored councillor and council control data will be deleted, '
        'then re-downloaded when next needed.',
    clear: _clearCouncils,
    resultMessage: _councilsResult,
  ),
  _CacheOption(
    title: 'Clear cached MPs',
    confirmBody: 'Stored MP profiles will be deleted, then re-downloaded the '
        'next time members are shown.',
    clear: _clearMembers,
    resultMessage: _membersResult,
  ),
  _CacheOption(
    title: 'Clear cached bills & laws',
    confirmBody: 'Downloaded bills, acts and law details will be cleared from this device, '
        'and re-fetched when next requested.',
    clear: _clearBills,
    resultMessage: _billsResult,
  ),
];

// Top-level tear-offs so the option list can stay `const`.
Future<int> _clearDebates(SettingsViewModel vm) => vm.clearCachedDebates();
Future<int> _clearMaps(SettingsViewModel vm) => vm.clearMapBoundaries();
Future<int> _clearCouncils(SettingsViewModel vm) => vm.clearCouncilData();
Future<int> _clearMembers(SettingsViewModel vm) => vm.clearCachedMembers();
Future<int> _clearBills(SettingsViewModel vm) => vm.clearBillsCache();

String _debatesResult(int count) => count == 0
    ? 'No cached debates found.'
    : 'Cleared $count cached debate${count == 1 ? '' : 's'}.';
String _mapsResult(int count) =>
    count == 0 ? 'No cached maps found.' : 'Cleared cached maps.';
String _councilsResult(int count) => count == 0
    ? 'No cached councillor data found.'
    : 'Cleared cached councillor data.';
String _membersResult(int count) => count == 0
    ? 'No cached MPs found.'
    : 'Cleared $count cached MP profile${count == 1 ? '' : 's'}.';
String _billsResult(int count) => count == 0
    ? 'No cached bill/law downloads found.'
    : 'Cleared cached bills & laws data.';
