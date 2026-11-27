import 'package:flutter/foundation.dart';
import 'package:saohud_desktop/providers/record_sync_provider.dart';
import 'package:saohud_desktop/services/auth_service.dart';
import 'package:saohud_desktop/services/daily_summary.dart';
import 'package:saohud_desktop/services/firestore_rest.dart';

/// Firestore 경로
/// - 기록: `users/{userId}/days/{day}/records/{recordId}`
/// - 일일 요약: `users/{userId}/days/{day}` (문서 필드)
///
/// REST Auth idToken으로 locked rules를 통과한다.
class FirestoreRecordUploader implements RecordUploader {
  @override
  Future<bool> upload(String userId, String day, List<Map<String, dynamic>> records) async {
    if (records.isEmpty) return true;
    if (AuthService.currentSession?.idToken == null) {
      debugPrint('Firestore upload skipped: idToken 없음');
      return false;
    }
    try {
      final writes = <String, Map<String, dynamic>>{};
      for (final record in records) {
        final id = record['id'] as String?;
        if (id == null || id.isEmpty) continue;
        writes['users/$userId/days/$day/records/$id'] = {
          ...record,
          'userId': userId,
          'day': day,
        };
      }
      if (writes.isEmpty) return true;
      await FirestoreRest.commitMerge(writes);
      return true;
    } catch (e) {
      debugPrint('Firestore record upload failed: $e');
      return false;
    }
  }

  @override
  Future<void> uploadDaySummary(String userId, String day, DailySummary summary) async {
    if (AuthService.currentSession?.idToken == null) {
      debugPrint('Firestore summary skipped: idToken 없음');
      return;
    }
    try {
      await FirestoreRest.setMerge('users/$userId/days/$day', {
        ...summary.toJson(),
        'userId': userId,
      });
    } catch (e) {
      debugPrint('Firestore day summary upload failed: $e');
      rethrow;
    }
  }
}
