import 'package:flutter/material.dart';
import 'package:saohud_desktop/sao/sao_textures.dart';
import 'package:saohud_desktop/hud/hud_window.dart';
import 'package:saohud_desktop/services/sound_service.dart';

const saoWindowText = Color(0xFF555555);
const saoWindowSubText = Color(0xFF999999);
const saoWindowLine = Color(0xFFD0D0D0);

/// 게임 창 틀: [아이콘 · 제목 · X] 헤더 + 내용. 헤더를 끌면 창이 움직인다.
class SaoWindowFrame extends StatelessWidget {
  const SaoWindowFrame({
    super.key,
    required this.icon,
    required this.title,
    required this.onClose,
    required this.child,
    this.width,
    this.bodyPadding = const EdgeInsets.all(12),
  });

  final IconData icon;
  final String title;
  final VoidCallback onClose;
  final Widget child;
  final double? width;
  final EdgeInsets bodyPadding;

  @override
  Widget build(BuildContext context) {
    final frame = Container(
        width: width,
        decoration: BoxDecoration(
          color: const Color(0xFFF4F4F4),
          borderRadius: BorderRadius.circular(6),
          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10, offset: Offset(0, 2))],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HudDragArea(
              child: Container(
                height: 40,
                padding: const EdgeInsets.only(left: 10, right: 8),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    left: BorderSide(color: SaoColors.hover, width: 3),
                    bottom: BorderSide(color: saoWindowLine),
                  ),
                ),
                child: Row(
                  children: [
                    SaoIconBadge(icon: icon),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: saoWindowText, fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                    ),
                    SaoCloseButton(onTap: onClose),
                  ],
                ),
              ),
            ),
            Padding(padding: bodyPadding, child: child),
          ],
        ),
      );
    return Padding(
      padding: const EdgeInsets.all(10),
      child: width == null ? IntrinsicWidth(child: frame) : frame,
    );
  }
}

/// 주황 원 안의 흰 아이콘.
class SaoIconBadge extends StatelessWidget {
  const SaoIconBadge({super.key, required this.icon, this.size = 24, this.color = SaoColors.hover});

  final IconData icon;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Icon(icon, size: size * 0.66, color: Colors.white),
    );
  }
}

class SaoCloseButton extends StatefulWidget {
  const SaoCloseButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  State<SaoCloseButton> createState() => _SaoCloseButtonState();
}

class _SaoCloseButtonState extends State<SaoCloseButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '닫기',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: SaoSounds.withClick(widget.onTap),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: _hover ? const Color(0xFFD32F2F) : const Color(0xFFE6E6E6),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.close, size: 15, color: _hover ? Colors.white : saoWindowText),
          ),
        ),
      ),
    );
  }
}
