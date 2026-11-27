import 'package:flutter/material.dart';
import 'package:saohud_desktop/services/sound_service.dart';

/// SAO 다이얼로그의 원형 확인(초록)/취소(빨강) 버튼.
class SaoRoundButton extends StatefulWidget {
  const SaoRoundButton({
    super.key,
    required this.color,
    required this.icon,
    required this.tooltip,
    this.onTap,
    this.size = 42,
  });

  const SaoRoundButton.confirm({super.key, required this.tooltip, this.onTap, this.size = 42})
      : color = const Color(0xFF2E9E3E),
        icon = Icons.check_rounded;

  const SaoRoundButton.cancel({super.key, required this.tooltip, this.onTap, this.size = 42})
      : color = const Color(0xFFD32F2F),
        icon = Icons.close_rounded;

  final Color color;
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;

  @override
  State<SaoRoundButton> createState() => _SaoRoundButtonState();
}

class _SaoRoundButtonState extends State<SaoRoundButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final fill = _hover ? Color.lerp(widget.color, Colors.white, 0.15)! : widget.color;

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          if (widget.onTap != null) SaoSounds.play(SaoSound.hover);
          setState(() => _hover = true);
        },
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: SaoSounds.withClick(widget.onTap),
          child: Container(
            width: widget.size,
            height: widget.size,
            padding: const EdgeInsets.all(3),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFF9E9E9E),
              boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 1))],
            ),
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: const Alignment(-0.3, -0.4),
                    colors: [Color.lerp(fill, Colors.white, 0.25)!, fill],
                  ),
                ),
                child: Icon(widget.icon, color: Colors.white, size: widget.size * 0.43),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
