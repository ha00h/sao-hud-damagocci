import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/providers/auth_providers.dart';
import 'package:saohud_desktop/providers/hud_providers.dart';
import 'package:saohud_desktop/providers/record_provider.dart';
import 'package:saohud_desktop/services/daily_summary.dart';
import 'package:saohud_desktop/services/firebase_bootstrap.dart';
import 'package:saohud_desktop/services/firestore_record_uploader.dart';

/// 기록을 서버(Firebase)로 보낸다.
abstract interface class RecordUploader {
  /// [day] 파일의 기록 일부를 보낸다. 실제로 보냈으면 true. false면 다음에 같은 기록부터 다시 보낸다.
  /// 기록의 `id`를 문서 id로 쓰면 같은 기록을 다시 보내도 덮어쓰기만 된다.
  Future<bool> upload(String userId, String day, List<Map<String, dynamic>> records);

  /// 그날 기록을 다 올린 뒤 일일 요약을 쓴다 (모바일 리포트용).
  Future<void> uploadDaySummary(String userId, String day, DailySummary summary);
}

/// Firebase 연결 전: 아무것도 보내지 않는다. 기록은 업로드 대기로 남아 연결 후 처음부터 올라간다.
class NotConnectedUploader implements RecordUploader {
  const NotConnectedUploader();

  @override
  Future<bool> upload(String userId, String day, List<Map<String, dynamic>> records) async => false;

  @override
  Future<void> uploadDaySummary(String userId, String day, DailySummary summary) async {}
}

final recordUploaderProvider = Provider<RecordUploader>((ref) {
  if (!FirebaseBootstrap.isReady) return const NotConnectedUploader();
  return FirestoreRecordUploader();
});

/// 자동 저장(업로드) 중인지. HP 바의 "자동저장중" 표시에 쓴다.
final recordSyncingProvider = StateProvider<bool>((ref) => false);

/// 로그인한 동안 [interval]마다, 그리고 로그인 직후·종료 직전에 밀린 기록을 올린다.
///
/// 로컬 JSONL은 [localUserId](Username), Firestore 경로는 [remoteUserId](Auth uid).
class RecordSync {
  RecordSync(this._ref);

  static const interval = Duration(minutes: 30);

  /// 한 번에 보내는 최대 기록 수 (Firestore 일괄 쓰기 한도).
  static const batchSize = 500;

  /// "자동저장중" 표시가 너무 빨리 사라지지 않도록 최소로 보여주는 시간.
  static const minIndicator = Duration(milliseconds: 1500);

  final Ref _ref;
  Timer? _timer;
  Future<void>? _running;
  String? _localUserId;
  String? _remoteUserId;

  /// 바로 한 번 올리고, 이후 [interval]마다 올린다.
  void start({required String localUserId, String? remoteUserId}) {
    stop();
    _localUserId = localUserId;
    _remoteUserId = remoteUserId ?? localUserId;
    unawaited(sync());
    _timer = Timer.periodic(interval, (_) => sync());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// 밀린 기록을 올린다. 이미 올리는 중이면 그 작업을 기다린다.
  Future<void> sync({Duration minIndicator = minIndicator}) {
    final local = _localUserId ?? _ref.read(sessionProvider);
    final remote = _remoteUserId ?? _ref.read(firebaseUidProvider) ?? local;
    if (local == null || remote == null) return Future.value();
    return _running ??= _sync(local, remote, minIndicator).whenComplete(() => _running = null);
  }

  Future<void> _sync(String localUserId, String remoteUserId, Duration minIndicator) async {
    final store = _ref.read(recordStoreProvider);
    final uploader = _ref.read(recordUploaderProvider);
    final syncing = _ref.read(recordSyncingProvider.notifier);
    final started = DateTime.now();
    syncing.state = true;
    try {
      final uploaded = await store.uploadedCounts(localUserId);
      days:
      for (final day in await store.days(localUserId)) {
        final records = await store.readDayKey(localUserId, day);
        var done = uploaded[day] ?? 0;
        final hadPending = done < records.length;
        while (done < records.length) {
          final batch = records.sublist(done, min(done + batchSize, records.length));
          if (!await uploader.upload(remoteUserId, day, batch)) break days;
          done += batch.length;
          await store.setUploadedCount(localUserId, day, done);
        }
        // 새로 올린 기록이 있고 그날 분량이 끝났으면 일일 요약을 갱신한다.
        if (hadPending && done >= records.length && records.isNotEmpty) {
          await uploader.uploadDaySummary(remoteUserId, day, DailySummary.fromRecords(day, records));
        }
      }
    } catch (e) {
      debugPrint('Record sync failed: $e');
    } finally {
      final remaining = minIndicator - DateTime.now().difference(started);
      if (remaining > Duration.zero) await Future<void>.delayed(remaining);
      syncing.state = false;
    }
  }
}

final recordSyncProvider = Provider<RecordSync>((ref) {
  final sync = RecordSync(ref);
  ref.onDispose(sync.stop);
  return sync;
});
