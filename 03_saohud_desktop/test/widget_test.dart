import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:saohud_desktop/config/event_effects.dart';
import 'package:saohud_desktop/config/quest_table.dart';
import 'package:saohud_desktop/config/status_effects.dart';
import 'package:saohud_desktop/hud/hud_window.dart';
import 'package:saohud_desktop/models/hud_action.dart';
import 'package:saohud_desktop/providers/hud_providers.dart';
import 'package:saohud_desktop/providers/record_sync_provider.dart';
import 'package:saohud_desktop/providers/stats_provider.dart';
import 'package:saohud_desktop/widgets/away_screen.dart';
import 'package:saohud_desktop/widgets/login_card.dart';
import 'package:saohud_desktop/widgets/sao_hp_bar.dart';
import 'package:saohud_desktop/widgets/sao_menu.dart';
import 'package:saohud_desktop/widgets/hud_panels.dart';
import 'package:saohud_desktop/widgets/sao_window_frame.dart';
import 'package:saohud_desktop/widgets/status_effects.dart';

Future<void> _pumpHud(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(ProviderScope(child: HudApp(home: child)));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await tester.pump();
}

void main() {
  testWidgets('login card submits trimmed username and password', (tester) async {
    LoginCredentials? submitted;
    await _pumpHud(tester, LoginCard(onSubmit: (creds) => submitted = creds));

    expect(find.byType(TextField), findsNWidgets(2));
    await tester.enterText(find.byType(TextField).first, '  kirito  ');
    await tester.enterText(find.byType(TextField).at(1), 'secret12');
    await tester.tap(find.byTooltip('로그인'));
    expect(submitted?.username, 'kirito');
    expect(submitted?.password, 'secret12');
  });

  testWidgets('HP bar shows id, level from usage days, gauges and fatigue', (tester) async {
    SharedPreferences.setMockInitialValues({
      'usage_days.kirito': ['2026-01-01', '2026-01-02'],
    });
    await _pumpHud(tester, const SaoHpBar(username: 'kirito'));

    expect(find.text('kirito'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.byType(SaoGauge), findsNWidgets(3));
    expect(find.text('피로 0'), findsOneWidget);
    expect(
      tester.widgetList<StatusBadge>(find.byType(StatusBadge)).map((b) => b.rule.id),
      everyElement('night_shift'),
    );
    await tester.pumpWidget(const SizedBox());
  });

  final noon = DateTime(2026, 11, 13, 12);

  testWidgets('HP bar shows the auto-save spinner while syncing', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const HudApp(home: SaoHpBar(username: 'kirito')),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);

    container.read(recordSyncingProvider.notifier).state = true;
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('자동저장중'), findsOneWidget);

    container.read(recordSyncingProvider.notifier).state = false;
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });

  test('status rules follow the band table', () {
    List<String> ids(SAOStats s) =>
        activeStatuses(StatusContext(stats: s, now: noon)).map((r) => r.id).toList();
    expect(ids(const SAOStats()), isEmpty);
    expect(ids(const SAOStats(hp: 30, sp: 31, mp: 10, fatigue: 69)), ['hp_low', 'mp_low']);
    expect(ids(const SAOStats(sp: 0, fatigue: 70)), ['sp_critical', 'fatigue_high']);
    expect(ids(const SAOStats(hp: 5, sp: 20, fatigue: 95)),
        ['hp_critical', 'sp_low', 'fatigue_max', 'weak']);
  });

  test('behavior statuses come from events, sitting time and clock', () {
    HudEvent at(HudAction action, int minutesAgo) =>
        HudEvent(action, noon.subtract(Duration(minutes: minutesAgo)));
    List<String> ids({
      List<HudEvent> events = const [],
      DateTime? sittingSince,
      DateTime? sessionStart,
      DateTime? now,
    }) =>
        activeStatuses(StatusContext(
          stats: const SAOStats(),
          now: now ?? noon,
          events: events,
          sittingSince: sittingSince,
          sessionStart: sessionStart,
        )).map((r) => r.id).toList();

    expect(ids(sittingSince: noon.subtract(const Duration(minutes: 50))), ['petrified']);
    expect(ids(sittingSince: noon.subtract(const Duration(minutes: 49))), isEmpty);

    expect(ids(events: [at(HudAction.drowsyNod, 8), at(HudAction.drowsyNod, 2)]), ['drowsy']);
    expect(
        ids(events: [at(HudAction.drowsyNod, 8), at(HudAction.stretchNeck, 5), at(HudAction.drowsyNod, 2)]),
        isEmpty);

    expect(ids(events: [for (final m in [14, 9, 1]) at(HudAction.yawn, m)]), ['sluggish']);
    expect(ids(events: [for (final m in [16, 9, 1]) at(HudAction.yawn, m)]), isEmpty);

    expect(ids(sessionStart: noon.subtract(const Duration(hours: 2))), ['thirsty']);
    expect(
        ids(sessionStart: noon.subtract(const Duration(hours: 3)), events: [at(HudAction.drinkWater, 30)]),
        isEmpty);
    expect(
        ids(sessionStart: noon.subtract(const Duration(hours: 3)), events: [at(HudAction.drinkCocacola, 30)]),
        isEmpty);
    expect(
        ids(sessionStart: noon.subtract(const Duration(hours: 3)), events: [at(HudAction.drinkPepsi, 30)]),
        isEmpty);

    expect(ids(events: [at(HudAction.awayMeal, 59)]), ['food_coma']);
    expect(ids(events: [at(HudAction.awayMeeting, 31)]), isEmpty);
    expect(ids(now: DateTime(2026, 11, 13, 22, 30)), ['night_shift']);
  });

  testWidgets('HP bar shows status badges after the id', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(ProviderScope(
      overrides: [
        statsProvider.overrideWith((ref) => StatsNotifier()..applyDelta(const StatDelta(hp: -150, fatigue: 80))),
      ],
      child: const HudApp(home: SaoHpBar(username: 'kirito')),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();

    final badges = tester.widgetList<StatusBadge>(find.byType(StatusBadge)).map((b) => b.rule.id);
    expect(badges.take(2), ['hp_low', 'fatigue_high']);
    expect(tester.getTopLeft(find.byType(StatusBadge).first).dx,
        greaterThan(tester.getTopRight(find.text('kirito')).dx));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('status strip shows icons only and describes the hovered one', (tester) async {
    final rules = statusRules.where((r) => r.id == 'hp_low' || r.id == 'night_shift').toList();
    await _pumpHud(tester, StatusStrip(statuses: rules));
    expect(find.byType(StatusBadge), findsNWidgets(2));
    expect(find.byType(StatusToast), findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(StatusBadge).last));
    await tester.pumpAndSettle();
    expect(find.text('상태이상: ${rules.last.label}'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(StatusToast)).dy,
        greaterThan(tester.getBottomLeft(find.byType(StatusBadge).first).dy));

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.byType(StatusToast), findsNothing);
  });

  testWidgets('status toast shows label and message', (tester) async {
    final rule = statusRules.firstWhere((r) => r.id == 'hp_low');
    await _pumpHud(tester, StatusToast(rule: rule));
    await tester.pumpAndSettle();
    expect(find.text('상태이상: 빈사'), findsOneWidget);
    expect(find.text(rule.message), findsOneWidget);
  });

  testWidgets('menu dot expands to five icons after window pre-resize', (tester) async {
    final tapped = <String>[];
    Size? requested;
    final entries = [
      for (final label in ['인벤토리', '스킬', '퀘스트', '리포트', '로그아웃'])
        SaoMenuEntry(icon: Icons.inventory_2, label: label, onTap: () => tapped.add(label)),
    ];
    await _pumpHud(
      tester,
      SaoMenu(entries: entries, onWillExpand: (size) async => requested = size),
    );

    expect(find.bySemanticsLabel('리포트'), findsNothing);

    await tester.tap(find.byType(GestureDetector).first);
    await tester.pumpAndSettle();
    expect(requested, SaoMenu.expandedSize(5));
    for (final label in ['인벤토리', '스킬', '퀘스트', '리포트', '로그아웃']) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }

    await tester.tap(find.bySemanticsLabel('리포트'));
    expect(tapped, ['리포트']);

    Color? discColor() => (tester
            .widget<AnimatedContainer>(find.descendant(
              of: find.bySemanticsLabel('스킬'),
              matching: find.byType(AnimatedContainer),
            ))
            .decoration as BoxDecoration?)
        ?.color;
    final idle = discColor();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.bySemanticsLabel('스킬')));
    await tester.pumpAndSettle();
    expect(discColor(), isNot(idle));
    expect(discColor()!.r, greaterThan(discColor()!.b));

    // 접기: 아이콘이 점 쪽으로 올라가는 동안은 남아 있다가, 끝나면 사라진다.
    await tester.tap(find.byType(GestureDetector).last);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.bySemanticsLabel('인벤토리'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('인벤토리'), findsNothing);
  });

  testWidgets('inventory has five slots and the mirror slot opens the mirror', (tester) async {
    final opened = <HudWindowKind>[];
    final snapshot = HudSnapshot(events: [
      HudEvent(HudAction.drinkWater, DateTime(2026)),
      HudEvent(HudAction.drinkWater, DateTime(2026)),
    ]);
    await _pumpHud(tester, InventoryPanel(snapshot: snapshot, onOpenItem: opened.add));

    expect(find.text('손거울'), findsOneWidget);
    expect(find.text('심층안'), findsNothing);
    expect(find.text('×2'), findsOneWidget);
    expect(find.text('×0'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.face_retouching_natural));
    expect(opened, [HudWindowKind.mirror]);
  });

  testWidgets('window frame without width sizes to its content in an unconstrained window', (tester) async {
    var closed = false;
    await _pumpHud(
      tester,
      WindowAutoSizer(
        child: SaoWindowFrame(
          icon: Icons.inventory_2,
          title: '인벤토리',
          onClose: () => closed = true,
          child: InventoryPanel(snapshot: const HudSnapshot(), onOpenItem: (_) {}),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(SaoWindowFrame)).width, lessThan(500));
    await tester.tap(find.byIcon(Icons.close));
    expect(closed, isTrue);
  });

  testWidgets('skills list every skill with a use toggle', (tester) async {
    HudAction? toggled;
    bool? enabled;
    await _pumpHud(
      tester,
      SingleChildScrollView(
        child: SizedBox(
          width: 320,
          child: SkillsPanel(
            snapshot: const HudSnapshot(disabledSkills: {HudAction.yawn}),
            onToggle: (a, e) {
              toggled = a;
              enabled = e;
            },
          ),
        ),
      ),
    );

    expect(find.byType(Switch), findsNWidgets(HudAction.skills.length));
    final yawnSwitch = find.descendant(
      of: find.ancestor(of: find.text(HudAction.yawn.label), matching: find.byType(Row)).first,
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(yawnSwitch).value, isFalse);
    await tester.tap(yawnSwitch);
    expect(toggled, HudAction.yawn);
    expect(enabled, isTrue);
  });

  test('quest targets come from the level table', () {
    expect(questTargetsFor(1)[HudAction.standUp], 3);
    expect(questTargetsFor(5)[HudAction.standUp], questTable[4]![HudAction.standUp]);
    expect(questTargetsFor(100)[HudAction.standUp], questTable[15]![HudAction.standUp]);
  });

  testWidgets('quest shows done / target per action', (tester) async {
    final snapshot = HudSnapshot(level: 1, events: [HudEvent(HudAction.standUp, DateTime(2026))]);
    await _pumpHud(tester, SizedBox(width: 320, child: QuestPanel(snapshot: snapshot)));
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('report lists events as sentences', (tester) async {
    final snapshot = HudSnapshot(userId: 'kirito', events: [
      HudEvent(HudAction.standUp, DateTime(2026, 1, 1, 9, 5, 7)),
      HudEvent(HudAction.sitDown, DateTime(2026, 1, 1, 9, 6, 0)),
    ]);
    await _pumpHud(tester, SizedBox(width: 400, child: ReportPanel(snapshot: snapshot)));
    expect(find.text('kirito 님이 일어나셨습니다. (09:05:07)'), findsOneWidget);
    expect(find.text('kirito 님이 앉았습니다. (09:06:00)'), findsOneWidget);
  });

  testWidgets('logout asks before quitting', (tester) async {
    var quit = false;
    var cancelled = false;
    await _pumpHud(tester, LogoutPanel(onConfirm: () => quit = true, onCancel: () => cancelled = true));
    expect(find.text('종료하시겠습니까?'), findsOneWidget);
    await tester.tap(find.byTooltip('취소'));
    expect(cancelled, isTrue);
    expect(quit, isFalse);
    await tester.tap(find.byTooltip('확인'));
    expect(quit, isTrue);
  });

  testWidgets('away screen shows four reasons and reports the chosen one', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    HudAction? chosen;
    var dismissed = false;
    await _pumpHud(
      tester,
      AwayScreen(onSelect: (a) => chosen = a, onDismiss: () => dismissed = true),
    );

    for (final label in ['화장실', '물/간식 보충', '식사', '회의/수다']) {
      expect(find.text(label), findsOneWidget);
    }

    await tester.tap(find.text('식사'));
    expect(chosen, HudAction.awayMeal);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(dismissed, isTrue);
  });

  test('away reasons and return are not listed as skills', () {
    expect(HudAction.skills.any((a) => a.id.startsWith('away_')), isFalse);
    expect(HudAction.skills, isNot(contains(HudAction.returned)));
    expect(HudAction.fromId('return'), HudAction.returned);
  });

  test('setSitting starts and stops the sitting clock without logging', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(sessionProvider.notifier).state = 'kirito';
    final controller = container.read(hudControllerProvider);

    controller.setSitting(true);
    expect(container.read(sittingTickerProvider).isRunning, isTrue);
    expect(container.read(sittingSinceProvider), isNotNull);
    expect(container.read(eventLogProvider), isEmpty);

    controller.setSitting(false);
    expect(container.read(sittingTickerProvider).isRunning, isFalse);
    expect(container.read(sittingSinceProvider), isNull);
  });

  test('server events apply the effects table and keep their timestamp', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(hudControllerProvider);
    container.read(sessionProvider.notifier).state = 'kirito';

    final at = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    controller.perform('stretch_arms', at: at);
    controller.perform('yawn');
    controller.perform('stretch');

    final yawn = eventEffects[HudAction.yawn]!;
    final stats = container.read(statsProvider);
    expect(stats.hp, SAOStats.maxHp);
    expect(stats.sp, SAOStats.maxSp + yawn.sp);
    expect(stats.fatigue, yawn.fatigue);

    final log = container.read(eventLogProvider);
    expect(log.map((e) => e.action), [HudAction.stretchArms, HudAction.yawn]);
    expect(log.first.at, at);
  });

  test('snapshot round-trips through json', () {
    final snapshot = HudSnapshot(
      userId: 'kirito',
      level: 3,
      disabledSkills: const {HudAction.away},
      events: [HudEvent(HudAction.yawn, DateTime.fromMillisecondsSinceEpoch(1000))],
      statuses: const ['hp_low', 'petrified'],
    );
    final restored = HudSnapshot.fromJson(snapshot.toJson());
    expect(restored.userId, 'kirito');
    expect(restored.level, 3);
    expect(restored.events.single.action, HudAction.yawn);
    expect(restored.disabledSkills, {HudAction.away});
    expect(restored.statuses, ['hp_low', 'petrified']);
  });
}
