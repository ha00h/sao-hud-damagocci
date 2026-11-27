import 'package:saohud_desktop/models/hud_action.dart';

/// 레벨(사용일수)별 퀘스트 목표 횟수.
///
/// 키는 그 구간이 시작되는 레벨이다. 레벨에 맞는 가장 큰 키의 목표를 쓴다.
/// 예) 레벨 5 → 4 구간, 레벨 20 → 15 구간.
const questTable = <int, Map<HudAction, int>>{
  1: {
    HudAction.standUp: 3,
    HudAction.stretchNeck: 2,
    HudAction.stretchArms: 2,
    HudAction.stretchWaist: 1,
    HudAction.drinkWater: 4,
  },
  4: {
    HudAction.standUp: 4,
    HudAction.stretchNeck: 3,
    HudAction.stretchArms: 3,
    HudAction.stretchWaist: 2,
    HudAction.drinkWater: 5,
  },
  8: {
    HudAction.standUp: 5,
    HudAction.stretchNeck: 4,
    HudAction.stretchArms: 4,
    HudAction.stretchWaist: 3,
    HudAction.drinkWater: 6,
  },
  15: {
    HudAction.standUp: 6,
    HudAction.stretchNeck: 5,
    HudAction.stretchArms: 5,
    HudAction.stretchWaist: 4,
    HudAction.drinkWater: 8,
  },
};

Map<HudAction, int> questTargetsFor(int level) {
  var start = questTable.keys.first;
  for (final key in questTable.keys) {
    if (key <= level && key > start) start = key;
  }
  return questTable[start]!;
}
