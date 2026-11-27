import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/config/event_effects.dart';
import 'package:saohud_desktop/models/hud_action.dart';

/// SAO HUD 스탯 상태 모델
class SAOStats {
  static const maxHp = 200.0;
  static const maxSp = 100.0;
  static const maxMp = 100.0;
  static const maxFatigue = 100.0;

  final double hp;
  final double sp;
  final double mp;
  final double fatigue;

  const SAOStats({
    this.hp = maxHp,
    this.sp = maxSp,
    this.mp = maxMp,
    this.fatigue = 0,
  });

  SAOStats copyWith({
    double? hp,
    double? sp,
    double? mp,
    double? fatigue,
  }) {
    return SAOStats(
      hp: hp ?? this.hp,
      sp: sp ?? this.sp,
      mp: mp ?? this.mp,
      fatigue: fatigue ?? this.fatigue,
    );
  }
}

/// 스탯 상태Notifier
class StatsNotifier extends StateNotifier<SAOStats> {
  StatsNotifier() : super(const SAOStats());

  /// HP 업데이트
  void updateHp(double value) {
    state = state.copyWith(hp: value.clamp(0, SAOStats.maxHp));
  }

  /// SP 업데이트
  void updateSp(double value) {
    state = state.copyWith(sp: value.clamp(0, SAOStats.maxSp));
  }

  /// MP 업데이트
  void updateMp(double value) {
    state = state.copyWith(mp: value.clamp(0, SAOStats.maxMp));
  }

  /// Fatigue 업데이트
  void updateFatigue(double value) {
    state = state.copyWith(fatigue: value.clamp(0, SAOStats.maxFatigue));
  }

  /// 동작의 스탯 변화를 [eventEffects] 표대로 반영한다.
  void handleEvent(HudAction action) {
    final delta = eventEffects[action];
    if (delta != null) applyDelta(delta);
  }

  /// 저장해 둔 스탯으로 바꾼다 (로그인 시 오늘 마지막 값 복원).
  void restore(SAOStats stats) {
    state = stats;
  }

  void applyDelta(StatDelta delta) {
    state = SAOStats(
      hp: (state.hp + delta.hp).clamp(0, SAOStats.maxHp),
      sp: (state.sp + delta.sp).clamp(0, SAOStats.maxSp),
      mp: (state.mp + delta.mp).clamp(0, SAOStats.maxMp),
      fatigue: (state.fatigue + delta.fatigue).clamp(0, SAOStats.maxFatigue),
    );
  }
}

/// Provider 정의
final statsProvider = StateNotifierProvider<StatsNotifier, SAOStats>((ref) {
  return StatsNotifier();
});
