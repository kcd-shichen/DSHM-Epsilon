// The wall clock the chat lists read: 「刚刚」「14:05」「昨天」「10月3日」.

import '../../l10n/l10n.dart';

String shortTime(DateTime? time, {DateTime? now}) {
  if (time == null) return '';
  final at = now ?? DateTime.now();
  final diff = at.difference(time);
  if (diff.inSeconds.abs() < 60) return appL10n.chatJustNow;
  final today = DateTime(at.year, at.month, at.day);
  final day = DateTime(time.year, time.month, time.day);
  final hm = '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  if (day == today) return hm;
  if (day == today.subtract(const Duration(days: 1))) return appL10n.commonYesterday;
  if (time.year == at.year) return appL10n.monthDay(time);
  return '${time.year}/${time.month}/${time.day}';
}
