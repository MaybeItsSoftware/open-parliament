import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/saved_speech.dart';
import 'package:open_parliament/services/parliamentary_data_service.dart';
import 'package:open_parliament/services/recent_searches_service.dart';
import 'package:open_parliament/services/saved_speeches_service.dart';
import 'package:open_parliament/services/startup_prefetch_service.dart';
import 'package:open_parliament/services/theme_service.dart';
import 'package:open_parliament/theme/app_theme.dart';
import 'package:open_parliament/views/saved_speeches_view.dart';
import 'package:open_parliament/views/search_view.dart';
import 'package:open_parliament/views/settings_view.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Service extends Fake implements ParliamentaryDataService {}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('recent searches: newest first, no repeats, capped', () async {
    const recent = RecentSearches();
    for (var i = 0; i < 10; i++) {
      await recent.add('term $i');
    }
    await recent.add('  TERM 5 ');
    await recent.add('   ');
    final list = await recent.load();
    expect(list, hasLength(RecentSearches.limit));
    expect(list.first, 'TERM 5');
    expect(list.where((t) => t.toLowerCase() == 'term 5'), hasLength(1));
  });

  testWidgets('search opens the keyboard and lists recent searches',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'recent_searches': ['Wigan'],
    });
    await tester.pumpWidget(Provider<ParliamentaryDataService>.value(
      value: _Service(),
      child: const MaterialApp(home: SearchView()),
    ));
    await tester.pumpAndSettle();

    expect(tester.testTextInput.isVisible, isTrue);
    expect(find.text('Search Parliament'), findsOneWidget);
    expect(find.text('Recent'), findsOneWidget);
    expect(find.text('Wigan'), findsOneWidget);
  });

  testWidgets('search keyboard can be put away, so the tabs are reachable',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'recent_searches': ['Wigan'],
    });
    await tester.pumpWidget(Provider<ParliamentaryDataService>.value(
      value: _Service(),
      child: const MaterialApp(home: SearchView()),
    ));
    await tester.pumpAndSettle();

    Future<void> reopen() async {
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
    }

    await tester.tap(find.byTooltip('Close keyboard'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.byTooltip('Close keyboard'), findsNothing);

    await reopen();
    await tester.tapAt(tester.getCenter(find.byType(Scaffold)) +
        const Offset(0, 150));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);

    // A list too short to scroll still closes it when dragged.
    await reopen();
    await tester.drag(find.text('Wigan'), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('settings: theme segments and the clear cache list',
      (tester) async {
    final theme = ThemeService();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: theme),
        ChangeNotifierProvider(create: (_) => StartupPrefetchService()),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const SettingsView()),
    ));

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(theme.themeMode, ThemeMode.dark);
    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    expect(theme.themeMode, ThemeMode.system);

    await tester.tap(find.text('Clear cached data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear cached councillors'));
    await tester.pumpAndSettle();
    expect(find.text('Clear cached councillors?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('saved row shows debate and date, with a menu button',
      (tester) async {
    final saved = SavedSpeechesService();
    await saved.toggle(SavedSpeech(
      speechId: '1',
      date: '2026-12-17',
      displayDate: 'Thursday, 17 December 2026',
      debateId: 'd',
      debateTitle: 'Topical Questions',
      speakerName: 'Lisa Nandy',
      speechText: 'Merry Christmas to you, Mr Speaker.',
      savedAt: DateTime(2026, 12, 18),
    ));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: saved,
      child: const MaterialApp(home: SavedSpeechesView()),
    ));

    expect(find.text('Topical Questions, 17 Dec'), findsOneWidget);
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });
}
