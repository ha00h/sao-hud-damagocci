import 'package:flutter/material.dart';
import 'package:saohud_desktop/sao/sao_textures.dart';

/// 분석 대상 동작. [id]는 Python 서버가 보내는 평문 문자열이다.
/// - 서버 → 앱: 스킬 동작([isSkill])과 복귀(`return`)
/// - 앱에서만 발생: 부재 사유(`away_*`). 서버로 보내지 않고 앱이 기록한다.
enum HudAction {
  // 일어서기 (event: "stand_up")
  // 앉기 (event: "sit_down")
  // 스트레칭1 - 목 돌리기 (event: "stretch_neck")
  // 스트레칭2 - 팔 들기 (event: "stretch_arms")
  // 스트레칭3 - 허리 돌리기 (event: "stretch_waist")
  // 하품 (event: "yawn")
  // 졸음 - 눈 감고 끄덕이기 (event: "drowsy_nod")
  // 물 섭취 (event: "drink_water")
  // 코카콜라 섭취 (event: "drink_cocacola")
  // 펩시 섭취 (event: "drink_pepsi")
  // 간식 섭취 (event: "eat_snack")
  // 자리 비움 (event: "away" / 복귀 시 "return")
  standUp('stand_up', '일어서기', SaoIcon.sprinting),
  sitDown('sit_down', '앉기', SaoIcon.sprinting),
  stretchNeck('stretch_neck', '스트레칭1 - 목 돌리기', SaoIcon.sprinting),
  stretchArms('stretch_arms', '스트레칭2 - 팔 들기', SaoIcon.sprinting),
  stretchWaist('stretch_waist', '스트레칭3 - 허리 돌리기', SaoIcon.sprinting),
  yawn('yawn', '하품', SaoIcon.messageReceived),
  drowsyNod('drowsy_nod', '졸음 - 눈 감고 끄덕이기', SaoIcon.sprinting),
  drinkWater('drink_water', '물 섭취', SaoIcon.items),
  drinkCocacola('drink_cocacola', '코카콜라 섭취', SaoIcon.items),
  drinkPepsi('drink_pepsi', '펩시 섭취', SaoIcon.items),
  eatSnack('eat_snack', '간식 섭취', SaoIcon.items),
  away('away', '자리 비움', SaoIcon.sneaking),
  returned('return', '복귀', SaoIcon.sneaking, isSkill: false),

  awayRestroom('away_restroom', '부재: 화장실', SaoIcon.sneaking, isSkill: false),
  awayRefill('away_refill', '부재: 물/간식 보충', SaoIcon.sneaking, isSkill: false),
  awayMeal('away_meal', '부재: 식사', SaoIcon.sneaking, isSkill: false),
  awayMeeting('away_meeting', '부재: 회의/수다', SaoIcon.sneaking, isSkill: false);

  const HudAction(this.id, this.label, this.icon, {this.isSkill = true});

  final String id;
  final String label;
  final SaoIcon icon;

  /// 스킬 메뉴에 노출되는 분석 대상 동작인지 (부재 사유는 false).
  final bool isSkill;

  static Iterable<HudAction> get skills => values.where((a) => a.isSkill);

  /// 음료 계열 (물·콜라·펩시). 수분/퀘스트/인벤 합산에 사용.
  static const drinkActions = {drinkWater, drinkCocacola, drinkPepsi};

  /// 창(스킬·퀘스트) 안의 원형 배지에 쓰는 아이콘.
  IconData get badgeIcon => switch (this) {
        standUp => Icons.accessibility_new,
        sitDown => Icons.event_seat,
        stretchNeck => Icons.self_improvement,
        stretchArms => Icons.sports_gymnastics,
        stretchWaist => Icons.rotate_right,
        yawn => Icons.sentiment_neutral,
        drowsyNod => Icons.bedtime,
        drinkWater => Icons.local_drink,
        drinkCocacola => Icons.local_drink,
        drinkPepsi => Icons.local_drink,
        eatSnack => Icons.cookie,
        away => Icons.directions_run,
        returned => Icons.keyboard_return,
        awayRestroom => Icons.wc,
        awayRefill => Icons.local_cafe,
        awayMeal => Icons.restaurant,
        awayMeeting => Icons.groups,
      };

  /// 리포트 문장 "OO 님이 {reportPhrase}. (HH:mm:ss)"의 서술부.
  String get reportPhrase => switch (this) {
        standUp => '일어나셨습니다',
        sitDown => '앉았습니다',
        stretchNeck => '목 스트레칭을 했습니다',
        stretchArms => '팔 스트레칭을 했습니다',
        stretchWaist => '허리 스트레칭을 했습니다',
        yawn => '하품을 했습니다',
        drowsyNod => '꾸벅꾸벅 졸았습니다',
        drinkWater => '물을 마셨습니다',
        drinkCocacola => '코카콜라를 마셨습니다',
        drinkPepsi => '펩시를 마셨습니다',
        eatSnack => '간식을 먹었습니다',
        away => '자리를 비웠습니다',
        returned => '자리로 돌아오셨습니다',
        awayRestroom => '화장실에 다녀왔습니다',
        awayRefill => '물/간식을 보충하고 왔습니다',
        awayMeal => '식사를 하고 왔습니다',
        awayMeeting => '회의/수다를 하고 왔습니다',
      };

  static HudAction? fromId(String id) {
    for (final action in values) {
      if (action.id == id) return action;
    }
    return null;
  }
}

/// 기록된 동작 하나.
class HudEvent {
  const HudEvent(this.action, this.at);

  final HudAction action;
  final DateTime at;

  Map<String, Object> toJson() =>
      {'id': action.id, 'at': at.millisecondsSinceEpoch};

  static HudEvent? fromJson(Map<dynamic, dynamic> json) {
    final action = HudAction.fromId(json['id'] as String? ?? '');
    final at = json['at'];
    if (action == null || at is! int) return null;
    return HudEvent(action, DateTime.fromMillisecondsSinceEpoch(at));
  }
}
