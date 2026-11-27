import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/providers/record_sync_provider.dart';
import 'package:saohud_desktop/providers/stats_provider.dart';
import 'package:saohud_desktop/providers/status_provider.dart';
import 'package:saohud_desktop/providers/usage_provider.dart';
import 'package:saohud_desktop/sao/sao_textures.dart';
import 'package:saohud_desktop/widgets/status_effects.dart';

const _frameColor = Color(0xF2F4F4F4);
const _trackColor = Color(0xD92A2D36);
const _labelColor = Color(0xFF6A6A6A);
const _spColor = SaoColors.food;
const _mpColor = Color(0xFF5B8CFF);
const _textShadows = [
  Shadow(color: Colors.black87, blurRadius: 3),
  Shadow(color: Colors.black54, offset: Offset(1, 1)),
];

/// 좌상단 HUD: [Level 원 + 피로도 링] [아이디 / HP / SP / MP].
class SaoHpBar extends ConsumerWidget {
  const SaoHpBar({super.key, required this.username, this.onDoubleTap});

  final String username;
  final VoidCallback? onDoubleTap;

  static const _hpWidth = 280.0;
  static const _spWidth = 220.0;
  static const _mpWidth = 200.0; // 190,
  static const _hpHeight = 18.0;
  static const _barHeight = 12.0;
  static const _nameHeight = 20.0;
  static const _orbSize = 78.0;
  static const _orbGap = 10.0;
  static const _padding = EdgeInsets.fromLTRB(6, 6, 16, 6);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(statsProvider);
    final level = ref.watch(usageDaysProvider(username)).valueOrNull ?? 1;
    final statuses = ref.watch(statusEffectsProvider);

    return GestureDetector(
      onDoubleTap: onDoubleTap,
      child: CustomPaint(
        painter: _HudBackdropPainter(),
        child: Padding(
          padding: _padding,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SaoLevelOrb(level: level, fatigue: stats.fatigue, size: _orbSize),
              const SizedBox(width: _orbGap),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: _hpWidth,
                    height: _nameHeight,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Flexible(
                          child: Text(
                            username,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                              shadows: _textShadows,
                            ),
                          ),
                        ),
                        for (final status in statuses) ...[
                          const SizedBox(width: 5),
                          StatusBadge(rule: status),
                        ],
                        const Spacer(),
                        AutoSaveIndicator(visible: ref.watch(recordSyncingProvider)),
                        // Text(
                        //   '${stats.hp.round()} / 100',
                        //   style: const TextStyle(
                        //     color: Colors.white,
                        //     fontSize: 11,
                        //     fontWeight: FontWeight.w600,
                        //     shadows: _textShadows,
                        //   ),
                        // ),
                        const SizedBox(width: 10),
                      ],
                    ),
                  ),
                  const SizedBox(height: _HudBackdropPainter.nameGap),
                  SaoGauge(
                      label: 'HP',
                      value: stats.hp / SAOStats.maxHp,
                      color: saoHealthColor(stats.hp / SAOStats.maxHp),
                      width: _hpWidth,
                      height: _hpHeight),
                  const SizedBox(height: _HudBackdropPainter.hpGap),
                  SaoGauge(
                      label: 'SP',
                      value: stats.sp / SAOStats.maxSp,
                      color: _spColor,
                      width: _spWidth,
                      height: _barHeight),
                  const SizedBox(height: _HudBackdropPainter.barGap),
                  SaoGauge(
                      label: 'MP',
                      value: stats.mp / SAOStats.maxMp,
                      color: _mpColor,
                      width: _mpWidth,
                      height: _barHeight),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 기록을 올리는 동안 아이디 줄 오른쪽에 뜨는 "자동저장중" 표시.
class AutoSaveIndicator extends StatelessWidget {
  const AutoSaveIndicator({super.key, required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 250),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 11,
            child: visible
                ? const CircularProgressIndicator(strokeWidth: 2, color: SaoColors.hover)
                : null,
          ),
          const SizedBox(width: 5),
          const Text(
            '자동저장중',
            style: TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w600,
              shadows: _textShadows,
            ),
          ),
        ],
      ),
    );
  }
}

/// HUD 전체 뒤에 깔리는 배경: Level 원 + 게이지 길이를 따라 계단식 사선으로 잘린 판.
class _HudBackdropPainter extends CustomPainter {
  static const nameGap = 3.0;
  static const hpGap = 4.0;
  static const barGap = 3.0;

  static const _margin = 8.0;
  static const _orbMargin = 5.0;
  static const _fill = Color(0x99101218);
  static const _border = Color(0x40FFFFFF);

  @override
  void paint(Canvas canvas, Size size) {
    const p = SaoHpBar._padding;
    const orbR = SaoHpBar._orbSize / 2;
    final orbCenter = Offset(p.left + orbR, p.top + orbR);

    const columnHeight = SaoHpBar._nameHeight +
        nameGap +
        SaoHpBar._hpHeight +
        hpGap +
        SaoHpBar._barHeight +
        barGap +
        SaoHpBar._barHeight;
    final contentHeight = size.height - p.vertical;
    final left = p.left + SaoHpBar._orbSize + SaoHpBar._orbGap;
    final top = p.top + (contentHeight - columnHeight) / 2;

    // 각 게이지: (위 y, 아래 y, 오른쪽 끝 x). 게이지 사선은 높이당 0.7.
    final hpTop = top + SaoHpBar._nameHeight + nameGap;
    final spTop = hpTop + SaoHpBar._hpHeight + hpGap;
    final mpTop = spTop + SaoHpBar._barHeight + barGap;
    final bars = [
      (hpTop, hpTop + SaoHpBar._hpHeight, left + SaoHpBar._hpWidth),
      (spTop, spTop + SaoHpBar._barHeight, left + SaoHpBar._spWidth),
      (mpTop, mpTop + SaoHpBar._barHeight, left + SaoHpBar._mpWidth),
    ];
    const slope = 0.7;
    double edgeX((double, double, double) bar, double y) =>
        bar.$3 + _margin - slope * (y - bar.$1);

    final panelTop = top - _margin;
    final panelBottom = bars.last.$2 + _margin;
    final panel = Path()
      ..moveTo(orbCenter.dx, panelTop)
      ..lineTo(edgeX(bars.first, bars.first.$1), panelTop);
    for (var i = 0; i < bars.length; i++) {
      final bar = bars[i];
      final endY =
          i + 1 < bars.length ? (bar.$2 + bars[i + 1].$1) / 2 : panelBottom;
      if (i == 0) panel.lineTo(edgeX(bar, bar.$1), bar.$1);
      panel.lineTo(edgeX(bar, endY), endY);
      if (i + 1 < bars.length) panel.lineTo(edgeX(bars[i + 1], endY), endY);
    }
    panel
      ..lineTo(orbCenter.dx, panelBottom)
      ..close();

    final shape = Path.combine(
      PathOperation.union,
      panel,
      Path()
        ..addOval(
            Rect.fromCircle(center: orbCenter, radius: orbR + _orbMargin)),
    );

    canvas.drawShadow(shape, Colors.black, 4, true);
    canvas.drawPath(shape, Paint()..color = _fill);
    canvas.drawPath(
      shape,
      Paint()
        ..color = _border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_HudBackdropPainter old) => false;
}

/// 오른쪽 끝이 사선으로 잘린 SAO 스타일 게이지.
class SaoGauge extends StatelessWidget {
  const SaoGauge({
    super.key,
    required this.label,
    required this.value,
    required this.color,
    required this.width,
    required this.height,
  });

  final String label;
  final double value;
  final Color color;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
      builder: (context, ratio, _) => CustomPaint(
        size: Size(width, height),
        painter: _GaugePainter(label: label, ratio: ratio, color: color),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter(
      {required this.label, required this.ratio, required this.color});

  final String label;
  final double ratio;
  final Color color;

  static Path _slanted(Rect r, double slant) => Path()
    ..moveTo(r.left, r.top)
    ..lineTo(r.right, r.top)
    ..lineTo(r.right - slant, r.bottom)
    ..lineTo(r.left, r.bottom)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final slant = h * 0.7;
    final outer = _slanted(Offset.zero & size, slant);
    canvas.drawShadow(outer, Colors.black, 2, false);
    canvas.drawPath(outer, Paint()..color = _frameColor);

    final text = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
            color: _labelColor,
            fontSize: h * 0.62,
            fontWeight: FontWeight.w800,
            height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final labelWidth = text.width + h * 0.7;
    text.paint(
        canvas, Offset((labelWidth - text.width) / 2, (h - text.height) / 2));

    final inset = math.max(2.0, h * 0.14);
    final inner =
        Rect.fromLTRB(labelWidth, inset, size.width - inset, h - inset);
    final innerPath = _slanted(inner, slant * inner.height / h);
    canvas.drawPath(innerPath, Paint()..color = _trackColor);

    canvas.save();
    canvas.clipPath(innerPath);
    if (ratio > 0) {
      final fill = Rect.fromLTWH(
          inner.left, inner.top, inner.width * ratio, inner.height);
      canvas.drawRect(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(color, Colors.white, 0.35)!,
              color,
              Color.lerp(color, Colors.black, 0.15)!
            ],
            stops: const [0, 0.45, 1],
          ).createShader(fill),
      );
    }
    final tick = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (final t in const [1 / 3, 2 / 3]) {
      final x = inner.left + inner.width * t;
      canvas.drawLine(Offset(x, inner.top), Offset(x, inner.bottom), tick);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.ratio != ratio || old.color != color || old.label != label;
}

/// 사용일수(Level)를 보여주는 원. 바깥 링이 피로도(0~100).
class SaoLevelOrb extends StatelessWidget {
  const SaoLevelOrb(
      {super.key, required this.level, required this.fatigue, this.size = 78});

  final int level;
  final double fatigue;
  final double size;

  static Color fatigueColor(double fatigue) {
    final t = (fatigue / 100).clamp(0.0, 1.0);
    if (t >= 0.8) return const Color(0xFFE53935);
    return Color.lerp(
        const Color(0xFFB9A6FF), const Color(0xFF8E24AA), t / 0.8)!;
  }

  @override
  Widget build(BuildContext context) {
    final color = fatigueColor(fatigue);
    return SizedBox(
      width: size,
      height: size + 6,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(end: (fatigue / 100).clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutCubic,
            builder: (context, ratio, _) => CustomPaint(
              size: Size.square(size),
              painter: _OrbPainter(fatigue: ratio, color: color),
            ),
          ),
          Positioned.fill(
            bottom: 6,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Text(
                //   'Lv',
                //   style: TextStyle(color: SaoColors.hover, fontSize: size * 0.14, fontWeight: FontWeight.w800, height: 1),
                // ),
                Text(
                  '$level',
                  style: TextStyle(
                    color: const Color(0xFF4A4A4A),
                    fontSize: size * (level >= 100 ? 0.26 : 0.32),
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: _frameColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: color, width: 1.2),
                boxShadow: const [
                  BoxShadow(color: Colors.black38, blurRadius: 3)
                ],
              ),
              child: Text(
                '피로 ${fatigue.round()}',
                style: TextStyle(
                    color: color,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    height: 1.2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrbPainter extends CustomPainter {
  _OrbPainter({required this.fatigue, required this.color});

  final double fatigue;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    const ringWidth = 7.0;
    final ringRadius = radius - ringWidth / 2 - 1;

    canvas.drawCircle(
        center,
        radius - 1,
        Paint()
          ..color = Colors.black26
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    canvas.drawCircle(
        center,
        ringRadius,
        Paint()
          ..color = _frameColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = ringWidth + 2);

    final arcRect = Rect.fromCircle(center: center, radius: ringRadius);
    canvas.drawArc(
        arcRect,
        0,
        math.pi * 2,
        false,
        Paint()
          ..color = _trackColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = ringWidth - 2);
    if (fatigue > 0) {
      canvas.drawArc(
          arcRect,
          -math.pi / 2,
          math.pi * 2 * fatigue,
          false,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = ringWidth - 2);
    }

    final discRadius = ringRadius - ringWidth / 2 - 2;
    final disc = Rect.fromCircle(center: center, radius: discRadius);
    canvas.drawCircle(
        center,
        discRadius,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.3, -0.4),
            colors: [Colors.white, Color(0xFFE6E6E6)],
          ).createShader(disc));
    canvas.drawCircle(
        center,
        discRadius,
        Paint()
          ..color = const Color(0xFFB5B5B5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(_OrbPainter old) =>
      old.fatigue != fatigue || old.color != color;
}
