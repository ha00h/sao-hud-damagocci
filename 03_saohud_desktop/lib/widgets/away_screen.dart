import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:saohud_desktop/models/hud_action.dart';
import 'package:saohud_desktop/sao/sao_textures.dart';
import 'package:saohud_desktop/services/sound_service.dart';
import 'package:saohud_desktop/widgets/sao_window_frame.dart';

class _AwayOption {
  const _AwayOption(this.action, this.label);

  final HudAction action;
  final String label;
}

const _options = [
  _AwayOption(HudAction.awayRestroom, '화장실'),
  _AwayOption(HudAction.awayRefill, '물/간식 보충'),
  _AwayOption(HudAction.awayMeal, '식사'),
  _AwayOption(HudAction.awayMeeting, '회의/수다'),
];

/// 화면 전체를 덮고 SAO 패널 스타일 2x2 부재 사유를 고르는 화면.
class AwayScreen extends StatelessWidget {
  const AwayScreen({super.key, required this.onSelect, this.onDismiss});

  final ValueChanged<HudAction> onSelect;

  /// Esc로 선택 없이 닫기.
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        if (onDismiss != null) const SingleActivator(LogicalKeyboardKey.escape): onDismiss!,
      },
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          color: Colors.black.withValues(alpha: 0.55),
          child: LayoutBuilder(
            builder: (context, constraints) {
              const gap = 14.0;
              final side = math.min(
                (constraints.maxWidth * 0.62 - gap) / 2,
                (constraints.maxHeight * 0.55 - gap) / 2,
              ).clamp(108.0, 168.0);

              Widget tile(_AwayOption option) =>
                  _AwayButton(option: option, size: side, onTap: () => onSelect(option.action));

              return Center(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF4F4F4),
                    borderRadius: BorderRadius.circular(6),
                    boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 14, offset: Offset(0, 3))],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: side * 2 + gap,
                        padding: const EdgeInsets.only(left: 10, right: 4, bottom: 10),
                        decoration: const BoxDecoration(
                          border: Border(
                            left: BorderSide(color: SaoColors.hover, width: 3),
                            bottom: BorderSide(color: saoWindowLine),
                          ),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.directions_run, size: 18, color: saoWindowText),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '어디에 다녀오셨나요?',
                                style: TextStyle(
                                  color: saoWindowText,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        tile(_options[0]),
                        const SizedBox(width: gap),
                        tile(_options[1]),
                      ]),
                      const SizedBox(height: gap),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        tile(_options[2]),
                        const SizedBox(width: gap),
                        tile(_options[3]),
                      ]),
                      if (onDismiss != null) ...[
                        const SizedBox(height: 12),
                        const Text(
                          'Esc · 사유 없이 닫기',
                          style: TextStyle(color: saoWindowSubText, fontSize: 11),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AwayButton extends StatefulWidget {
  const _AwayButton({required this.option, required this.size, required this.onTap});

  final _AwayOption option;
  final double size;
  final VoidCallback onTap;

  @override
  State<_AwayButton> createState() => _AwayButtonState();
}

class _AwayButtonState extends State<_AwayButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final iconSize = widget.size * 0.34;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: SaoSounds.withClick(widget.onTap),
        child: AnimatedScale(
          scale: _hover ? 1.03 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: _hover ? SaoColors.hover : saoWindowLine,
                width: _hover ? 2 : 1,
              ),
              boxShadow: [
                if (_hover)
                  BoxShadow(
                    color: SaoColors.hover.withValues(alpha: 0.35),
                    blurRadius: 12,
                  ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  widget.option.action.badgeIcon,
                  size: iconSize,
                  color: _hover ? SaoColors.hover : saoWindowText,
                ),
                SizedBox(height: widget.size * 0.08),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    widget.option.label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _hover ? SaoColors.hover : saoWindowText,
                      fontSize: math.max(12, widget.size * 0.11),
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
