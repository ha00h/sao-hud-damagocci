import 'package:flutter/material.dart';
import 'package:saohud_desktop/hud/hud_window.dart';
import 'package:saohud_desktop/models/hud_action.dart';
import 'package:saohud_desktop/widgets/sao_window_frame.dart';

/// 인벤토리 칸 정의. 나중에 아이템을 빼려면 아래 [inventoryItems]에서 해당 줄만 지우면 된다.
enum InventoryItemId {
  mirror,
  deepEye,
  drink,
  snack,
}

class InventoryItemDef {
  const InventoryItemDef({
    required this.id,
    required this.label,
    required this.icon,
    this.window,
    this.countOf,
  });

  final InventoryItemId id;
  final String label;
  final Widget icon;

  /// null이면 창을 열지 않는 표시용 아이템 (횟수 등).
  final HudWindowKind? window;

  /// 스냅샷에서 횟수를 셀 동작들. null이면 횟수 표시 없음.
  final Iterable<HudAction> Function()? countOf;
}

Iterable<HudAction> _drinkActions() => HudAction.drinkActions;
Iterable<HudAction> _snackActions() => const [HudAction.eatSnack];

/// 인벤토리에 보이는 아이템 목록 (손거울 다음이 심층안).
const inventoryItems = <InventoryItemDef>[
  InventoryItemDef(
    id: InventoryItemId.mirror,
    label: '손거울',
    icon: Icon(Icons.face_retouching_natural, size: 30, color: saoWindowText),
    window: HudWindowKind.mirror,
  ),
  // 심층안은 당분간 숨김. 다시 쓰려면 아래 줄을 살리면 된다.
  // InventoryItemDef(
  //   id: InventoryItemId.deepEye,
  //   label: '심층안',
  //   icon: Icon(Icons.visibility, size: 30, color: Color(0xFF6C5CE7)),
  //   window: HudWindowKind.deepEye,
  // ),
  InventoryItemDef(
    id: InventoryItemId.drink,
    label: '음료',
    icon: Icon(Icons.local_drink, size: 30, color: Color(0xFF3FA7D6)),
    countOf: _drinkActions,
  ),
  InventoryItemDef(
    id: InventoryItemId.snack,
    label: '간식',
    icon: Icon(Icons.cookie, size: 30, color: Color(0xFFC98A3E)),
    countOf: _snackActions,
  ),
];
