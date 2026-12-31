import 'package:flutter/foundation.dart';

import '../services/parliamentary_data_service.dart';

/// Backs the settings screen. Settings has no observable state of its own
/// (theme is managed by `ThemeService`), so this is essentially a typed
/// action sink that keeps the view from importing services directly.
class SettingsViewModel extends ChangeNotifier {
  final ParliamentaryDataService _service;

  SettingsViewModel(this._service);

  /// Deletes all cached sitting databases. Returns the number wiped.
  Future<int> clearCachedDebates() => _service.wipeDebateCache();


  /// Deletes cached council data (councillors + control). Returns files removed.
  Future<int> clearCouncilData() => _service.clearCouncilData();

  /// Clears cached MP profiles. Returns the number of profiles removed.
  Future<int> clearCachedMembers() => _service.clearCachedMembers();

  /// Clears cached bills and laws downloads. Returns the number of items cleared.
  Future<int> clearBillsCache() async => _service.clearBillsCache();
}
