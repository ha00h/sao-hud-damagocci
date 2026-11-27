import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/config/status_effects.dart';
import 'package:saohud_desktop/models/hud_action.dart';
import 'package:saohud_desktop/providers/hud_providers.dart';
import 'package:saohud_desktop/providers/stats_provider.dart';
import 'package:saohud_desktop/providers/status_provider.dart';
import 'package:saohud_desktop/services/record_store.dart';

/// 동작이 어디서 왔는지.
enum EventSource {
  /// 백엔드 카메라 감지.
  camera,

  /// 사용자가 앱에서 직접 고름 (부재 사유 등).
  user,

  /// 디버그 패널 버튼.
  debug,
}

final recordStoreProvider = Provider<RecordStore>((ref) => RecordStore());

/// 로그인한 동안의 세션·동작·상태이상·스탯 추이를 [RecordStore]에 남긴다.
class HudRecorder {
  HudRecorder(this._ref);

  /// 스탯 추이 기록 간격.
  static const sampleInterval = Duration(minutes: 5);

  final Ref _ref;
  String? _userId;
  String? _sessionId;
  DateTime? _sessionStartedAt;
  DateTime? _awayStartedAt;
  Timer? _sampler;

  /// 걸려 있는 상태이상 id → 걸린 시각.
  final Map<String, DateTime> _openStatuses = {};

  RecordStore get _store => _ref.read(recordStoreProvider);

  bool get isRecording => _sessionId != null;

  Map<String, Object?> _stats() {
    final stats = _ref.read(statsProvider);
    return {'hp': stats.hp, 'sp': stats.sp, 'mp': stats.mp, 'fatigue': stats.fatigue};
  }

  void _append(String kind, DateTime at, Map<String, Object?> record) {
    final userId = _userId;
    if (userId == null) return;
    _store.append(userId, kind, at, {'sessionId': _sessionId, ...record});
  }

  /// 로그인 직후: 오늘 기록(동작·마지막 스탯)을 되살리고 새 세션을 연다.
  Future<void> startSession(String userId, {required int level, required bool backendConnected}) async {
    await endSession();
    await _restoreToday(userId);

    final now = DateTime.now();
    _userId = userId;
    _sessionId = RecordStore.newId();
    _sessionStartedAt = now;
    _append(RecordKind.sessionStart, now, {
      'schema': recordSchemaVersion,
      'config': recordConfigVersion,
      'level': level,
      'backendConnected': backendConnected,
      'device': Platform.localHostname,
      'os': Platform.operatingSystemVersion,
      'timezone': now.timeZoneName,
      'utcOffsetMinutes': now.timeZoneOffset.inMinutes,
    });
    for (final rule in _ref.read(statusEffectsProvider)) {
      _openStatuses[rule.id] = now;
    }
    _sampler = Timer.periodic(sampleInterval, (_) => sample());
  }

  Future<void> _restoreToday(String userId) async {
    final records = await _store.readDay(userId, DateTime.now());
    await _closeUnendedSessions(userId, records);
    final events = <HudEvent>[];
    Map<String, dynamic>? lastStats;
    for (final record in records) {
      if (record['stats'] case final Map<String, dynamic> stats) lastStats = stats;
      if (record['kind'] != RecordKind.event) continue;
      final action = HudAction.fromId(record['action'] as String? ?? '');
      final at = record['at'];
      if (action != null && at is int) {
        events.add(HudEvent(action, DateTime.fromMillisecondsSinceEpoch(at, isUtc: true).toLocal()));
      }
    }
    _ref.read(eventLogProvider.notifier).restore(events);
    if (lastStats != null) {
      double value(String key, double fallback) => (lastStats![key] as num?)?.toDouble() ?? fallback;
      _ref.read(statsProvider.notifier).restore(SAOStats(
            hp: value('hp', SAOStats.maxHp),
            sp: value('sp', SAOStats.maxSp),
            mp: value('mp', SAOStats.maxMp),
            fatigue: value('fatigue', 0),
          ));
    }
  }

  /// 강제 종료·크래시로 끝 기록이 없는 세션을 마지막 기록 시각에 끝난 것으로 닫는다 (`inferred: true`).
  Future<void> _closeUnendedSessions(String userId, List<Map<String, dynamic>> records) async {
    final startedAt = <String, int>{};
    final lastAt = <String, int>{};
    for (final record in records) {
      final sessionId = record['sessionId'];
      final at = record['at'];
      if (sessionId is! String || at is! int) continue;
      switch (record['kind']) {
        case RecordKind.sessionStart:
          startedAt[sessionId] = at;
        case RecordKind.sessionEnd:
          startedAt.remove(sessionId);
      }
      lastAt[sessionId] = at;
    }
    for (final MapEntry(key: sessionId, value: start) in startedAt.entries) {
      final end = lastAt[sessionId]!;
      await _store.append(userId, RecordKind.sessionEnd, DateTime.fromMillisecondsSinceEpoch(end, isUtc: true), {
        'sessionId': sessionId,
        'durationSeconds': (end - start) ~/ 1000,
        'inferred': true,
      });
    }
  }

  /// 동작 하나. 스탯은 동작이 반영된 뒤의 값이다.
  void event(HudAction action, DateTime at, EventSource source) {
    if (!isRecording) return;
    final record = <String, Object?>{'action': action.id, 'source': source.name, 'stats': _stats()};
    if (action == HudAction.away) {
      _awayStartedAt = at;
    } else if (action.id.startsWith('away_')) {
      final startedAt = _awayStartedAt;
      if (startedAt != null) {
        record['awayStartedAt'] = startedAt.toUtc().millisecondsSinceEpoch;
        record['awaySeconds'] = at.difference(startedAt).inSeconds;
      }
      _awayStartedAt = null;
    }
    _append(RecordKind.event, at, record);
  }

  /// 걸린 상태이상이 바뀌었다. 풀린 것은 걸렸던 구간을 기록한다.
  void statusesChanged(List<StatusRule> statuses) {
    if (!isRecording) return;
    final now = DateTime.now();
    final active = {for (final rule in statuses) rule.id};
    for (final id in active) {
      _openStatuses.putIfAbsent(id, () => now);
    }
    for (final id in _openStatuses.keys.where((id) => !active.contains(id)).toList()) {
      _closeStatus(id, now);
    }
  }

  void _closeStatus(String id, DateTime endedAt) {
    final startedAt = _openStatuses.remove(id);
    if (startedAt == null) return;
    _append(RecordKind.status, startedAt, {
      'status': id,
      'endedAt': endedAt.toUtc().millisecondsSinceEpoch,
      'durationSeconds': endedAt.difference(startedAt).inSeconds,
    });
  }

  /// 지금 스탯을 추이 기록으로 남긴다.
  void sample([DateTime? at]) {
    if (!isRecording) return;
    _append(RecordKind.statSample, at ?? DateTime.now(), {
      'stats': _stats(),
      'sitting': _ref.read(sittingSinceProvider) != null,
    });
  }

  /// 종료 직전: 걸려 있던 상태이상을 닫고 세션 끝을 기록한 뒤 파일 쓰기를 마친다.
  Future<void> endSession() async {
    if (!isRecording) return;
    _sampler?.cancel();
    _sampler = null;
    final now = DateTime.now();
    for (final id in _openStatuses.keys.toList()) {
      _closeStatus(id, now);
    }
    sample(now);
    _append(RecordKind.sessionEnd, now, {
      'durationSeconds': now.difference(_sessionStartedAt ?? now).inSeconds,
    });
    _userId = null;
    _sessionId = null;
    _awayStartedAt = null;
    await _store.flush();
  }

  void _dispose() {
    _sampler?.cancel();
  }
}

final hudRecorderProvider = Provider<HudRecorder>((ref) {
  final recorder = HudRecorder(ref);
  ref.listen<List<StatusRule>>(statusEffectsProvider, (_, next) => recorder.statusesChanged(next));
  ref.onDispose(recorder._dispose);
  return recorder;
});
