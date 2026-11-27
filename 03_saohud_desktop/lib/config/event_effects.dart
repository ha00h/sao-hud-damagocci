import 'package:saohud_desktop/models/hud_action.dart';

/// 동작 하나가 스탯에 주는 변화량. 결과는 0~100으로 잘린다.
class StatDelta {
  const StatDelta({this.hp = 0, this.sp = 0, this.mp = 0, this.fatigue = 0});

  final double hp;
  final double sp;
  final double mp;
  final double fatigue;
}

/// 앉아 있는 동안(sit_down 이후 stand_up/away 전까지) [interval]마다 반영되는 스탯 변화.
const sittingEffects = <({Duration interval, StatDelta delta})>[
  (interval: Duration(seconds: 6), delta: StatDelta(hp: -1, mp: -1, fatigue: 1)),
  (interval: Duration(seconds: 12), delta: StatDelta(sp: -1)),
];

/// 동작별 스탯 변화. 표에 없는 동작은 기록만 남고 스탯은 그대로다.
const eventEffects = <HudAction, StatDelta>{
  HudAction.standUp: StatDelta(hp: 0, sp: 0, mp: 5, fatigue: -3),
  HudAction.sitDown: StatDelta(hp: 0, sp: 0, mp: 0, fatigue: 0),
  HudAction.stretchNeck: StatDelta(hp: 0, sp: 0, mp: 3, fatigue: -2),
  HudAction.stretchArms: StatDelta(hp: 0, sp: 0, mp: 3, fatigue: -3),
  HudAction.stretchWaist: StatDelta(hp: 0, sp: 0, mp: 5, fatigue: -5),
  HudAction.yawn: StatDelta(hp: 0, sp: -2, mp: 0, fatigue: 5),
  HudAction.drowsyNod: StatDelta(hp: -2, sp: 0, mp: -5, fatigue: 1),
  HudAction.drinkWater: StatDelta(hp: 5, sp: 15),
  HudAction.drinkCocacola: StatDelta(hp: 5, sp: 15),
  HudAction.drinkPepsi: StatDelta(hp: 5, sp: 15),
  HudAction.eatSnack: StatDelta(hp: 15),
  HudAction.away: StatDelta(hp: -3, sp: 0, mp: 3, fatigue: 0),
  HudAction.returned: StatDelta(hp: 0, sp: 0, mp: 0, fatigue: 0),
  HudAction.awayRestroom: StatDelta(hp: 20, sp: -20, mp: 3, fatigue: -10),
  HudAction.awayRefill: StatDelta(mp: 3, fatigue: -10),
  HudAction.awayMeal: StatDelta(hp: 100, sp: 100, mp: 100, fatigue: 20),
  HudAction.awayMeeting: StatDelta(sp: -15, fatigue: 30),
};
