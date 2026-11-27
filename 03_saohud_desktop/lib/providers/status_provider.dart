import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/config/status_effects.dart';
import 'package:saohud_desktop/providers/hud_providers.dart';
import 'package:saohud_desktop/providers/stats_provider.dart';

/// 시간 경과로 걸리는 상태이상(석화·갈증·야근 등)을 다시 판정하는 주기.
const statusRecheckInterval = Duration(seconds: 30);

final statusClockProvider = Provider<DateTime>((ref) {
  final timer = Timer(statusRecheckInterval, ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return DateTime.now();
});

/// 지금 걸린 상태이상.
final statusEffectsProvider = Provider<List<StatusRule>>((ref) {
  ref.watch(statusClockProvider);
  return activeStatuses(StatusContext(
    stats: ref.watch(statsProvider),
    now: DateTime.now(),
    events: ref.watch(eventLogProvider),
    sittingSince: ref.watch(sittingSinceProvider),
    sessionStart: ref.watch(sessionStartProvider),
  ));
});
