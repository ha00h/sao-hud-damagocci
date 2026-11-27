import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 아이디별 사용일수 (= Level). 오늘 날짜를 기록하고 서로 다른 사용 날짜 수를 돌려준다.
final usageDaysProvider = FutureProvider.family<int, String>((ref, userId) async {
  final prefs = await SharedPreferences.getInstance();
  final key = 'usage_days.$userId';
  final days = {...?prefs.getStringList(key)};
  final now = DateTime.now();
  final today = '${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  if (days.add(today)) await prefs.setStringList(key, days.toList()..sort());
  return days.length;
});
