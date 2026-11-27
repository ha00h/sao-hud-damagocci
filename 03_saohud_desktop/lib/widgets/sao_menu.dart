import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/sao/sao_textures.dart';
import 'package:saohud_desktop/services/sound_service.dart';

class SaoMenuEntry {
  const SaoMenuEntry({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// 흰 점 → 원형 아이콘 세로 열로 펼쳐지는 1차 메뉴.
class SaoMenu extends ConsumerStatefulWidget {
  const SaoMenu({super.key, required this.entries, this.dotWrapper, this.onWillExpand});

  static const iconSize = 20.0 * kSaoUiScale;
  static const iconGap = 4.0 * kSaoUiScale;
  static const dotCell = 18.0 * kSaoUiScale;

  /// 펼친 메뉴의 크기. 창을 미리 키우는 데 쓴다.
  static Size expandedSize(int count) => Size(iconSize, dotCell + count * (iconGap + iconSize));

  /// [index]번째 아이콘 중심의 y (메뉴 위쪽 기준).
  static double iconCenterY(int index) => dotCell + iconGap + index * (iconGap + iconSize) + iconSize / 2;

  final List<SaoMenuEntry> entries;

  /// 흰 점을 감쌀 위젯 (예: 창 드래그 영역).
  final Widget Function(Widget dot)? dotWrapper;

  /// 펼치기 직전에 펼친 크기로 호출된다. 완료를 기다린 뒤 펼친다.
  final Future<void> Function(Size expandedSize)? onWillExpand;

  @override
  ConsumerState<SaoMenu> createState() => _SaoMenuState();
}

class _SaoMenuState extends ConsumerState<SaoMenu> with SingleTickerProviderStateMixin {
  bool _expanded = false;
  bool _busy = false;

  /// 0 = 모두 흰 점 뒤에 숨음, 1 = 모두 펼쳐짐. 아이콘마다 조금씩 늦게 움직인다.
  late final _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 200 + widget.entries.length * 45),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _toggleExpanded() async {
    if (_busy) return;
    _busy = true;
    try {
      if (!_expanded) {
        await widget.onWillExpand?.call(SaoMenu.expandedSize(widget.entries.length));
        if (!mounted) return;
        setState(() => _expanded = true);
        await _controller.forward(from: 0);
      } else {
        await _controller.reverse();
        if (mounted) setState(() => _expanded = false);
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final textures = ref.watch(saoTexturesProvider).valueOrNull;
    if (textures == null) return const SizedBox.shrink();

    final dot = _SaoDot(expanded: _expanded, onTap: _toggleExpanded);
    final dotCell = SizedBox(
      width: SaoMenu.iconSize,
      height: SaoMenu.dotCell,
      child: Center(child: widget.dotWrapper?.call(dot) ?? dot),
    );

    if (!_expanded) return dotCell;

    final count = widget.entries.length;
    // 아이콘이 흰 점 뒤에서 내려오도록 점을 맨 위에 겹쳐 그린다.
    return ClipRect(
      child: Stack(
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: SaoMenu.iconSize, height: SaoMenu.dotCell),
              for (var i = 0; i < count; i++)
                Padding(
                  padding: const EdgeInsets.only(top: SaoMenu.iconGap),
                  child: _DropIn(
                    animation: _itemAnimation(i, count),
                    distance: SaoMenu.iconCenterY(i) - SaoMenu.dotCell / 2,
                    child: _SaoIconButton(
                      textures: textures,
                      icon: widget.entries[i].icon,
                      label: widget.entries[i].label,
                      onTap: widget.entries[i].onTap,
                    ),
                  ),
                ),
            ],
          ),
          Positioned(top: 0, left: 0, child: dotCell),
        ],
      ),
    );
  }

  /// 펼칠 때는 위 아이콘부터, 접을 때는 (역재생이라) 아래 아이콘부터 움직인다.
  Animation<double> _itemAnimation(int index, int count) {
    const span = 0.55;
    final start = count <= 1 ? 0.0 : (1 - span) * index / (count - 1);
    return CurvedAnimation(
      parent: _controller,
      curve: Interval(start, start + span, curve: Curves.easeOutCubic),
      reverseCurve: Interval(start, start + span, curve: Curves.easeInCubic),
    );
  }
}

class _SaoDot extends StatefulWidget {
  const _SaoDot({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  State<_SaoDot> createState() => _SaoDotState();
}

class _SaoDotState extends State<_SaoDot> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final size = _hover || widget.expanded ? 22.0 : 18.0;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: SaoSounds.withClick(widget.onTap),
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(color: Colors.white.withValues(alpha: 0.6), blurRadius: 6),
                  BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 2),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// [animation]이 0이면 [distance]만큼 위(흰 점 자리)에 숨어 있고, 1이면 제자리.
class _DropIn extends StatelessWidget {
  const _DropIn({required this.animation, required this.distance, required this.child});

  final Animation<double> animation;
  final double distance;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value;
        return Opacity(
          opacity: Curves.easeOut.transform(t.clamp(0.0, 1.0)),
          child: Transform.translate(
            offset: Offset(0, -(1 - t) * distance),
            child: IgnorePointer(ignoring: t < 1, child: child),
          ),
        );
      },
    );
  }
}

class _SaoIconButton extends StatefulWidget {
  const _SaoIconButton({
    required this.textures,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final SaoTextures textures;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_SaoIconButton> createState() => _SaoIconButtonState();
}

class _SaoIconButtonState extends State<_SaoIconButton> {
  /// SAO 아이콘 텍스처의 반투명 검은 원에 기본 틴트를 곱한 색.
  static const _discColor = Color(0xD91B1B1B);
  static const _hoverDiscColor = Color(0xFFF08A1C);

  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    const s = kSaoUiScale;
    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          SaoSounds.play(SaoSound.hover);
          setState(() => _hover = true);
        },
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: SaoSounds.withClick(widget.onTap),
          child: SizedBox(
            width: 20 * s,
            height: 20 * s,
            child: Stack(
              children: [
                SaoSprite(
                  image: widget.textures.gui,
                  src: const Rect.fromLTWH(0, 25, 20, 20),
                  size: const Size(20 * s, 20 * s),
                  tint: _hover ? SaoColors.hover : SaoColors.defaultColor,
                ),
                Positioned(
                  left: 1.5 * s,
                  top: 1.5 * s,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 100),
                    width: 17 * s,
                    height: 17 * s,
                    decoration: BoxDecoration(
                      color: _hover ? _hoverDiscColor : _discColor,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(widget.icon, size: 12 * s, color: Colors.white),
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
