import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/hud/hud_window.dart';
import 'package:saohud_desktop/sao/sao_textures.dart';
import 'package:saohud_desktop/services/sound_service.dart';
import 'package:saohud_desktop/widgets/sao_menu.dart';
import 'package:window_manager/window_manager.dart';

/// 창 2: 흰 점에서 펼쳐지는 1차 메뉴. 항목은 각각 별도 창을 연다.
class MenuWindowScreen extends ConsumerStatefulWidget {
  const MenuWindowScreen({super.key, required this.origin});

  final Offset origin;

  @override
  ConsumerState<MenuWindowScreen> createState() => _MenuWindowScreenState();
}

class _MenuWindowScreenState extends ConsumerState<MenuWindowScreen> {
  static const _padding = 4.0;

  /// 새 창 프레임의 바깥 여백(그림자)과 헤더 중심 높이. [SaoWindowFrame]과 맞춘다.
  static const _frameInset = 10.0;
  static const _frameHeaderCenter = _frameInset + 20;

  bool _shown = false;
  bool _muted = false;

  @override
  void initState() {
    super.initState();
    SaoSounds.isMuted().then((muted) {
      if (mounted) setState(() => _muted = muted);
    });
  }

  void _toggleMuted() {
    setState(() => _muted = !_muted);
    SaoSounds.setMuted(_muted);
  }

  Future<void> _onResized(Size size) async {
    if (_shown || size.height <= 1) return;
    _shown = true;
    await windowManager.setPosition(widget.origin);
    final controller = await WindowController.fromCurrentEngine();
    await controller.show();
  }

  Future<void> _resizeForExpand(Size menuSize) {
    return windowManager.setSize(Size(menuSize.width + _padding * 2, menuSize.height + _padding * 2));
  }

  Future<void> _open(HudWindowKind kind, int index) async {
    final bounds = await windowManager.getBounds();
    final anchor = Offset(
      bounds.right - _frameInset + 6,
      bounds.top + _padding + SaoMenu.iconCenterY(index) - _frameHeaderCenter,
    );
    await hudHubChannel.invokeMethod('open', {'kind': kind.name, 'x': anchor.dx, 'y': anchor.dy});
  }

  // void _showAway() {
  //   hudHubChannel.invokeMethod('showAway');
  // }

  List<SaoMenuEntry> get _entries => [
        SaoMenuEntry(icon: HudWindowKind.inventory.icon, label: '인벤토리', onTap: () => _open(HudWindowKind.inventory, 0)),
        SaoMenuEntry(icon: HudWindowKind.skills.icon, label: '스킬', onTap: () => _open(HudWindowKind.skills, 1)),
        SaoMenuEntry(icon: HudWindowKind.quest.icon, label: '퀘스트', onTap: () => _open(HudWindowKind.quest, 2)),
        SaoMenuEntry(icon: HudWindowKind.report.icon, label: '리포트', onTap: () => _open(HudWindowKind.report, 3)),
        // SaoMenuEntry(icon: Icons.directions_run, label: '부재', onTap: _showAway),
        SaoMenuEntry(
          icon: _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          label: _muted ? '효과음 켜기' : '효과음 끄기',
          onTap: _toggleMuted,
        ),
        SaoMenuEntry(icon: HudWindowKind.market.icon, label: '마켓', onTap: () => _open(HudWindowKind.market, 5)),
        SaoMenuEntry(
          icon: HudWindowKind.logout.icon,
          label: '로그아웃',
          onTap: () => hudHubChannel.invokeMethod('open', {'kind': HudWindowKind.logout.name}),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final texturesReady = ref.watch(saoTexturesProvider).hasValue;

    return WindowAutoSizer(
      onResized: _onResized,
      child: texturesReady
          ? Padding(
              padding: const EdgeInsets.all(_padding),
              child: SaoMenu(
                entries: _entries,
                dotWrapper: (dot) => HudDragArea(child: dot),
                onWillExpand: _resizeForExpand,
              ),
            )
          : const SizedBox(width: 1, height: 1),
    );
  }
}
