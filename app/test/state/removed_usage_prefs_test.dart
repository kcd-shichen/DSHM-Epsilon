import 'package:dsh_app/state/removed_usage_prefs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('drops the removed usage statistics keys and keeps everything else', () async {
    SharedPreferences.setMockInitialValues({
      'usage_stats_enabled': false,
      'usage_stats_noticed': true,
      'usage_stats_v4_noticed': false,
      'usage_stats_v4_ledger': '{"iid":"old","days":{}}',
      'usage_stats_iid': 'old',
      'theme_mode': 'dark',
    });

    await purgeRemovedUsagePrefs();

    final prefs = await SharedPreferences.getInstance();
    for (final key in const [
      'usage_stats_enabled',
      'usage_stats_noticed',
      'usage_stats_days',
      'usage_stats_iid',
      'usage_stats_iid_since',
      'usage_stats_failed_at',
      'usage_stats_closed_day',
      'usage_stats_v4_noticed',
      'usage_stats_v4_ledger',
    ]) {
      expect(prefs.containsKey(key), isFalse, reason: key);
    }
    expect(prefs.getString('theme_mode'), 'dark');

    // A second launch has nothing left to do.
    await purgeRemovedUsagePrefs();
    expect(prefs.getString('theme_mode'), 'dark');
  });
}
