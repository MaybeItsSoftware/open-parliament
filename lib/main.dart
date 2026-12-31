import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'services/boundary_service.dart';
import 'services/database_service.dart';
import 'services/parliamentary_data_service.dart';
import 'services/saved_speeches_service.dart';
import 'services/startup_prefetch_service.dart';
import 'services/theme_service.dart';
import 'services/party_service.dart';
import 'theme/app_theme.dart';
import 'utils/map_tiles.dart';
import 'utils/webview_media_guard.dart';
import 'views/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Android 15 draws behind the system bars anyway; older versions have to be
  // asked, or the gesture bar sits in its own strip under the bottom row.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }

  // isOptional: local dev runs fine without a .env — SENTRY_DSN just reads
  // as empty and Sentry stays disabled below.
  await dotenv.load(fileName: 'assets/env/.env', isOptional: true);
  final sentryDsn = dotenv.env['SENTRY_DSN'] ?? '';

  final themeService = ThemeService();
  final savedSpeechesService = SavedSpeechesService();
  final startupPrefetchService = StartupPrefetchService();
  // Independent of each other, so run concurrently: everything here delays
  // the first frame.
  await Future.wait([
    themeService.load(),
    savedSpeechesService.load(),
    startupPrefetchService.load(),
  ]);

  if (sentryDsn.isNotEmpty) {
    await SentryFlutter.init(
      (options) {
        options.dsn = sentryDsn;
        // Capture all transactions in debug, 20 % in production.
        options.tracesSampleRate = kDebugMode ? 1.0 : 0.2;
        options.environment = kDebugMode ? 'debug' : 'production';
        options.sendDefaultPii = false;
      },
      appRunner:
          () => _startApp(
            themeService: themeService,
            savedSpeechesService: savedSpeechesService,
            startupPrefetchService: startupPrefetchService,
          ),
    );
  } else {
    // No DSN configured — run without Sentry (local development).
    _startApp(
      themeService: themeService,
      savedSpeechesService: savedSpeechesService,
      startupPrefetchService: startupPrefetchService,
    );
  }
}

/// Launches the widget tree and kicks off optional startup prefetch.
void _startApp({
  required ThemeService themeService,
  required SavedSpeechesService savedSpeechesService,
  required StartupPrefetchService startupPrefetchService,
}) {
  runApp(
    OpenParliamentApp(
      themeService: themeService,
      savedSpeechesService: savedSpeechesService,
      startupPrefetchService: startupPrefetchService,
    ),
  );
  unawaited(deleteOldTileCache());
  unawaited(BoundaryService.deleteOldCache());
  // Keep the per-day sitting cache bounded. Runs after the first frame and
  // only touches days older than the recent window, so it can't race the
  // landing screen.
  unawaited(
    DatabaseService()
        .evictSittings()
        .then<void>((_) {})
        .catchError(
          (Object error, StackTrace stack) => FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              library: 'sitting cache eviction',
            ),
          ),
        ),
  );
  if (startupPrefetchService.prefetchOnStartup) {
    unawaited(
      _prefetchLatestContent().catchError((error, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'startup prefetch',
          ),
        );
      }),
    );
  }
}

/// Root widget for Open Parliament.
///
/// The app is structured around a local-first data strategy:
///  - Member profiles are cached in 'members.db' and refreshed every 30 days.
///  - Sitting transcripts are cached per-day in 'sitting_YYYY-MM-DD.db' files
///    and never re-fetched after the initial download.
///
/// See [ParliamentaryDataService] for full data-layer documentation.
class OpenParliamentApp extends StatelessWidget {
  final ThemeService themeService;
  final SavedSpeechesService savedSpeechesService;
  final StartupPrefetchService startupPrefetchService;

  const OpenParliamentApp({
    super.key,
    required this.themeService,
    required this.savedSpeechesService,
    required this.startupPrefetchService,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: themeService),
        ChangeNotifierProvider.value(value: savedSpeechesService),
        ChangeNotifierProvider.value(value: startupPrefetchService),
        Provider<ParliamentaryDataService>(
          create: (_) => ParliamentaryDataService(),
          dispose: (_, service) => service.dispose(),
        ),
        Provider<PartyService>(create: (_) => PartyService()),
      ],
      child: Consumer<ThemeService>(
        builder:
            (context, theme, _) => MaterialApp(
              builder: (context, child) {
                final dark = Theme.of(context).brightness == Brightness.dark;
                final icons = dark ? Brightness.light : Brightness.dark;
                return AnnotatedRegion<SystemUiOverlayStyle>(
                  value: SystemUiOverlayStyle(
                    statusBarColor: Colors.transparent,
                    statusBarIconBrightness: icons,
                    statusBarBrightness: Theme.of(context).brightness,
                    systemNavigationBarColor: Colors.transparent,
                    systemNavigationBarDividerColor: Colors.transparent,
                    systemNavigationBarIconBrightness: icons,
                    systemNavigationBarContrastEnforced: false,
                  ),
                  child: child!,
                );
              },
              title: 'Open Parliament',
              debugShowCheckedModeBanner: false,
              themeMode: theme.themeMode,
              navigatorObservers: [
                SentryNavigatorObserver(),
                mediaRouteObserver,
              ],
              theme: AppTheme.light,
              darkTheme: AppTheme.dark,
              home: const HomeShell(),
            ),
      ),
    );
  }
}

Future<void> _prefetchLatestContent() async {
  final service = ParliamentaryDataService();
  try {
    await Future.wait([
      service.fetchRecentBills(skip: 0),
      _prefetchLatestDebates(service),
    ], eagerError: false);
  } finally {
    service.dispose();
  }
}

Future<void> _prefetchLatestDebates(ParliamentaryDataService service) async {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final todayKey = _formatDate(today);
  final hasToday = await service.hasSittingData(todayKey);
  if (hasToday) {
    await service.getSpeeches(todayKey);
    return;
  }
  final previous = await service.getPreviousSittingDate(todayKey);
  if (previous == null) return;
  await service.getSpeeches(_formatDate(previous));
}

String _formatDate(DateTime day) {
  final y = day.year.toString().padLeft(4, '0');
  final m = day.month.toString().padLeft(2, '0');
  final d = day.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}
