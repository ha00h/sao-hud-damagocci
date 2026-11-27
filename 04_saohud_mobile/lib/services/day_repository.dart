import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/daily_summary.dart';
import '../models/quest.dart';
import '../ui/labels.dart';
import 'auth_service.dart';

abstract class DayRepository {
  Future<DailySummary?> fetchDay(String userId, String day);

  Future<List<String>> fetchRecentDays(String userId, {int limit = 14});

  Future<Map<String, DailySummary>> fetchMonth(
    String userId,
    int year,
    int month,
  );

  Future<QuestPlan?> fetchQuestPlan(String userId, String day);

  Future<void> saveQuestPlan(String userId, QuestPlan plan);
}

class FirestoreDayRepository implements DayRepository {
  FirestoreDayRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  @override
  Future<DailySummary?> fetchDay(String userId, String day) async {
    final doc = await _firestore
        .collection('users')
        .doc(userId)
        .collection('days')
        .doc(day)
        .get();

    final data = doc.data();
    if (!doc.exists || data == null) {
      return null;
    }

    return DailySummary.fromMap(
      data,
      fallbackDay: day,
      fallbackUserId: userId,
    );
  }

  @override
  Future<List<String>> fetchRecentDays(String userId, {int limit = 14}) async {
    final snapshot = await _firestore
        .collection('users')
        .doc(userId)
        .collection('days')
        .orderBy('day', descending: true)
        .limit(limit)
        .get();

    return snapshot.docs.map((doc) => doc.id).toList();
  }

  @override
  Future<Map<String, DailySummary>> fetchMonth(
    String userId,
    int year,
    int month,
  ) async {
    final start = formatDayKey(DateTime(year, month, 1));
    final nextMonth =
        month == 12 ? DateTime(year + 1, 1, 1) : DateTime(year, month + 1, 1);
    final end = formatDayKey(nextMonth);

    final snapshot = await _firestore
        .collection('users')
        .doc(userId)
        .collection('days')
        .where('day', isGreaterThanOrEqualTo: start)
        .where('day', isLessThan: end)
        .get();

    final result = <String, DailySummary>{};
    for (final doc in snapshot.docs) {
      final data = doc.data();
      result[doc.id] = DailySummary.fromMap(
        data,
        fallbackDay: doc.id,
        fallbackUserId: userId,
      );
    }
    return result;
  }

  @override
  Future<QuestPlan?> fetchQuestPlan(String userId, String day) async {
    final doc = await _firestore
        .collection('users')
        .doc(userId)
        .collection('questPlans')
        .doc(day)
        .get();

    final data = doc.data();
    if (!doc.exists || data == null) {
      return null;
    }

    return QuestPlan.fromMap(data, fallbackDay: day);
  }

  @override
  Future<void> saveQuestPlan(String userId, QuestPlan plan) async {
    await _firestore
        .collection('users')
        .doc(userId)
        .collection('questPlans')
        .doc(plan.day)
        .set(plan.toMap());
  }
}

class UserPrefs {
  static const String defaultUserId = '강승헌';
  static const String _uidKey = 'saohud_auth_uid';
  static const String _displayNameKey = 'saohud_auth_display_name';

  Future<AuthSession?> loadSession() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = prefs.getString(_uidKey)?.trim();
    if (uid == null || uid.isEmpty) return null;
    final displayName = prefs.getString(_displayNameKey)?.trim();
    return AuthSession(
      uid: uid,
      displayName:
          (displayName != null && displayName.isNotEmpty) ? displayName : uid,
    );
  }

  Future<void> saveSession(AuthSession session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_uidKey, session.uid.trim());
    await prefs.setString(_displayNameKey, session.displayName.trim());
  }

  Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_uidKey);
    await prefs.remove(_displayNameKey);
  }
}
