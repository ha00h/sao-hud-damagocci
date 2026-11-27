import 'package:flutter/services.dart';

/// 모니터 정보와 보조 모니터 가림막 (macOS `ScreenOverlayChannel`).
///
/// 좌표는 window_manager와 같다: 주 모니터 왼쪽 위가 원점, y는 아래로 증가.
abstract final class HudScreens {
  static const _channel = MethodChannel('saohud/screens');

  /// HP 창이 놓인 모니터의 영역.
  static Future<Rect> currentScreenFrame() async {
    final frame = await _channel.invokeMapMethod<String, num>('currentScreenFrame');
    if (frame == null) throw StateError('No screen frame');
    return Rect.fromLTWH(
      frame['x']!.toDouble(),
      frame['y']!.toDouble(),
      frame['width']!.toDouble(),
      frame['height']!.toDouble(),
    );
  }

  /// HP 창이 놓인 모니터를 제외한 모든 모니터를 반투명 검정으로 덮는다.
  static Future<void> showDimmers({double alpha = 0.6}) =>
      _channel.invokeMethod('showDimmers', {'alpha': alpha});

  static Future<void> hideDimmers() => _channel.invokeMethod('hideDimmers');
}
