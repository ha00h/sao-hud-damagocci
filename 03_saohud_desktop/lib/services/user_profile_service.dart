import 'package:flutter/foundation.dart';
import 'package:saohud_desktop/services/auth_service.dart';
import 'package:saohud_desktop/services/firebase_bootstrap.dart';
import 'package:saohud_desktop/services/firestore_rest.dart';

/// Firestore 프로필·Username 예약·레거시 days 마이그레이션.
/// REST Auth idToken으로 locked rules를 통과한다.
abstract final class UserProfileService {
  /// 프로필 upsert + usernames 예약. 레거시 displayName 경로 days가 있으면 uid로 복사.
  static Future<void> ensureProfileAndMigrate(AuthSession session) async {
    if (!FirebaseBootstrap.isReady) return;
    if (session.idToken == null) {
      debugPrint('Profile skipped: idToken 없음');
      return;
    }

    final existing = await FirestoreRest.getDoc('users/${session.uid}');
    final alreadyMigrated = existing?['legacyMigratedFrom'] != null;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;

    await FirestoreRest.setMerge('users/${session.uid}', {
      'displayName': session.displayName,
      'updatedAt': now,
      if (existing == null) 'createdAt': now,
    });

    await _reserveUsername(session);

    if (!alreadyMigrated) {
      await _migrateLegacyDays(session);
    }
  }

  static Future<void> _reserveUsername(AuthSession session) async {
    final name = AuthService.normalizeUsername(session.displayName);
    if (name.isEmpty) return;
    try {
      final existing = await FirestoreRest.getDoc('usernames/$name');
      if (existing != null) {
        final uid = existing['uid'];
        if (uid != null && uid != session.uid) {
          throw AuthServiceException('이미 사용 중인 Username입니다.');
        }
        return;
      }
      await FirestoreRest.setMerge('usernames/$name', {
        'uid': session.uid,
        'displayName': session.displayName,
        'createdAt': DateTime.now().toUtc().millisecondsSinceEpoch,
      });
    } on AuthServiceException {
      rethrow;
    } catch (e) {
      debugPrint('Username reserve failed: $e');
      if (e.toString().contains('이미 사용')) rethrow;
    }
  }

  /// `users/{displayName}/days` → `users/{uid}/days` (+ records). 원본은 유지.
  /// locked rules에서는 레거시 경로 읽기가 거부될 수 있다(이미 마이그레이션된 경우 OK).
  static Future<void> _migrateLegacyDays(AuthSession session) async {
    final legacyId = session.displayName;
    if (legacyId.isEmpty || legacyId == session.uid) return;

    List<({String id, Map<String, dynamic> data})> legacyDays;
    try {
      legacyDays = await FirestoreRest.listCollection('users/$legacyId/days');
    } catch (e) {
      debugPrint('Legacy days read skipped: $e');
      return;
    }
    if (legacyDays.isEmpty) return;

    final existingUid = await FirestoreRest.listCollection('users/${session.uid}/days', pageSize: 1);
    if (existingUid.isNotEmpty) {
      await FirestoreRest.setMerge('users/${session.uid}', {
        'legacyMigratedFrom': legacyId,
        'legacyMigratedAt': DateTime.now().toUtc().millisecondsSinceEpoch,
      });
      return;
    }

    debugPrint('Migrating legacy days from $legacyId → ${session.uid} (${legacyDays.length} days)');
    for (final day in legacyDays) {
      await FirestoreRest.setMerge('users/${session.uid}/days/${day.id}', {
        ...day.data,
        'userId': session.uid,
        'legacyFrom': legacyId,
      });

      List<({String id, Map<String, dynamic> data})> records;
      try {
        records = await FirestoreRest.listCollection('users/$legacyId/days/${day.id}/records');
      } catch (_) {
        continue;
      }
      if (records.isEmpty) continue;

      final batch = <String, Map<String, dynamic>>{};
      for (final rec in records) {
        batch['users/${session.uid}/days/${day.id}/records/${rec.id}'] = {
          ...rec.data,
          'userId': session.uid,
          'day': day.id,
        };
        if (batch.length >= 400) {
          await FirestoreRest.commitMerge(batch);
          batch.clear();
        }
      }
      if (batch.isNotEmpty) await FirestoreRest.commitMerge(batch);
    }

    await FirestoreRest.setMerge('users/${session.uid}', {
      'legacyMigratedFrom': legacyId,
      'legacyMigratedAt': DateTime.now().toUtc().millisecondsSinceEpoch,
    });
    debugPrint('Legacy migration done');
  }
}
