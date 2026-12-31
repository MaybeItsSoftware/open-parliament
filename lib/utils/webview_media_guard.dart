import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Told when a screen is covered or uncovered. Registered on the app's
/// navigator so [WebViewMediaGuard] can tell when its route is hidden. Only
/// page routes count: a sheet or dialog leaves the video on screen.
final RouteObserver<PageRoute<dynamic>> mediaRouteObserver =
    RouteObserver<PageRoute<dynamic>>();

/// Pauses everything playing and holds it there. The listener catches media
/// that only starts after the page was hidden, such as an autoplaying player
/// that was still loading.
const String holdMediaScript = '''
(function(){
  window.__opHold = true;
  if (!window.__opGuard) {
    window.__opGuard = true;
    document.addEventListener('play', function(e){
      if (window.__opHold) e.target.pause();
    }, true);
  }
  document.querySelectorAll('video,audio').forEach(function(m){ m.pause(); });
})();
''';

/// Lifts the hold at the user's next touch on the page. Not before: the
/// Parliament Live player restarts by itself when the app comes back.
const String releaseMediaScript = '''
(function(){
  var lift = function(){ window.__opHold = false; };
  ['pointerdown','touchstart','keydown'].forEach(function(type){
    document.addEventListener(type, lift, {capture: true, once: true});
  });
})();
''';

/// Keeps a screen's web video from being heard once it can't be seen.
///
/// Disposing a [WebViewWidget] does not destroy the native web view: it lives
/// until the Dart controller is garbage collected, still playing. So on
/// [dispose] the page is unloaded. While the route is covered, the app is in
/// the background, or [mediaHidden] is true, playback is paused and held.
mixin WebViewMediaGuard<T extends StatefulWidget> on State<T>
    implements RouteAware {
  /// The web view to silence.
  WebViewController get mediaController;

  /// True when the screen itself has hidden the player.
  bool get mediaHidden => false;

  bool _covered = false;
  bool _backgrounded = false;
  bool _held = false;
  PageRoute<dynamic>? _route;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      // `inactive` alone (the notification shade, a system dialog) leaves the
      // video visible; `hide` is the app actually going away.
      onHide: () {
        _backgrounded = true;
        syncMedia();
      },
      onShow: () {
        _backgrounded = false;
        syncMedia();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _route) {
      _route = route;
      // The player can be built under a screen that was pushed while it loaded.
      _covered = route.secondaryAnimation?.isDismissed == false;
      mediaRouteObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    mediaRouteObserver.unsubscribe(this);
    _lifecycle.dispose();
    stopMedia(mediaController);
    super.dispose();
  }

  /// Applies the current visibility to the player.
  void syncMedia() {
    final hold = _covered || _backgrounded || mediaHidden;
    if (hold == _held) return;
    _held = hold;
    _run(hold ? holdMediaScript : releaseMediaScript);
  }

  /// Call when a new page has finished loading: it starts with no hold.
  void reapplyMediaHold() {
    if (_held) _run(holdMediaScript);
  }

  /// Unloads the page, which ends playback wherever it is, frames included.
  void stopMedia(WebViewController controller) {
    unawaited(
      controller.loadRequest(Uri.parse('about:blank')).catchError((_) {}),
    );
  }

  void _run(String script) {
    // Fails harmlessly while no page is loaded yet.
    unawaited(mediaController.runJavaScript(script).catchError((_) {}));
  }

  @override
  void didPushNext() {
    _covered = true;
    syncMedia();
  }

  @override
  void didPopNext() {
    _covered = false;
    syncMedia();
  }

  @override
  void didPush() {}

  @override
  void didPop() {
    // Stop as the screen starts to leave, not when the transition ends.
    _covered = true;
    syncMedia();
  }
}
