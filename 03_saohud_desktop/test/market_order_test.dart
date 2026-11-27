import 'package:flutter_test/flutter_test.dart';
import 'package:saohud_desktop/config/market_items.dart';
import 'package:saohud_desktop/models/hud_action.dart';

void main() {
  List<HudEvent> events(HudAction action, int count) => [
        for (var i = 0; i < count; i++) HudEvent(action, DateTime(2026, 11, 27, 10, i)),
      ];

  test('pepero offer every 5 snacks', () {
    final item = marketItemForAction(HudAction.eatSnack)!;
    expect(item.label, '빼빼로');
    expect(item.orderThreshold, 5);
    expect(shouldOfferMarketOrder(item, events(HudAction.eatSnack, 4)), isFalse);
    expect(shouldOfferMarketOrder(item, events(HudAction.eatSnack, 5)), isTrue);
    expect(shouldOfferMarketOrder(item, events(HudAction.eatSnack, 10)), isTrue);
    expect(shouldOfferMarketOrder(item, events(HudAction.eatSnack, 6)), isFalse);
  });

  test('cola and pepsi offer every 10 drinks', () {
    final cola = marketItemForAction(HudAction.drinkCocacola)!;
    final pepsi = marketItemForAction(HudAction.drinkPepsi)!;
    expect(cola.orderThreshold, 10);
    expect(pepsi.orderThreshold, 10);
    expect(shouldOfferMarketOrder(cola, events(HudAction.drinkCocacola, 9)), isFalse);
    expect(shouldOfferMarketOrder(cola, events(HudAction.drinkCocacola, 10)), isTrue);
    expect(shouldOfferMarketOrder(pepsi, events(HudAction.drinkPepsi, 20)), isTrue);
  });
}
