// One-time cleanup for the anonymous usage statistics removed in group 5.
//
// Older builds kept a random install id and daily counters in these keys. The
// feature is gone, but the keys stay in an upgraded install's private storage
// until something deletes them. This is the only code that still names them;
// remove this file and the call in `app.dart` after a few releases.

import 'package:shared_preferences/shared_preferences.dart';

const _removedUsageKeys = <String>[
  'usage_stats_enabled',
  'usage_stats_noticed',
  'usage_stats_days',
  'usage_stats_iid',
  'usage_stats_iid_since',
  'usage_stats_failed_at',
  'usage_stats_closed_day',
  'usage_stats_v4_noticed',
  'usage_stats_v4_ledger',
];

/// Best effort: a failed cleanup must not affect startup.
Future<void> purgeRemovedUsagePrefs() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    for (final key in _removedUsageKeys) {
      if (prefs.containsKey(key)) await prefs.remove(key);
    }
  } catch (_) {}
}
