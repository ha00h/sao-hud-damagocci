import 'package:flutter/material.dart';

/// saohud_desktop의 SAO 다이얼로그 원형 확인(초록)/취소(빨강) 버튼.
class SaoRoundButton extends StatefulWidget {
  const SaoRoundButton({
    super.key,
    required this.color,
    required this.icon,
    required this.tooltip,
    this.onTap,
    this.loading = false,
    this.size = 48,
  });

  const SaoRoundButton.confirm({
    super.key,
    required this.tooltip,
    this.onTap,
    this.loading = false,
    this.size = 48,
  })  : color = const Color(0xFF2E9E3E),
        icon = Icons.check_rounded;

  const SaoRoundButton.cancel({
    super.key,
    required this.tooltip,
    this.onTap,
    this.size = 48,
  })  : color = const Color(0xFFD32F2F),
        icon = Icons.close_rounded,
        loading = false;

  final Color color;
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool loading;
  final double size;

  @override
  State<SaoRoundButton> createState() => _SaoRoundButtonState();
}

class _SaoRoundButtonState extends State<SaoRoundButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null && !widget.loading;
    final fill = _pressed
        ? Color.lerp(widget.color, Colors.white, 0.18)!
        : widget.color;

    return Tooltip(
      message: widget.tooltip,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: enabled ? widget.onTap : null,
        child: Opacity(
          opacity: enabled || widget.loading ? 1.0 : 0.45,
          child: Container(
            width: widget.size,
            height: widget.size,
            padding: const EdgeInsets.all(3),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFF9E9E9E),
              boxShadow: [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(2.5),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
              ),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: const Alignment(-0.3, -0.4),
                    colors: [Color.lerp(fill, Colors.white, 0.25)!, fill],
                  ),
                ),
                child: widget.loading
                    ? Padding(
                        padding: EdgeInsets.all(widget.size * 0.24),
                        child: const CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        widget.icon,
                        color: Colors.white,
                        size: widget.size * 0.46,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
