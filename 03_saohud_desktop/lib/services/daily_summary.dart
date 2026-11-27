import 'package:saohud_desktop/services/record_store.dart';

/// 하루치 로컬 기록을 모바일이 읽기 좋은 요약으로 만든다.
///
/// Firestore 경로: `users/{userId}/days/{yyyy-MM-dd}` 문서 필드.
class DailySummary {
  const DailySummary({
    required this.day,
    required this.recordCount,
    required this.sessionCount,
    required this.totalSessionSeconds,
    required this.eventCounts,
    required this.statusSeconds,
    required this.awaySeconds,
    required this.sittingSampleCount,
    required this.sampleCount,
    this.level,
    this.lastStats,
    this.firstAt,
    this.lastAt,
  });

  final String day;
  final int recordCount;
  final int sessionCount;
  final int totalSessionSeconds;

  /// 동작 id → 횟수 (예: yawn, drink_water).
  final Map<String, int> eventCounts;

  /// 상태이상 id → 걸린 총 초.
  final Map<String, int> statusSeconds;

  /// 부재 사유 이벤트에 적힌 awaySeconds 합.
  final int awaySeconds;

  /// sitting=true 인 스탯 샘플 수 (앉아 있던 구간의 대략치).
  final int sittingSampleCount;
  final int sampleCount;

  /// 그날 마지막 session_start 의 level.
  final int? level;

  /// 그날 마지막 스탯 (event/sample 기준).
  final Map<String, dynamic>? lastStats;

  final int? firstAt;
  final int? lastAt;

  /// [records]는 그날 jsonl 전체 (올린 순서).
  factory DailySummary.fromRecords(String day, List<Map<String, dynamic>> records) {
    final eventCounts = <String, int>{};
    final statusSeconds = <String, int>{};
    var sessionCount = 0;
    var totalSessionSeconds = 0;
    var awaySeconds = 0;
    var sittingSampleCount = 0;
    var sampleCount = 0;
    int? level;
    Map<String, dynamic>? lastStats;
    int? firstAt;
    int? lastAt;

    for (final record in records) {
      final at = record['at'];
      if (at is int) {
        firstAt ??= at;
        lastAt = at;
      }
      if (record['stats'] case final Map stats) {
        lastStats = Map<String, dynamic>.from(stats);
      }

      switch (record['kind']) {
        case RecordKind.sessionStart:
          sessionCount += 1;
          if (record['level'] case final num value) level = value.toInt();
        case RecordKind.sessionEnd:
          if (record['durationSeconds'] case final num value) {
            totalSessionSeconds += value.toInt();
          }
        case RecordKind.event:
          final action = record['action'] as String? ?? 'unknown';
          eventCounts[action] = (eventCounts[action] ?? 0) + 1;
          if (record['awaySeconds'] case final num value) {
            awaySeconds += value.toInt();
          }
        case RecordKind.status:
          final status = record['status'] as String? ?? 'unknown';
          final seconds = switch (record['durationSeconds']) {
            final num value => value.toInt(),
            _ => 0,
          };
          statusSeconds[status] = (statusSeconds[status] ?? 0) + seconds;
        case RecordKind.statSample:
          sampleCount += 1;
          if (record['sitting'] == true) sittingSampleCount += 1;
      }
    }

    return DailySummary(
      day: day,
      recordCount: records.length,
      sessionCount: sessionCount,
      totalSessionSeconds: totalSessionSeconds,
      eventCounts: eventCounts,
      statusSeconds: statusSeconds,
      awaySeconds: awaySeconds,
      sittingSampleCount: sittingSampleCount,
      sampleCount: sampleCount,
      level: level,
      lastStats: lastStats,
      firstAt: firstAt,
      lastAt: lastAt,
    );
  }

  Map<String, Object?> toJson({DateTime? updatedAt}) => {
        'day': day,
        'schema': recordSchemaVersion,
        'config': recordConfigVersion,
        'recordCount': recordCount,
        'sessionCount': sessionCount,
        'totalSessionSeconds': totalSessionSeconds,
        'eventCounts': eventCounts,
        'statusSeconds': statusSeconds,
        'awaySeconds': awaySeconds,
        'sittingSampleCount': sittingSampleCount,
        'sampleCount': sampleCount,
        'level': level,
        'lastStats': lastStats,
        'firstAt': firstAt,
        'lastAt': lastAt,
        'updatedAt': (updatedAt ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
      };
}
