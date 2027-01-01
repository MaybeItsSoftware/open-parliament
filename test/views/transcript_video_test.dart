import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'package:open_parliament/models/parliament_live_event.dart';
import 'package:open_parliament/services/parliamentary_data_service.dart';
import 'package:open_parliament/services/theme_service.dart';
import 'package:open_parliament/utils/webview_media_guard.dart';
import 'package:open_parliament/views/transcript_view.dart';

import '../support/fake_web_view.dart';
import '../support/transcript_fake_service.dart';

class _VideoService extends FakeTranscriptDataService {
  _VideoService({super.debateTitle = 'Foreign Affairs'});

  @override
  Future<ParliamentLiveEvent?> findLiveEventForDebate({
    required String date,
    required String debateTitle,
    String? house,
  }) async => const ParliamentLiveEvent(
    guid: '63177be5-4f00-4a53-bbda-4cb4d403db3f',
    title: 'House of Commons',
  );
}

void main() {
  late FakeWebViewPlatform web;
  late GlobalKey<NavigatorState> navigator;

  setUp(() {
    web = FakeWebViewPlatform();
    WebViewPlatform.instance = web;
    navigator = GlobalKey<NavigatorState>();
  });

  /// Opens a debate from a home screen and shows its video.
  Future<FakeWebViewController> openVideo(
    WidgetTester tester, {
    String title = 'Foreign Affairs',
  }) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ThemeService()),
          Provider<ParliamentaryDataService>.value(
            value: _VideoService(debateTitle: title),
          ),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          navigatorObservers: [mediaRouteObserver],
          home: const Scaffold(),
        ),
      ),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder:
            (_) => const TranscriptView(
              date: '2024-11-04',
              displayDate: 'Monday, 4 November 2024',
            ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Show Parliament Live video'));
    await tester.pumpAndSettle();
    return web.controllers.single;
  }

  testWidgets('going back unloads the player', (tester) async {
    final player = await openVideo(tester);
    expect(player.loaded.last.host, 'videoplayback.parliamentlive.tv');

    navigator.currentState!.pop();
    await tester.pumpAndSettle();

    expect(player.loaded.last.toString(), 'about:blank');
  });

  testWidgets('a screen pushed over the debate holds playback', (tester) async {
    final player = await openVideo(tester);

    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold()),
    );
    await tester.pumpAndSettle();
    expect(player.scripts.last, holdMediaScript);

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(player.scripts.last, releaseMediaScript);
  });

  testWidgets('a sheet over the debate leaves it playing', (tester) async {
    final player = await openVideo(tester);
    final before = player.scripts.length;

    showModalBottomSheet<void>(
      context: navigator.currentContext!,
      builder: (_) => const SizedBox(height: 100),
    );
    await tester.pumpAndSettle();

    expect(player.scripts.skip(before), isNot(contains(holdMediaScript)));
  });

  testWidgets('backgrounding the app holds playback', (tester) async {
    final player = await openVideo(tester);
    final binding = tester.binding;

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    expect(player.scripts.last, holdMediaScript);

    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    expect(player.scripts.last, releaseMediaScript);
  });

  testWidgets('the Bill tab and closing the tray hold playback', (tester) async {
    final player = await openVideo(
      tester,
      title: 'Renters (Reform) Bill: Second Reading',
    );

    await tester.tap(find.text('Bill'));
    await tester.pumpAndSettle();
    expect(player.scripts.last, holdMediaScript);

    await tester.tap(find.text('Transcript'));
    await tester.pumpAndSettle();
    expect(player.scripts.last, releaseMediaScript);

    await tester.tap(find.byTooltip('Hide Parliament Live video'));
    await tester.pumpAndSettle();
    expect(player.scripts.last, holdMediaScript);
  });
}
