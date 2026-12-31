import 'package:shared_preferences/shared_preferences.dart';

/// The last few things searched for, newest first, kept on the device.
class RecentSearches {
  static const _key = 'recent_searches';
  static const limit = 8;

  const RecentSearches();

  Future<List<String>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_key) ?? const [];
  }

  /// Moves [term] to the top, ignoring case when matching. Returns the new list.
  Future<List<String>> add(String term) async {
    final value = term.trim();
    final current = await load();
    if (value.isEmpty) return current;
    final next = [
      value,
      for (final other in current)
        if (other.toLowerCase() != value.toLowerCase()) other,
    ].take(limit).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, next);
    return next;
  }
}
