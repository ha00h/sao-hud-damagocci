import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/config/event_effects.dart';
import 'package:saohud_desktop/models/hud_action.dart';
import 'package:saohud_desktop/providers/record_provider.dart';
import 'package:saohud_desktop/providers/stats_provider.dart';

/// 로그인한 아이디. null이면 로그인 전.
final sessionProvider = StateProvider<String?>((ref) => null);

class EventLogNotifier extends StateNotifier<List<HudEvent>> {
  EventLogNotifier() : super(const []);

  void add(HudAction action, [DateTime? at]) {
    state = [...state, HudEvent(action, at ?? DateTime.now())];
  }

  /// 마지막 이벤트가 [action]이면 제거한다. 오탐 취소에 쓴다.
  void removeLastIf(HudAction action) {
    if (state.isEmpty || state.last.action != action) return;
    state = List.unmodifiable(state.sublist(0, state.length - 1));
  }

  /// 저장해 둔 기록으로 바꾼다 (로그인 시 오늘 기록 복원).
  void restore(List<HudEvent> events) {
    state = List.unmodifiable(events);
  }
}

/// 수신/발생한 동작 기록 (오래된 순).
final eventLogProvider = StateNotifierProvider<EventLogNotifier, List<HudEvent>>((ref) {
  return EventLogNotifier();
});

/// 로그인한 시각. 아이디가 바뀔 때마다 새로 잡힌다.
final sessionStartProvider = Provider<DateTime?>((ref) {
  return ref.watch(sessionProvider) == null ? null : DateTime.now();
});

/// 계속 앉아 있기 시작한 시각. 앉아 있지 않으면 null.
final sittingSinceProvider = StateProvider<DateTime?>((ref) => null);

/// 스킬 창에서 사용을 끈 동작. 꺼진 동작은 스탯·기록에 반영하지 않는다.
final disabledSkillsProvider = StateProvider<Set<HudAction>>((ref) => const {});

/// 동작 하나를 스탯·기록에 반영한다. 서버로는 보내지 않는다.
class HudController {
  HudController(this._ref);

  final Ref _ref;

  /// stand_up 직후 이 시간 안의 sit_down 이면 둘 다 오탐으로 취소한다.
  static const standUpFlickerWindow = Duration(milliseconds: 1500);

  DateTime? _lastStandUpAt;
  DateTime? _sittingSinceBeforeStandUp;
  bool _standUpWasRecorded = false;

  /// [at]은 서버가 보낸 발생 시각. 없으면 지금.
  void perform(String id, {DateTime? at, EventSource source = EventSource.user}) {
    final action = HudAction.fromId(id);
    if (action == null) {
      debugPrint('Unknown event: $id');
      return;
    }
    final time = at ?? DateTime.now();

    // stand_up → 1.5초 이내 sit_down: stand_up 을 되돌리고 sit_down 도 무시한다.
    if (action == HudAction.sitDown) {
      final standAt = _lastStandUpAt;
      if (standAt != null &&
          !time.isBefore(standAt) &&
          time.difference(standAt) <= standUpFlickerWindow) {
        _cancelFlickerStandUp();
        debugPrint(
          'Ignoring stand_up+sit_down flicker within ${standUpFlickerWindow.inMilliseconds}ms',
        );
        return;
      }
    }

    // 앉음 여부는 로그인·스킬 사용 여부와 무관하게 추적한다 (로그인 전에 온 sit_down 도 유지).
    if (action == HudAction.sitDown) {
      setSitting(true, at: time);
      _clearStandUpPending();
    } else if (action == HudAction.standUp) {
      _sittingSinceBeforeStandUp = _ref.read(sittingSinceProvider);
      _lastStandUpAt = time;
      setSitting(false);
    } else if (action == HudAction.away) {
      setSitting(false);
      _clearStandUpPending();
    }

    if (_ref.read(sessionProvider) == null) return;
    if (_ref.read(disabledSkillsProvider).contains(action)) return;
    _ref.read(statsProvider.notifier).handleEvent(action);
    _ref.read(eventLogProvider.notifier).add(action, time);
    _ref.read(hudRecorderProvider).event(action, time, source);
    if (action == HudAction.standUp) _standUpWasRecorded = true;
  }

  void _clearStandUpPending() {
    _lastStandUpAt = null;
    _sittingSinceBeforeStandUp = null;
    _standUpWasRecorded = false;
  }

  /// 짧은 stand_up 오탐을 취소: 앉음 복원 + (기록됐다면) 스탯·이벤트 로그 되돌림.
  void _cancelFlickerStandUp() {
    final since = _sittingSinceBeforeStandUp;
    _ref.read(sittingTickerProvider).setSitting(true);
    _ref.read(sittingSinceProvider.notifier).state = since;
    if (_standUpWasRecorded) {
      final delta = eventEffects[HudAction.standUp];
      if (delta != null) {
        _ref.read(statsProvider.notifier).applyDelta(
              StatDelta(hp: -delta.hp, sp: -delta.sp, mp: -delta.mp, fatigue: -delta.fatigue),
            );
      }
      _ref.read(eventLogProvider.notifier).removeLastIf(HudAction.standUp);
    }
    _clearStandUpPending();
  }

  /// 앉음 상태만 바꾼다 (기록·스탯 변화 없음). 앉아 있는 동안 시간에 따른 스탯 감소가 돈다.
  void setSitting(bool sitting, {DateTime? at}) {
    _ref.read(sittingTickerProvider).setSitting(sitting);
    _ref.read(sittingSinceProvider.notifier).update(
          (since) => sitting ? since ?? at ?? DateTime.now() : null,
        );
  }

  void setSkillEnabled(HudAction action, bool enabled) {
    final current = _ref.read(disabledSkillsProvider);
    _ref.read(disabledSkillsProvider.notifier).state =
        enabled ? ({...current}..remove(action)) : {...current, action};
  }
}

final hudControllerProvider = Provider<HudController>((ref) => HudController(ref));

/// 로그인한 상태에서 앉아 있는 동안 [sittingEffects]의 간격마다 스탯을 바꾼다.
class SittingTicker {
  SittingTicker(this._ref);

  final Ref _ref;
  final List<Timer> _timers = [];
  bool _sitting = false;

  bool get isSitting => _sitting;
  bool get isRunning => _timers.isNotEmpty;

  void setSitting(bool sitting) {
    _sitting = sitting;
    sync();
  }

  /// 앉음·로그인 상태에 맞춰 타이머를 켜고 끈다. 이미 돌고 있으면 주기를 초기화하지 않는다.
  void sync() {
    final shouldRun = _sitting && _ref.read(sessionProvider) != null;
    if (shouldRun && !isRunning) {
      for (final effect in sittingEffects) {
        _timers.add(Timer.periodic(effect.interval, (_) {
          _ref.read(statsProvider.notifier).applyDelta(effect.delta);
        }));
      }
    } else if (!shouldRun) {
      _cancel();
    }
  }

  void _cancel() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
  }
}

final sittingTickerProvider = Provider<SittingTicker>((ref) {
  final ticker = SittingTicker(ref);
  ref.listen(sessionProvider, (_, __) => ticker.sync());
  ref.onDispose(ticker._cancel);
  return ticker;
});
