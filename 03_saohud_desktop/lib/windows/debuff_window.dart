import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:saohud_desktop/config/status_effects.dart';
import 'package:saohud_desktop/hud/hud_window.dart';
import 'package:saohud_desktop/widgets/status_effects.dart';
import 'package:window_manager/window_manager.dart';

/// 모니터 상단 중앙에 걸려 있는 상태이상 아이콘을 보여주는 창. 마우스를 올리면 설명이 아래에 나온다.
///
/// [HudWindowArgs.origin]과 `present`의 {x, y}는 창 위쪽 가운데를 놓을 화면 좌표다.
class DebuffWindowScreen extends StatefulWidget {
  const DebuffWindowScreen({super.key, required this.args});

  final HudWindowArgs args;

  @override
  State<DebuffWindowScreen> createState() => _DebuffWindowScreenState();
}

class _DebuffWindowScreenState extends State<DebuffWindowScreen> {
  WindowController? _controller;
  late Offset _anchor = widget.args.origin ?? Offset.zero;
  Size _size = Size.zero;
  bool _wanted = true;
  bool _shown = false;
  List<StatusRule> _statuses = const [];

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
      if (json != null) _apply(HudSnapshot.fromJson(json));
    } catch (e) {
      debugPrint('Register failed: $e');
    }
  }

  void _apply(HudSnapshot snapshot) {
    if (!mounted) return;
    setState(() {
      _statuses = [
        for (final id in snapshot.statuses)
          if (statusRules.where((r) => r.id == id).firstOrNull case final rule?) rule,
      ];
    });
  }

  Future<dynamic> _handle(MethodCall call) async {
    switch (call.method) {
      case HudWindowMethods.snapshot:
        _apply(HudSnapshot.fromJson(call.arguments as Map));
        return null;
      case HudWindowMethods.present:
        _anchor = offsetFromJson(call.arguments as Map?) ?? _anchor;
        _wanted = true;
        await _place();
        await _controller?.show();
        _shown = true;
        return null;
      case HudWindowMethods.conceal:
        _wanted = false;
        _shown = false;
        await _controller?.hide();
        return null;
    }
    throw MissingPluginException('Unknown window method ${call.method}');
  }

  Future<void> _place() => windowManager.setPosition(_anchor - Offset(_size.width / 2, 0));

  Future<void> _onResized(Size size) async {
    _size = size;
    if (size.height <= 1) return;
    await _place();
    if (_wanted && !_shown) {
      _shown = true;
      await _controller?.show();
    }
  }

  @override
  Widget build(BuildContext context) {
    return WindowAutoSizer(
      onResized: _onResized,
      child: _statuses.isEmpty ? const SizedBox(width: 1, height: 1) : StatusStrip(statuses: _statuses),
    );
  }
}
