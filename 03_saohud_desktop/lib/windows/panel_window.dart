import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/hud/hud_window.dart';
import 'package:saohud_desktop/widgets/hud_panels.dart';
import 'package:saohud_desktop/widgets/deep_eye_preview.dart';
import 'package:saohud_desktop/widgets/mirror_preview.dart';
import 'package:saohud_desktop/widgets/sao_window_frame.dart';
import 'package:window_manager/window_manager.dart';

/// HP 창에서 받아온 상태 사본.
final panelSnapshotProvider = StateProvider<HudSnapshot>((ref) => const HudSnapshot());

/// 메뉴에서 연 별도 창 (인벤토리·스킬·퀘스트·리포트·손거울·심층안·종료).
/// X를 누르면 없애지 않고 숨기며, 다시 열면 그 자리에 다시 보인다.
class PanelWindowScreen extends ConsumerStatefulWidget {
  const PanelWindowScreen({super.key, required this.args});

  final HudWindowArgs args;

  @override
  ConsumerState<PanelWindowScreen> createState() => _PanelWindowScreenState();
}

class _PanelWindowScreenState extends ConsumerState<PanelWindowScreen> {
  WindowController? _controller;
  bool _shown = false;
  bool _visible = true;

  HudWindowKind get _kind => widget.args.kind;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    final controller = await WindowController.fromCurrentEngine();
    _controller = controller;
    await controller.setWindowMethodHandler(_handle);
    try {
      final json = await hudHubChannel.invokeMethod<Map<dynamic, dynamic>>(
        'register',
        {'windowId': controller.windowId},
      );
      if (json != null && mounted) {
        ref.read(panelSnapshotProvider.notifier).state = HudSnapshot.fromJson(json);
      }
    } catch (e) {
      debugPrint('Register failed: $e');
    }
  }

  Future<dynamic> _handle(MethodCall call) async {
    switch (call.method) {
      case HudWindowMethods.snapshot:
        ref.read(panelSnapshotProvider.notifier).state = HudSnapshot.fromJson(call.arguments as Map);
        return null;
      case HudWindowMethods.present:
        setState(() => _visible = true);
        final center = offsetFromJson(call.arguments as Map?, x: 'cx', y: 'cy');
        if (center != null) await _centerAt(center);
        await _controller?.show();
        await windowManager.focus();
        return null;
      case HudWindowMethods.conceal:
        await _hide();
        return null;
    }
    throw MissingPluginException('Unknown window method ${call.method}');
  }

  Future<void> _onResized(Size size) async {
    if (_shown || size.height <= 1) return;
    _shown = true;
    final origin = widget.args.origin;
    final center = widget.args.center;
    if (origin != null) {
      await windowManager.setPosition(origin);
    } else if (center != null) {
      await _centerAt(center);
    } else {
      await windowManager.center();
    }
    await _controller?.show();
    await windowManager.focus();
  }

  Future<void> _centerAt(Offset center) async {
    final size = (await windowManager.getBounds()).size;
    await windowManager.setPosition(center - Offset(size.width / 2, size.height / 2));
  }

  Future<void> _hide() async {
    if (mounted) setState(() => _visible = false);
    await _controller?.hide();
  }

  Future<void> _close() async {
    await _hide();
    await hudHubChannel.invokeMethod('closed', {'kind': _kind.name});
  }

  Future<void> _openItem(HudWindowKind kind) async {
    final bounds = await windowManager.getBounds();
    await hudHubChannel.invokeMethod('open', {
      'kind': kind.name,
      'x': bounds.right - 14,
      'y': bounds.top,
    });
  }

  ({String title, double? width}) get _chrome => switch (_kind) {
        HudWindowKind.inventory => (title: '인벤토리', width: null),
        HudWindowKind.skills => (title: '스킬', width: 320),
        HudWindowKind.quest => (title: '퀘스트', width: 340),
        HudWindowKind.report => (title: '리포트', width: 420),
        HudWindowKind.mirror => (title: '손거울', width: 380),
        HudWindowKind.deepEye => (title: '심층안', width: 420),
        HudWindowKind.market => (title: '마켓', width: 280),
        HudWindowKind.logout => (title: '종료', width: 260),
        HudWindowKind.hp || HudWindowKind.menu || HudWindowKind.debuff => (title: '', width: 200),
      };

  Widget _cameraBody(Widget preview) => _visible
      ? preview
      : const AspectRatio(aspectRatio: 4 / 3, child: SizedBox.expand());

  Widget _body(HudSnapshot snapshot) => switch (_kind) {
        HudWindowKind.inventory => InventoryPanel(snapshot: snapshot, onOpenItem: _openItem),
        HudWindowKind.skills => SkillsPanel(
            snapshot: snapshot,
            onToggle: (action, enabled) => hudHubChannel.invokeMethod(
              'setSkillEnabled',
              {'id': action.id, 'enabled': enabled},
            ),
          ),
        HudWindowKind.quest => QuestPanel(snapshot: snapshot),
        HudWindowKind.report => ReportPanel(snapshot: snapshot),
        HudWindowKind.mirror => _cameraBody(const MirrorPreview()),
        HudWindowKind.deepEye => _cameraBody(const DeepEyePreview()),
        HudWindowKind.market => const MarketPanel(),
        HudWindowKind.logout => LogoutPanel(
            onConfirm: () => hudHubChannel.invokeMethod('quit'),
            onCancel: _close,
          ),
        HudWindowKind.hp || HudWindowKind.menu || HudWindowKind.debuff => const SizedBox.shrink(),
      };

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(panelSnapshotProvider);
    final chrome = _chrome;
    return WindowAutoSizer(
      onResized: _onResized,
      child: SaoWindowFrame(
        icon: _kind.icon,
        title: chrome.title,
        width: chrome.width,
        onClose: _close,
        child: _body(snapshot),
      ),
    );
  }
}