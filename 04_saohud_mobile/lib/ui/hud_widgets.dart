import 'package:flutter/material.dart';

class HudColors {
  static const background = Color(0xFF0A0F1A);
  static const surface = Color(0xFF11192B);
  static const surfaceHighlight = Color(0xFF17233B);
  static const border = Color(0xFF233857);
  static const cyan = Color(0xFF38BDF8);
  static const emerald = Color(0xFF22C55E);
  static const amber = Color(0xFFF59E0B);
  static const rose = Color(0xFFF43F5E);
  static const violet = Color(0xFFA78BFA);
  static const textPrimary = Color(0xFFF1F5F9);
  static const textSecondary = Color(0xFF94A3B8);
}

class HudPanel extends StatelessWidget {
  const HudPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.accentColor = HudColors.cyan,
    this.glow = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color accentColor;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: HudColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: glow ? accentColor.withValues(alpha: 0.5) : HudColors.border,
          width: glow ? 1.2 : 1,
        ),
        boxShadow: glow
            ? [
                BoxShadow(
                  color: accentColor.withValues(alpha: 0.12),
                  blurRadius: 18,
                  spreadRadius: 0,
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}

class HudSectionHeader extends StatelessWidget {
  const HudSectionHeader({
    super.key,
    required this.title,
    required this.icon,
    this.accentColor = HudColors.cyan,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final Color accentColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 15,
          decoration: BoxDecoration(
            color: accentColor,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Icon(icon, size: 17, color: accentColor),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: HudColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}
