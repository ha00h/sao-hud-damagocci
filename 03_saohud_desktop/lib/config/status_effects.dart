import 'package:flutter/material.dart';
import 'package:saohud_desktop/models/hud_action.dart';
import 'package:saohud_desktop/providers/stats_provider.dart';

enum HudStat { hp, sp, mp, fatigue }

/// 상태이상 아이콘 모양. [icon]이 null이면 직접 그리는 해골.
enum StatusGlyph {
  skull(null),
  water(Icons.water_drop),
  arm(Icons.sports_gymnastics),
  bolt(Icons.bolt),
  brokenHeart(Icons.heart_broken),
  chair(Icons.chair),
  snooze(Icons.snooze),
  sluggish(Icons.mood_bad),
  thirst(Icons.water_drop_outlined),
  bowl(Icons.rice_bowl),
  talk(Icons.forum),
  moon(Icons.nightlight_round);

  const StatusGlyph(this.icon);

  final IconData? icon;
}

/// 상태이상 판정에 쓰는 지금 상황.
class StatusContext {
  const StatusContext({
    required this.stats,
    required this.now,
    this.events = const [],
    this.sittingSince,
    this.sessionStart,
  });

  final SAOStats stats;
  final DateTime now;

  /// 동작 기록 (오래된 순).
  final List<HudEvent> events;

  /// 계속 앉아 있기 시작한 시각. 앉아 있지 않으면 null.
  final DateTime? sittingSince;

  /// 로그인한 시각.
  final DateTime? sessionStart;

  double stat(HudStat stat) => switch (stat) {
        HudStat.hp => stats.hp,
        HudStat.sp => stats.sp,
        HudStat.mp => stats.mp,
        HudStat.fatigue => stats.fatigue,
      };

  /// [actions] 중 가장 최근 기록. 없으면 null.
  HudEvent? last(Set<HudAction> actions) {
    for (final event in events.reversed) {
      if (actions.contains(event.action)) return event;
    }
    return null;
  }

  /// 최근 [window] 안의 [actions] 횟수. [resetBy] 동작이 있었으면 그 뒤만 센다.
  int recentCount(Set<HudAction> actions, Duration window, {Set<HudAction> resetBy = const {}}) {
    var count = 0;
    for (final event in events.reversed) {
      if (now.difference(event.at) > window || resetBy.contains(event.action)) break;
      if (actions.contains(event.action)) count++;
    }
    return count;
  }

  /// [action] 이후 [resetBy] 동작이 아직 없는지.
  bool lastsSince(HudAction action, Set<HudAction> resetBy) {
    final latest = last({action, ...resetBy});
    return latest != null && latest.action == action;
  }

  /// 가장 최근 [action]이 [duration] 안에 있었는지.
  bool within(HudAction action, Duration duration) {
    final latest = last({action});
    return latest != null && now.difference(latest.at) <= duration;
  }
}

/// [condition]이 참이면 걸리는 상태이상.
class StatusRule {
  StatusRule({
    required this.id,
    String? group,
    required this.condition,
    required this.glyph,
    required this.color,
    required this.label,
    required this.message,
  }) : group = group ?? id;

  /// 스탯이 [min]~[max] (양끝 포함) 구간에 있으면 걸린다. 같은 스탯끼리 한 그룹.
  StatusRule.stat({
    required this.id,
    required HudStat stat,
    double min = 0,
    double max = 100,
    required this.glyph,
    required this.color,
    required this.label,
    required this.message,
  })  : group = stat.name,
        condition = ((c) => c.stat(stat) >= min && c.stat(stat) <= max);

  final String id;

  /// 같은 그룹에서는 표에서 위에 있는 규칙 하나만 걸린다.
  final String group;
  final bool Function(StatusContext c) condition;
  final StatusGlyph glyph;
  final Color color;
  final String label;

  /// 상태이상에 걸리는 순간 알림에 쓰는 문장.
  final String message;
}

const _danger = Color(0xFFE53935);
const _stretches = {HudAction.stretchNeck, HudAction.stretchArms, HudAction.stretchWaist};

/// 상태이상 표. 같은 그룹에서는 위에 있는 규칙이 먼저 걸린다.
final statusRules = <StatusRule>[
  // 수치 구간
  // HP 최대는 200이므로 10%/30% 구간은 20/60.
  StatusRule.stat(
    id: 'hp_critical',
    stat: HudStat.hp,
    max: 20,
    glyph: StatusGlyph.skull,
    color: _danger,
    label: '전투불능',
    message: 'HP가 10% 이하입니다! 지금 바로 쉬면서 회복하세요.',
  ),
  StatusRule.stat(
    id: 'hp_low',
    stat: HudStat.hp,
    max: 60,
    glyph: StatusGlyph.skull,
    color: const Color(0xFFB04DFF),
    label: '빈사',
    message: 'HP가 30% 이하입니다. 물이나 간식으로 회복하세요.',
  ),
  StatusRule.stat(
    id: 'sp_critical',
    stat: HudStat.sp,
    max: 10,
    glyph: StatusGlyph.water,
    color: _danger,
    label: '심한 탈수',
    message: 'SP가 10% 이하입니다! 물을 꼭 마셔주세요.',
  ),
  StatusRule.stat(
    id: 'sp_low',
    stat: HudStat.sp,
    max: 30,
    glyph: StatusGlyph.water,
    color: const Color(0xFF4FC3F7),
    label: '탈수',
    message: 'SP가 30% 이하입니다. 물을 마셔주세요.',
  ),
  StatusRule.stat(
    id: 'mp_low',
    stat: HudStat.mp,
    max: 30,
    glyph: StatusGlyph.arm,
    color: const Color(0xFF5B8CFF),
    label: '경직',
    message: 'MP가 30% 이하입니다. 스트레칭을 해주세요.',
  ),
  StatusRule.stat(
    id: 'fatigue_max',
    stat: HudStat.fatigue,
    min: 90,
    glyph: StatusGlyph.bolt,
    color: _danger,
    label: '탈진',
    message: '피로도가 90 이상입니다! 하던 일을 멈추고 쉬세요.',
  ),
  StatusRule.stat(
    id: 'fatigue_high',
    stat: HudStat.fatigue,
    min: 70,
    glyph: StatusGlyph.bolt,
    color: const Color(0xFFFFC107),
    label: '과로',
    message: '피로도가 70 이상입니다. 잠깐 쉬어가세요.',
  ),
  StatusRule(
    id: 'weak',
    condition: (c) => c.stats.hp <= 60 && c.stats.sp <= 30,
    glyph: StatusGlyph.brokenHeart,
    color: const Color(0xFFFF6F91),
    label: '쇠약',
    message: 'HP와 SP가 모두 30% 이하입니다. 물과 간식을 챙기세요.',
  ),

  // 행동 패턴
  StatusRule(
    id: 'petrified',
    condition: (c) =>
        c.sittingSince != null && c.now.difference(c.sittingSince!) >= const Duration(minutes: 50),
    glyph: StatusGlyph.chair,
    color: const Color(0xFF9E9E9E),
    label: '석화',
    message: '50분 넘게 앉아 있었습니다. 일어나서 몸을 풀어주세요.',
  ),
  StatusRule(
    id: 'drowsy',
    condition: (c) =>
        c.recentCount({HudAction.drowsyNod}, const Duration(minutes: 10),
            resetBy: {HudAction.standUp, ..._stretches}) >=
        2,
    glyph: StatusGlyph.snooze,
    color: const Color(0xFF9575CD),
    label: '수면',
    message: '계속 졸고 있습니다. 일어서거나 스트레칭으로 깨어나세요.',
  ),
  StatusRule(
    id: 'sluggish',
    condition: (c) => c.recentCount({HudAction.yawn}, const Duration(minutes: 15)) >= 3,
    glyph: StatusGlyph.sluggish,
    color: const Color(0xFFBCAAA4),
    label: '나른함',
    message: '하품이 잦습니다. 환기하거나 잠깐 걸어보세요.',
  ),
  StatusRule(
    id: 'thirsty',
    condition: (c) {
      final since = c.last(HudAction.drinkActions)?.at ?? c.sessionStart;
      return since != null && c.now.difference(since) >= const Duration(hours: 2);
    },
    glyph: StatusGlyph.thirst,
    color: const Color(0xFF80DEEA),
    label: '갈증',
    message: '2시간 동안 음료를 마시지 않았습니다.',
  ),
  StatusRule(
    id: 'food_coma',
    condition: (c) => c.within(HudAction.awayMeal, const Duration(hours: 1)),
    glyph: StatusGlyph.bowl,
    color: const Color(0xFFFFB74D),
    label: '식곤증',
    message: '식사 후에는 졸리기 쉽습니다. 가볍게 몸을 움직여 보세요.',
  ),
  StatusRule(
    id: 'drained',
    condition: (c) => c.within(HudAction.awayMeeting, const Duration(minutes: 30)),
    glyph: StatusGlyph.talk,
    color: const Color(0xFFA1887F),
    label: '소진',
    message: '회의/수다로 기력이 빠졌습니다. 잠깐 숨을 고르세요.',
  ),
  StatusRule(
    id: 'night_shift',
    condition: (c) => c.now.hour >= 22 || c.now.hour < 5,
    glyph: StatusGlyph.moon,
    color: const Color(0xFF5C6BC0),
    label: '야근',
    message: '밤 10시가 넘었습니다. 오늘은 마무리하는 건 어떨까요?',
  ),
];

/// 지금 걸린 상태이상 (그룹마다 최대 하나, 표 순서).
List<StatusRule> activeStatuses(StatusContext context) {
  final seen = <String>{};
  return [
    for (final rule in statusRules)
      if (!seen.contains(rule.group) && rule.condition(context) && seen.add(rule.group)) rule,
  ];
}
