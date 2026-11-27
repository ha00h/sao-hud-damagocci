import 'package:flutter/material.dart';
import 'package:saohud_desktop/models/hud_action.dart';

/// 마켓 상품. [url]만 채워 주면 브라우저로 열린다.
class MarketItem {
  const MarketItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.url,
    this.trackAction,
    this.orderThreshold = 0,
  });

  final String id;
  final String label;
  final Widget icon;

  /// 비어 있으면 아직 링크 없음 (탭해도 열리지 않음).
  final String url;

  /// 이 동작을 [orderThreshold]번 할 때마다 주문 확인을 띄운다. null이면 자동 제안 없음.
  final HudAction? trackAction;

  /// 0이면 자동 제안 없음.
  final int orderThreshold;

  bool get hasLink => url.trim().isNotEmpty;

  bool get offersOrder => trackAction != null && orderThreshold > 0;
}

/// 쿠팡 파트너스 필수 고지.
const marketPartnersNotice =
    '이 포스팅은 쿠팡 파트너스 활동의 일환으로, 이에 따른 일정액의 수수료를 제공받습니다.';

/// 마켓에 보이는 상품. 링크는 여기 url만 바꾸면 된다.
const marketItems = <MarketItem>[
  MarketItem(
    id: 'pepero',
    label: '빼빼로',
    icon: Icon(Icons.cookie, size: 30, color: Color(0xFFC98A3E)),
    url: 'https://link.coupang.com/a/i0EKTq1P4u',
    trackAction: HudAction.eatSnack,
    orderThreshold: 5,
  ),
  MarketItem(
    id: 'cocacola',
    label: '코카콜라',
    icon: Icon(Icons.local_drink, size: 30, color: Color(0xFFC62828)),
    url: 'https://link.coupang.com/a/i0EO8q5wqq',
    trackAction: HudAction.drinkCocacola,
    orderThreshold: 10,
  ),
  MarketItem(
    id: 'pepsi',
    label: '펩시',
    icon: Icon(Icons.local_drink, size: 30, color: Color(0xFF1565C0)),
    url: 'https://link.coupang.com/a/i0EQZErnnU',
    trackAction: HudAction.drinkPepsi,
    orderThreshold: 10,
  ),
];

MarketItem? marketItemForAction(HudAction action) {
  for (final item in marketItems) {
    if (item.trackAction == action) return item;
  }
  return null;
}

/// [events]에서 [item] 추적 동작 횟수가 임계값 배수에 도달했는지.
bool shouldOfferMarketOrder(MarketItem item, List<HudEvent> events) {
  if (!item.offersOrder) return false;
  final count = events.where((e) => e.action == item.trackAction).length;
  return count > 0 && count % item.orderThreshold == 0;
}
