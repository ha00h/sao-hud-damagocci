import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saohud_desktop/config/event_effects.dart';
import 'package:saohud_desktop/models/hud_action.dart';
import 'package:saohud_desktop/providers/hud_providers.dart';
import 'package:saohud_desktop/providers/record_provider.dart';
import 'package:saohud_desktop/providers/record_sync_provider.dart';
import 'package:saohud_desktop/providers/stats_provider.dart';
import 'package:saohud_desktop/services/daily_summary.dart';
import 'package:saohud_desktop/services/record_store.dart';

void main() {
  late Directory root;

  setUp(() async => root = await Directory.systemTemp.createTemp('records'));
  tearDown(() => root.delete(recursive: true));

  ProviderContainer newContainer() {
    final container = ProviderContainer(overrides: [
      recordStoreProvider.overrideWithValue(RecordStore(root: () async => root)),
    ]);
    addTearDown(container.dispose);
    return container;
  }

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 10));

  test('a session writes events, statuses, samples and its end as json lines', () async {
    final container = newContainer();
    container.read(sessionProvider.notifier).state = 'kirito';
    final recorder = container.read(hudRecorderProvider);
    final controller = container.read(hudControllerProvider);
    await recorder.startSession('kirito', level: 2, backendConnected: false);

    controller.perform('away', source: EventSource.camera);
    controller.perform('away_meal');
    controller.perform('drink_water', source: EventSource.debug);
    container.read(statsProvider.notifier).applyDelta(const StatDelta(hp: -150));
    await settle();
    container.read(statsProvider.notifier).applyDelta(const StatDelta(hp: 150));
    await settle();
    await recorder.endSession();

    final records = await RecordStore(root: () async => root).readDay('kirito', DateTime.now());
    final kinds = records.map((r) => r['kind']).toList();
    expect(kinds.first, RecordKind.sessionStart);
    expect(kinds.last, RecordKind.sessionEnd);
    expect(kinds, contains(RecordKind.statSample));

    final start = records.first;
    expect(start['level'], 2);
    expect(start['backendConnected'], false);
    expect(start['schema'], recordSchemaVersion);

    final events = records.where((r) => r['kind'] == RecordKind.event).toList();
    expect(events.map((e) => e['action']), ['away', 'away_meal', 'drink_water']);
    expect(events.map((e) => e['source']), ['camera', 'user', 'debug']);
    expect(events[1]['awaySeconds'], isA<int>());
    expect((events.last['stats'] as Map)['sp'], isA<num>());

    final hpLow = records.where((r) => r['kind'] == RecordKind.status && r['status'] == 'hp_low');
    expect(hpLow, hasLength(1));
    expect(hpLow.single['endedAt'], isA<int>());

    final sessionIds = records.map((r) => r['sessionId']).toSet();
    expect(sessionIds, hasLength(1));
    expect(records.map((r) => r['id']).toSet(), hasLength(records.length));
  });

  test('logging in again restores today\'s events and last stats', () async {
    final first = newContainer();
    first.read(sessionProvider.notifier).state = 'kirito';
    await first.read(hudRecorderProvider).startSession('kirito', level: 1, backendConnected: true);
    first.read(hudControllerProvider)
      ..perform('yawn')
      ..perform('drink_water');
    final statsBefore = first.read(statsProvider);
    await first.read(hudRecorderProvider).endSession();

    final second = newContainer();
    second.read(sessionProvider.notifier).state = 'kirito';
    await second.read(hudRecorderProvider).startSession('kirito', level: 1, backendConnected: true);

    expect(second.read(eventLogProvider).map((e) => e.action), [HudAction.yawn, HudAction.drinkWater]);
    expect(second.read(statsProvider).sp, statsBefore.sp);
    expect(second.read(statsProvider).fatigue, statsBefore.fatigue);
    await second.read(hudRecorderProvider).endSession();
  });

  test('sync uploads only records that have not been sent yet', () async {
    final uploader = _FakeUploader();
    final container = ProviderContainer(overrides: [
      recordStoreProvider.overrideWithValue(RecordStore(root: () async => root)),
      recordUploaderProvider.overrideWithValue(uploader),
    ]);
    addTearDown(container.dispose);
    final store = container.read(recordStoreProvider);
    final sync = container.read(recordSyncProvider);

    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    await store.append('kirito', RecordKind.event, yesterday, {'action': 'yawn'});
    await store.append('kirito', RecordKind.event, DateTime.now(), {'action': 'stand_up'});
    sync.start(localUserId: 'kirito');
    await sync.sync(minIndicator: Duration.zero);
    expect(uploader.sent.map((r) => r['action']), ['yawn', 'stand_up']);

    await store.append('kirito', RecordKind.event, DateTime.now(), {'action': 'drink_water'});
    await sync.sync(minIndicator: Duration.zero);
    expect(uploader.sent.map((r) => r['action']), ['yawn', 'stand_up', 'drink_water']);
    expect(container.read(recordSyncingProvider), isFalse);
    expect(uploader.summaries.length, greaterThanOrEqualTo(1));
    expect(
      uploader.summaries.values.any((s) => s.eventCounts['drink_water'] == 1),
      isTrue,
    );
  });

  test('without a connected uploader records stay pending', () async {
    final container = newContainer();
    final store = container.read(recordStoreProvider);
    await store.append('kirito', RecordKind.event, DateTime.now(), {'action': 'yawn'});
    container.read(recordSyncProvider).start(localUserId: 'kirito');
    await container.read(recordSyncProvider).sync(minIndicator: Duration.zero);
    expect(await store.uploadedCounts('kirito'), isEmpty);
  });

  test('a session without an end is closed at its last record on next login', () async {
    final first = newContainer();
    first.read(sessionProvider.notifier).state = 'kirito';
    await first.read(hudRecorderProvider).startSession('kirito', level: 1, backendConnected: true);
    first.read(hudControllerProvider).perform('yawn');
    await first.read(recordStoreProvider).flush();

    final second = newContainer();
    second.read(sessionProvider.notifier).state = 'kirito';
    await second.read(hudRecorderProvider).startSession('kirito', level: 1, backendConnected: true);
    await second.read(hudRecorderProvider).endSession();

    final records = await second.read(recordStoreProvider).readDay('kirito', DateTime.now());
    final ends = records.where((r) => r['kind'] == RecordKind.sessionEnd).toList();
    expect(ends, hasLength(2));
    expect(ends.first['inferred'], isTrue);
    expect(ends.first['sessionId'], records.first['sessionId']);
  });

  test('other users and broken lines are kept apart', () async {
    final store = RecordStore(root: () async => root);
    await store.append('asuna', RecordKind.event, DateTime.now(), {'action': 'yawn'});
    final file = File('${root.path}/records/asuna/${RecordStore.dayKey(DateTime.now())}.jsonl');
    await file.writeAsString('{broken\n', mode: FileMode.append);

    expect(await store.readDay('kirito', DateTime.now()), isEmpty);
    expect((await store.readDay('asuna', DateTime.now())).single['action'], 'yawn');
  });
}

class _FakeUploader implements RecordUploader {
  final sent = <Map<String, dynamic>>[];
  final summaries = <String, DailySummary>{};

  @override
  Future<bool> upload(String userId, String day, List<Map<String, dynamic>> records) async {
    sent.addAll(records);
    return true;
  }

  @override
  Future<void> uploadDaySummary(String userId, String day, DailySummary summary) async {
    summaries[day] = summary;
  }
}
