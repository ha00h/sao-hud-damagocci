import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// SAO-UI 텍스처는 256x256 UV 좌표계를 기준으로 그려졌고, 에셋은 1024px(4배)로 저장되어 있다.
const double kSaoTexelScale = 4;

/// 화면 1 UV 단위당 논리 픽셀 수.
const double kSaoUiScale = 2;

class SaoTextures {
  const SaoTextures({required this.gui, required this.guiCustom, required this.icons});

  final ui.Image gui;
  final ui.Image guiCustom;
  final ui.Image icons;
}

Future<ui.Image> _loadImage(String asset) async {
  final data = await rootBundle.load(asset);
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
  final frame = await codec.getNextFrame();
  return frame.image;
}

final saoTexturesProvider = FutureProvider<SaoTextures>((ref) async {
  final images = await Future.wait([
    _loadImage('assets/images/gui.png'),
    _loadImage('assets/images/guiCustom.png'),
    _loadImage('assets/images/icons.png'),
  ]);
  return SaoTextures(gui: images[0], guiCustom: images[1], icons: images[2]);
});

/// SAO-UI `ColorUtil` 팔레트 (원본은 RGBA, 여기서는 ARGB).
abstract final class SaoColors {
  static const defaultColor = Color(0xFFFFFFFF);
  static const defaultFont = Color(0xFF888888);
  static const hover = Color(0xFFFFBA66);
  static const hoverFont = Color(0xFFFFFFFF);
  static const food = Color(0xFF8EE1E8);
}

/// SAO-UI `HealthStep`: 체력 비율에 따른 바 색상.
Color saoHealthColor(double ratio) {
  if (ratio <= 0.1) return const Color(0xFFBD0000);
  if (ratio <= 0.2) return const Color(0xFFF40000);
  if (ratio <= 0.3) return const Color(0xFFF47800);
  if (ratio <= 0.4) return const Color(0xFFF4BD00);
  if (ratio <= 0.5) return const Color(0xFFEDEB38);
  return const Color(0xFF93F43E);
}

/// `icons.png`의 16x16 아이콘 (SAO-UI `IconCore` 순서).
enum SaoIcon {
  option,
  help,
  logout,
  cancel,
  confirm,
  settings,
  navigation,
  message,
  social,
  profile,
  equipment,
  items,
  skills,
  guild,
  party,
  friend,
  create,
  invite,
  quest,
  fieldMap,
  dungeonMap,
  armor,
  accessory,
  messageReceived,
  crafting,
  sprinting,
  sneaking;

  Rect get src => Rect.fromLTWH((index % 16) * 16.0, (index ~/ 16) * 16.0, 16, 16);
}

/// UV 좌표 [src] 영역을 [dst]에 그린다. [tint]는 원본의 glColor처럼 곱해진다.
void drawSaoSprite(Canvas canvas, ui.Image image, Rect src, Rect dst, {Color? tint}) {
  final paint = Paint()..filterQuality = FilterQuality.low;
  if (tint != null) {
    paint.colorFilter = ColorFilter.mode(tint, BlendMode.modulate);
  }
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(
      src.left * kSaoTexelScale,
      src.top * kSaoTexelScale,
      src.width * kSaoTexelScale,
      src.height * kSaoTexelScale,
    ),
    dst,
    paint,
  );
}

/// 스프라이트 한 조각을 위젯 크기에 맞춰 그리는 위젯.
class SaoSprite extends StatelessWidget {
  const SaoSprite({super.key, required this.image, required this.src, required this.size, this.tint});

  final ui.Image image;
  final Rect src;
  final Size size;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: size, painter: _SpritePainter(image, src, tint));
  }
}

class _SpritePainter extends CustomPainter {
  _SpritePainter(this.image, this.src, this.tint);

  final ui.Image image;
  final Rect src;
  final Color? tint;

  @override
  void paint(Canvas canvas, Size size) {
    drawSaoSprite(canvas, image, src, Offset.zero & size, tint: tint);
  }

  @override
  bool shouldRepaint(_SpritePainter old) => old.image != image || old.src != src || old.tint != tint;
}
