import 'package:flutter/material.dart';
import 'package:saohud_desktop/config/status_effects.dart';
import 'package:saohud_desktop/widgets/sao_window_frame.dart';

/// 상태이상 모양 하나를 [color]로 그린다.
class StatusGlyphIcon extends StatelessWidget {
  const StatusGlyphIcon({super.key, required this.glyph, required this.color, this.size = 12});

  final StatusGlyph glyph;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final icon = glyph.icon;
    if (icon != null) return Icon(icon, size: size, color: color);
    return CustomPaint(size: Size.square(size), painter: _SkullPainter(color));
  }
}

class _SkullPainter extends CustomPainter {
  _SkullPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final fill = Paint()..color = color;
    final cut = Paint()..blendMode = BlendMode.clear;

    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawCircle(Offset(s * 0.5, s * 0.42), s * 0.36, fill);
    canvas.drawRRect(
      RRect.fromLTRBR(s * 0.3, s * 0.58, s * 0.7, s * 0.9, Radius.circular(s * 0.07)),
      fill,
    );
    canvas.drawOval(Rect.fromCenter(center: Offset(s * 0.35, s * 0.45), width: s * 0.2, height: s * 0.22), cut);
    canvas.drawOval(Rect.fromCenter(center: Offset(s * 0.65, s * 0.45), width: s * 0.2, height: s * 0.22), cut);
    canvas.drawPath(
      Path()
        ..moveTo(s * 0.5, s * 0.56)
        ..lineTo(s * 0.45, s * 0.65)
        ..lineTo(s * 0.55, s * 0.65)
        ..close(),
      cut,
    );
    final teeth = Paint()
      ..blendMode = BlendMode.clear
      ..strokeWidth = s * 0.06;
    for (final x in const [0.43, 0.57]) {
      canvas.drawLine(Offset(s * x, s * 0.74), Offset(s * x, s * 0.9), teeth);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SkullPainter old) => old.color != color;
}

/// 아이디 옆에 붙는 상태이상 표시: 어두운 원 + 색 테두리 + 모양.
class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.rule, this.size = 18, this.tooltip = true});

  final StatusRule rule;
  final double size;

  /// 마우스를 올리면 이름을 툴팁으로 보여줄지.
  final bool tooltip;

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xD91B1B1B),
        shape: BoxShape.circle,
        border: Border.all(color: rule.color, width: (size * 0.065).clamp(1.2, 3.0)),
        boxShadow: [BoxShadow(color: rule.color.withValues(alpha: 0.6), blurRadius: size * 0.22)],
      ),
      child: StatusGlyphIcon(glyph: rule.glyph, color: rule.color, size: size * 0.66),
    );
    return tooltip ? Tooltip(message: rule.label, child: badge) : badge;
  }
}

/// 상단 중앙의 상태이상 줄: 큰 아이콘만 늘어놓고, 마우스를 올린 아이콘의 설명을 아래에 보여준다.
class StatusStrip extends StatefulWidget {
  const StatusStrip({super.key, required this.statuses, this.iconSize = 44});

  final List<StatusRule> statuses;
  final double iconSize;

  @override
  State<StatusStrip> createState() => _StatusStripState();
}

class _StatusStripState extends State<StatusStrip> {
  String? _hovered;

  @override
  Widget build(BuildContext context) {
    final hovered = widget.statuses.where((r) => r.id == _hovered).firstOrNull;
    return Padding(
      padding: const EdgeInsets.all(8),
      // 설명이 나타나도 폭이 그대로여야 아이콘이 마우스 아래에서 움직이지 않는다 (창 크기 진동 방지).
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: StatusToast.width),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final rule in widget.statuses)
                  Padding(
                    key: ValueKey(rule.id),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: MouseRegion(
                      onEnter: (_) => setState(() => _hovered = rule.id),
                      onExit: (_) => setState(() => _hovered = null),
                      child: StatusBadge(rule: rule, size: widget.iconSize, tooltip: false),
                    ),
                  ),
              ],
            ),
            if (hovered != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: StatusToast(key: ValueKey(hovered.id), rule: hovered),
              ),
          ],
        ),
      ),
    );
  }
}

/// 상태이상에 걸린 순간 HP 바 옆에 잠깐 뜨는 알림.
class StatusToast extends StatelessWidget {
  const StatusToast({super.key, required this.rule});

  static const width = 250.0;

  final StatusRule rule;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(-12 * (1 - t), 0), child: child),
      ),
      child: Container(
        width: width,
        padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF4F4F4),
          border: Border(left: BorderSide(color: rule.color, width: 4)),
          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 6, offset: Offset(0, 2))],
        ),
        child: Row(
          children: [
            StatusBadge(rule: rule, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '상태이상: ${rule.label}',
                    style: const TextStyle(color: saoWindowText, fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    rule.message,
                    style: const TextStyle(color: saoWindowSubText, fontSize: 11, height: 1.3),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
