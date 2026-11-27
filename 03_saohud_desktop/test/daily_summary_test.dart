import 'package:flutter_test/flutter_test.dart';
import 'package:saohud_desktop/services/daily_summary.dart';
import 'package:saohud_desktop/services/record_store.dart';

void main() {
  test('builds mobile-friendly totals from a day of records', () {
    final summary = DailySummary.fromRecords('2026-11-27', [
      {
        'id': '1',
        'kind': RecordKind.sessionStart,
        'at': 1000,
        'level': 3,
        'sessionId': 's1',
      },
      {
        'id': '2',
        'kind': RecordKind.event,
        'at': 2000,
        'action': 'yawn',
        'stats': {'hp': 190, 'sp': 80, 'mp': 90, 'fatigue': 10},
      },
      {
        'id': '3',
        'kind': RecordKind.event,
        'at': 3000,
        'action': 'yawn',
      },
      {
        'id': '4',
        'kind': RecordKind.event,
        'at': 4000,
        'action': 'away_meal',
        'awaySeconds': 600,
      },
      {
        'id': '5',
        'kind': RecordKind.status,
        'at': 2500,
        'status': 'hp_low',
        'durationSeconds': 120,
      },
      {
        'id': '6',
        'kind': RecordKind.statSample,
        'at': 5000,
        'sitting': true,
        'stats': {'hp': 180, 'sp': 70, 'mp': 85, 'fatigue': 20},
      },
      {
        'id': '7',
        'kind': RecordKind.sessionEnd,
        'at': 6000,
        'durationSeconds': 500,
        'sessionId': 's1',
      },
    ]);

    expect(summary.day, '2026-11-27');
    expect(summary.sessionCount, 1);
    expect(summary.totalSessionSeconds, 500);
    expect(summary.eventCounts, {'yawn': 2, 'away_meal': 1});
    expect(summary.statusSeconds, {'hp_low': 120});
    expect(summary.awaySeconds, 600);
    expect(summary.sittingSampleCount, 1);
    expect(summary.sampleCount, 1);
    expect(summary.level, 3);
    expect(summary.lastStats?['hp'], 180);
    expect(summary.recordCount, 7);

    final json = summary.toJson(updatedAt: DateTime.utc(2026, 11, 27, 12));
    expect(json['day'], '2026-11-27');
    expect(json['schema'], recordSchemaVersion);
    expect(json['updatedAt'], DateTime.utc(2026, 11, 27, 12).millisecondsSinceEpoch);
  });
}
