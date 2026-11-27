import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:saohud_mobile/main.dart';
import 'package:saohud_mobile/models/daily_summary.dart';
import 'package:saohud_mobile/models/quest.dart';
import 'package:saohud_mobile/services/auth_service.dart';
import 'package:saohud_mobile/services/day_repository.dart';
import 'package:saohud_mobile/ui/labels.dart';

class FakeAuthService implements AuthService {
  FakeAuthService({AuthSession? initialSession}) : _session = initialSession;

  AuthSession? _session;

  @override
  AuthSession? get currentSession => _session;

  @override
  Future<AuthSession> signInOrRegister({
    required String username,
    required String password,
  }) async {
    if (password.length < 6) {
      throw AuthServiceException('비밀번호는 6자 이상이어야 합니다.');
    }
    _session = AuthSession(uid: 'uid-test-123', displayName: username.trim());
    return _session!;
  }

  @override
  Future<void> signOut() async {
    _session = null;
  }
}

class FakeDayRepository implements DayRepository {
  FakeDayRepository(
    this.data, {
    this.recentDays = const [],
    Map<String, QuestPlan>? questPlans,
    this.shouldThrow = false,
  }) : questPlans = questPlans ?? {};

  final Map<String, DailySummary> data;
  final List<String> recentDays;
  final Map<String, QuestPlan> questPlans;
  final bool shouldThrow;
  final List<String> fetchedKeys = [];

  @override
  Future<DailySummary?> fetchDay(String userId, String day) async {
    fetchedKeys.add('$userId/$day');
    if (shouldThrow) {
      throw Exception('network error');
    }
    return data['$userId/$day'];
  }

  @override
  Future<List<String>> fetchRecentDays(String userId, {int limit = 14}) async {
    return recentDays.take(limit).toList();
  }

  @override
  Future<Map<String, DailySummary>> fetchMonth(
    String userId,
    int year,
    int month,
  ) async {
    final prefix =
        '$userId/${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-';
    final result = <String, DailySummary>{};
    data.forEach((key, value) {
      if (key.startsWith(prefix)) {
        result[value.day] = value;
      }
    });
    return result;
  }

  @override
  Future<QuestPlan?> fetchQuestPlan(String userId, String day) async {
    return questPlans['$userId/$day'];
  }

  @override
  Future<void> saveQuestPlan(String userId, QuestPlan plan) async {
    questPlans['$userId/${plan.day}'] = plan;
  }
}

void main() {
  group('AuthService, DailySummary, labels & quests', () {
    test('matches desktop synthetic email normalization (UTF-8 hex)', () {
      expect(
        FirebaseAuthService.emailForUsername('  Alice Kim '),
        'u616c6963652d6b696d@users.damagocci-saohud.firebasemail',
      );
      expect(
        FirebaseAuthService.emailForUsername('강승헌'),
        'ueab095ec8ab9ed978c@users.damagocci-saohud.firebasemail',
      );
    });

    test('parses Firestore map, maps desktop IDs, and computes quest tiers', () {
      final summary = DailySummary.fromMap(
        {
          'day': '2026-11-27',
          'userId': 'uid-test-123',
          'level': 5,
          'sessionCount': 3,
          'totalSessionSeconds': 5400,
          'awaySeconds': 600,
          'lastStats': {'hp': 180, 'sp': 72.4, 'mp': 65, 'fatigue': 24},
          'eventCounts': {
            'stand_up': 4,
            'stretch_neck': 3,
            'stretch_arms': 3,
            'stretch_waist': 2,
            'drink_water': 3,
            'drink_cocacola': 2,
          },
          'statusSeconds': {'drowsy': 420, 'petrified': 900},
          'updatedAt': 1795658400000,
        },
        fallbackDay: '2026-11-27',
        fallbackUserId: 'uid-test-123',
      );

      expect(actionLabel('stand_up'), '일어서기');
      expect(actionLabel('stretch_neck'), '목 스트레칭');
      expect(statusLabel('petrified'), '석화');
      expect(statusLabel('drowsy'), '수면');
      expect(formatDuration(5400), '1시간 30분');

      expect(questTierForLevel(5), 4);
      final quests = buildDailyQuests(summary);
      expect(quests.length, 5);
      expect(isAllQuestsCleared(summary), isTrue);

      final custom = buildDailyQuests(
        summary,
        customTargets: const {'drink_water': 8},
      );
      final waterQuest = custom.firstWhere((q) => q.actionId == 'drink_water');
      expect(waterQuest.target, 8);
      expect(waterQuest.isCompleted, isFalse);
    });
  });

  group('Mobile app auth, bottom tabs & tomorrow quest setup', () {
    testWidgets('logs in with username+password, uses uid, and navigates tabs',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final auth = FakeAuthService();
      final repo = FakeDayRepository(
        {
          'uid-test-123/2026-11-27': const DailySummary(
            day: '2026-11-27',
            userId: 'uid-test-123',
            level: 5,
            sessionCount: 2,
            totalSessionSeconds: 3600,
            awaySeconds: 300,
            lastStats: StatsSnapshot(hp: 160, sp: 80, mp: 70, fatigue: 15),
            eventCounts: {'drink_water': 4, 'stand_up': 4},
            statusSeconds: {'drowsy': 180},
            updatedAt: 1795658400000,
          ),
        },
        recentDays: const ['2026-11-27', '2026-11-26'],
      );

      await tester.pumpWidget(
        SaoHudMobileApp(
          authService: auth,
          repository: repo,
          initialDate: DateTime(2026, 11, 27),
        ),
      );
      await tester.pumpAndSettle();

      // Enter password (6+ chars) and sign in via SAO Welcome confirm button.
      expect(find.text('Welcome'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'secret123',
      );
      await tester.tap(find.byTooltip('로그인'));
      await tester.pumpAndSettle();

      // Tab 0: 일일 보기 (displays username, queries by uid)
      expect(find.text('강승헌'), findsAtLeastNWidgets(1));
      expect(find.text('HP'), findsOneWidget);
      expect(find.text('160/200'), findsOneWidget);
      expect(repo.fetchedKeys, contains('uid-test-123/2026-11-27'));

      // Tab 1: 캘린더
      await tester.tap(find.text('캘린더'));
      await tester.pumpAndSettle();
      expect(find.text('2026년 11월'), findsOneWidget);

      // Tab 2: 퀘스트 -> 내일 퀘스트 설정
      await tester.tap(find.text('퀘스트'));
      await tester.pumpAndSettle();
      expect(find.text('일일 퀘스트 목록'), findsOneWidget);

      await tester.tap(find.text('설정'));
      await tester.pumpAndSettle();
      expect(find.text('내일 퀘스트 목표 설정'), findsOneWidget);

      await tester.tap(find.byTooltip('물 마시기 증가'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('내일 퀘스트 저장'));
      await tester.pumpAndSettle();

      expect(repo.questPlans.length, 1);
      final savedPlan = repo.questPlans.values.first;
      expect(savedPlan.targets['drink_water'], 6);
      expect(repo.questPlans.keys.first, startsWith('uid-test-123/'));
      expect(find.text('수정'), findsOneWidget);
    });
  });
}
