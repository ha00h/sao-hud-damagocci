import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

const Map<String, String> actionLabels = {
  // saohud_desktop HudAction 1:1 매핑
  'stand_up': '일어서기',
  'sit_down': '앉기',
  'stretch_neck': '목 스트레칭',
  'stretch_arms': '팔 스트레칭',
  'stretch_waist': '허리 스트레칭',
  'yawn': '하품',
  'drowsy_nod': '졸음 (고개 끄덕임)',
  'drink_water': '물 마시기',
  'drink_cocacola': '코카콜라 마시기',
  'drink_pepsi': '펩시 마시기',
  'eat_snack': '간식 먹기',
  'away': '자리 비움',
  'return': '자리 복귀',
  'away_restroom': '화장실',
  'away_refill': '물·간식 보충',
  'away_meal': '식사',
  'away_meeting': '회의·수다',
  'unknown': '기타 활동',
};

const Map<String, IconData> actionIcons = {
  'stand_up': Icons.accessibility_new,
  'sit_down': Icons.event_seat,
  'stretch_neck': Icons.self_improvement,
  'stretch_arms': Icons.sports_gymnastics,
  'stretch_waist': Icons.rotate_right,
  'yawn': Icons.sentiment_neutral,
  'drowsy_nod': Icons.bedtime,
  'drink_water': Icons.local_drink,
  'drink_cocacola': Icons.local_drink,
  'drink_pepsi': Icons.local_drink,
  'eat_snack': Icons.cookie,
  'away': Icons.directions_run,
  'return': Icons.keyboard_return,
  'away_restroom': Icons.wc,
  'away_refill': Icons.local_cafe,
  'away_meal': Icons.restaurant,
  'away_meeting': Icons.groups,
};

const Map<String, String> statusLabels = {
  // saohud_desktop statusRules 1:1 매핑
  'hp_critical': '전투불능',
  'hp_low': '빈사',
  'sp_critical': '심한 탈수',
  'sp_low': '탈수',
  'mp_low': '경직',
  'fatigue_max': '탈진',
  'fatigue_high': '과로',
  'weak': '쇠약',
  'petrified': '석화',
  'drowsy': '수면',
  'sluggish': '나른함',
  'thirsty': '갈증',
  'food_coma': '식곤증',
  'drained': '소진',
  'night_shift': '야근',
  'unknown': '기타 상태',
};

const Map<String, IconData> statusIcons = {
  'hp_critical': Icons.dangerous_outlined,
  'hp_low': Icons.dangerous_outlined,
  'sp_critical': Icons.water_drop,
  'sp_low': Icons.water_drop,
  'mp_low': Icons.sports_gymnastics,
  'fatigue_max': Icons.bolt,
  'fatigue_high': Icons.bolt,
  'weak': Icons.heart_broken,
  'petrified': Icons.chair,
  'drowsy': Icons.snooze,
  'sluggish': Icons.mood_bad,
  'thirsty': Icons.water_drop_outlined,
  'food_coma': Icons.rice_bowl,
  'drained': Icons.forum,
  'night_shift': Icons.nightlight_round,
};

const Map<String, Color> statusColors = {
  'hp_critical': Color(0xFFE53935),
  'hp_low': Color(0xFFB04DFF),
  'sp_critical': Color(0xFFE53935),
  'sp_low': Color(0xFF4FC3F7),
  'mp_low': Color(0xFF5B8CFF),
  'fatigue_max': Color(0xFFE53935),
  'fatigue_high': Color(0xFFFFC107),
  'weak': Color(0xFFFF6F91),
  'petrified': Color(0xFF9E9E9E),
  'drowsy': Color(0xFF9575CD),
  'sluggish': Color(0xFFBCAAA4),
  'thirsty': Color(0xFF80DEEA),
  'food_coma': Color(0xFFFFB74D),
  'drained': Color(0xFFA1887F),
  'night_shift': Color(0xFF5C6BC0),
};

String _normalizeKey(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final withUnderscores = trimmed
      .replaceAllMapped(
        RegExp(r'([a-z0-9])([A-Z])'),
        (m) => '${m.group(1)}_${m.group(2)}',
      )
      .replaceAll(RegExp(r'[\s\-]+'), '_');
  return withUnderscores.toLowerCase();
}

String actionLabel(String id) {
  final trimmed = id.trim();
  final normalized = _normalizeKey(trimmed);
  return actionLabels[trimmed] ??
      actionLabels[normalized] ??
      statusLabels[normalized] ??
      trimmed;
}

IconData actionIcon(String id) {
  final normalized = _normalizeKey(id);
  return actionIcons[id.trim()] ?? actionIcons[normalized] ?? Icons.bolt_rounded;
}

String statusLabel(String id) {
  final trimmed = id.trim();
  final normalized = _normalizeKey(trimmed);
  return statusLabels[trimmed] ??
      statusLabels[normalized] ??
      actionLabels[normalized] ??
      trimmed;
}

IconData statusIcon(String id) {
  final normalized = _normalizeKey(id);
  return statusIcons[id.trim()] ??
      statusIcons[normalized] ??
      Icons.monitor_heart_outlined;
}

Color? statusColor(String id) {
  final normalized = _normalizeKey(id);
  return statusColors[id.trim()] ?? statusColors[normalized];
}

String formatDuration(int seconds) {
  if (seconds <= 0) return '0분';
  if (seconds < 60) return '$seconds초';

  final totalMinutes = seconds ~/ 60;
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;

  if (hours == 0) return '$minutes분';
  if (minutes == 0) return '$hours시간';
  return '$hours시간 $minutes분';
}

String formatDayKey(DateTime date) {
  return DateFormat('yyyy-MM-dd').format(date);
}

DateTime? parseDayKey(String dayKey) {
  final parts = dayKey.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

String formatDayDisplay(DateTime date) {
  const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  final weekday = weekdays[date.weekday - 1];
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y.$m.$d ($weekday)';
}

String formatShortDayChip(String dayKey) {
  final parsed = parseDayKey(dayKey);
  if (parsed == null) return dayKey;
  const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  final weekday = weekdays[parsed.weekday - 1];
  return '${parsed.month}/${parsed.day} ($weekday)';
}

bool isSameCalendarDay(DateTime a, DateTime b) {
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

DateTime? epochToLocalDateTime(int? epoch) {
  if (epoch == null || epoch <= 0) return null;
  // Heuristic: values under 10^11 are Unix seconds; otherwise milliseconds.
  final ms = epoch < 100000000000 ? epoch * 1000 : epoch;
  return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
}

String formatSyncTime(int? epoch) {
  final dt = epochToLocalDateTime(epoch);
  if (dt == null) return '-';
  return DateFormat('HH:mm').format(dt);
}
