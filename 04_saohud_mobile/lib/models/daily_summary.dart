class StatsSnapshot {
  const StatsSnapshot({
    this.hp,
    this.sp,
    this.mp,
    this.fatigue,
  });

  final double? hp;
  final double? sp;
  final double? mp;
  final double? fatigue;

  bool get isEmpty =>
      hp == null && sp == null && mp == null && fatigue == null;

  factory StatsSnapshot.fromMap(Map<String, dynamic> map) {
    double? readNum(List<String> keys) {
      for (final key in keys) {
        final value = map[key];
        if (value is num) return value.toDouble();
        if (value is String) {
          final parsed = double.tryParse(value);
          if (parsed != null) return parsed;
        }
      }
      return null;
    }

    return StatsSnapshot(
      hp: readNum(const ['hp', 'HP']),
      sp: readNum(const ['sp', 'SP']),
      mp: readNum(const ['mp', 'MP']),
      fatigue: readNum(const ['fatigue', 'FATIGUE', 'tiredness']),
    );
  }
}

class DailySummary {
  const DailySummary({
    required this.day,
    required this.userId,
    this.level,
    required this.sessionCount,
    required this.totalSessionSeconds,
    required this.awaySeconds,
    this.lastStats,
    required this.eventCounts,
    required this.statusSeconds,
    this.sittingSampleCount = 0,
    this.sampleCount = 0,
    this.recordCount = 0,
    this.firstAt,
    this.lastAt,
    this.updatedAt,
    this.schema,
    this.config,
  });

  final String day;
  final String userId;
  final int? level;
  final int sessionCount;
  final int totalSessionSeconds;
  final int awaySeconds;
  final StatsSnapshot? lastStats;
  final Map<String, int> eventCounts;
  final Map<String, int> statusSeconds;
  final int sittingSampleCount;
  final int sampleCount;
  final int recordCount;
  final int? firstAt;
  final int? lastAt;
  final int? updatedAt;
  final int? schema;
  final int? config;

  List<MapEntry<String, int>> topEvents({int limit = 8}) {
    final entries = eventCounts.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (entries.length <= limit) return entries;
    return entries.sublist(0, limit);
  }

  List<MapEntry<String, int>> topStatuses({int limit = 8}) {
    final entries = statusSeconds.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (entries.length <= limit) return entries;
    return entries.sublist(0, limit);
  }

  factory DailySummary.fromMap(
    Map<String, dynamic> data, {
    required String fallbackDay,
    required String fallbackUserId,
  }) {
    final rawStats = data['lastStats'];
    StatsSnapshot? parsedStats;
    if (rawStats is Map) {
      final snapshot = StatsSnapshot.fromMap(
        rawStats.map((k, v) => MapEntry(k.toString(), v)),
      );
      if (!snapshot.isEmpty) {
        parsedStats = snapshot;
      }
    }

    return DailySummary(
      day: _asNonEmptyString(data['day']) ?? fallbackDay,
      userId: _asNonEmptyString(data['userId']) ?? fallbackUserId,
      level: _asNullableInt(data['level']),
      sessionCount: _asInt(data['sessionCount']),
      totalSessionSeconds: _asInt(data['totalSessionSeconds']),
      awaySeconds: _asInt(data['awaySeconds']),
      lastStats: parsedStats,
      eventCounts: _asIntMap(data['eventCounts']),
      statusSeconds: _asIntMap(data['statusSeconds']),
      sittingSampleCount: _asInt(data['sittingSampleCount']),
      sampleCount: _asInt(data['sampleCount']),
      recordCount: _asInt(data['recordCount']),
      firstAt: _asEpochInt(data['firstAt']),
      lastAt: _asEpochInt(data['lastAt']),
      updatedAt: _asEpochInt(data['updatedAt']),
      schema: _asNullableInt(data['schema']),
      config: _asNullableInt(data['config']),
    );
  }

  static String? _asNonEmptyString(Object? value) {
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    return null;
  }

  static int _asInt(Object? value) => _asNullableInt(value) ?? 0;

  static int? _asNullableInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value);
    return null;
  }

  static int? _asEpochInt(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is DateTime) return value.millisecondsSinceEpoch;
    try {
      final dynamic dyn = value;
      final dynamic ms = dyn.millisecondsSinceEpoch;
      if (ms is int) return ms;
    } catch (_) {
      // Ignore objects without millisecondsSinceEpoch.
    }
    return null;
  }

  static Map<String, int> _asIntMap(Object? value) {
    if (value is! Map) return const {};
    final result = <String, int>{};
    value.forEach((key, rawVal) {
      final parsed = _asNullableInt(rawVal);
      if (parsed != null) {
        result[key.toString()] = parsed;
      }
    });
    return result;
  }
}
