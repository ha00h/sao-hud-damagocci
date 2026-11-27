import 'dart:convert';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:saohud_desktop/models/hud_action.dart';
import 'package:window_manager/window_manager.dart';

/// 모든 창 → HP 창(메인 엔진). HP 창만 핸들러를 등록한다.
///
/// - `register` {windowId} → [HudSnapshot.toJson]. 이후 그 창에 `snapshot`을 푸시한다.
/// - `open` {kind, x?, y?} : 창을 띄운다 (없으면 만들고, 있으면 다시 보여준다).
/// - `closed` {kind} : 창이 X로 스스로 숨었다.
/// - `perform` {id}, `setSkillEnabled` {id, enabled}, `showAway`, `quit`
const hudHubChannel = WindowMethodChannel('saohud/hub', mode: ChannelMode.unidirectional);

/// HP 창 → 각 창 ([WindowController.invokeMethod]로 호출).
///
/// - `snapshot` [HudSnapshot.toJson]
/// - `present` {cx?, cy?} : 다시 보여준다. 중심 좌표가 있으면 그 자리로 옮긴다.
/// - `conceal` : 숨긴다.
abstract final class HudWindowMethods {
  static const snapshot = 'snapshot';
  static const present = 'present';
  static const conceal = 'conceal';
}

enum HudWindowKind {
  hp,
  menu,
  inventory,
  skills,
  quest,
  report,
  mirror,

  /// 인벤토리 아이템: 카메라 위에 YOLO·관절 오버레이를 보여준다.
  deepEye,
  market,
  logout,

  /// HP 창이 있는 모니터 상단 중앙에 걸려 있는 상태이상을 보여주는 창.
  debuff;

  static HudWindowKind fromName(String? name) =>
      values.firstWhere((k) => k.name == name, orElse: () => hp);

  /// 메뉴 아이콘과 창 헤더 아이콘.
  IconData get icon => switch (this) {
        inventory => Icons.inventory_2,
        skills => Icons.bolt,
        quest => Icons.flag,
        report => Icons.description,
        mirror => Icons.face_retouching_natural,
        deepEye => Icons.visibility,
        market => Icons.storefront,
        logout => Icons.power_settings_new,
        hp || menu || debuff => Icons.circle,
      };
}

/// 다른 창이 표시하는 데 필요한 HP 창 상태.
class HudSnapshot {
  const HudSnapshot({
    this.userId,
    this.level = 1,
    this.events = const [],
    this.disabledSkills = const {},
    this.statuses = const [],
  });

  final String? userId;
  final int level;
  final List<HudEvent> events;
  final Set<HudAction> disabledSkills;

  /// 지금 걸린 상태이상 id (표 순서).
  final List<String> statuses;

  int count(HudAction action) => events.where((e) => e.action == action).length;

  int countAny(Set<HudAction> actions) =>
      events.where((e) => actions.contains(e.action)).length;

  Map<String, Object?> toJson() => {
        'userId': userId,
        'level': level,
        'events': [for (final e in events) e.toJson()],
        'disabledSkills': [for (final a in disabledSkills) a.id],
        'statuses': statuses,
      };

  factory HudSnapshot.fromJson(Map<dynamic, dynamic> json) {
    final events = <HudEvent>[];
    for (final raw in (json['events'] as List? ?? const [])) {
      final event = raw is Map ? HudEvent.fromJson(raw) : null;
      if (event != null) events.add(event);
    }
    return HudSnapshot(
      userId: json['userId'] as String?,
      level: (json['level'] as num?)?.toInt() ?? 1,
      events: events,
      disabledSkills: {
        for (final id in (json['disabledSkills'] as List? ?? const []))
          if (HudAction.fromId(id as String) case final action?) action,
      },
      statuses: [for (final id in (json['statuses'] as List? ?? const [])) id as String],
    );
  }
}

/// `WindowController.arguments`로 전달되는 창 종류와 처음 위치.
/// [origin]은 창의 왼쪽 위, [center]는 창의 중심을 놓을 화면 좌표.
class HudWindowArgs {
  const HudWindowArgs(this.kind, {this.origin, this.center});

  final HudWindowKind kind;
  final Offset? origin;
  final Offset? center;

  String encode() => jsonEncode({'type': kind.name, ...placementToJson(origin: origin, center: center)});

  static HudWindowArgs decode(String raw) {
    if (raw.isEmpty) return const HudWindowArgs(HudWindowKind.hp);
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return HudWindowArgs(
      HudWindowKind.fromName(json['type'] as String?),
      origin: offsetFromJson(json),
      center: offsetFromJson(json, x: 'cx', y: 'cy'),
    );
  }
}

Map<String, double> placementToJson({Offset? origin, Offset? center}) => {
      if (origin != null) 'x': origin.dx,
      if (origin != null) 'y': origin.dy,
      if (center != null) 'cx': center.dx,
      if (center != null) 'cy': center.dy,
    };

Offset? offsetFromJson(Map<dynamic, dynamic>? json, {String x = 'x', String y = 'y'}) {
  final dx = json?[x];
  final dy = json?[y];
  if (dx is! num || dy is! num) return null;
  return Offset(dx.toDouble(), dy.toDouble());
}

/// 투명 HUD 창 공통 MaterialApp.
class HudApp extends StatelessWidget {
  const HudApp({super.key, required this.home});

  final Widget home;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Status HUD',
      debugShowCheckedModeBanner: false,
      color: Colors.transparent,
      theme: ThemeData(colorSchemeSeed: Colors.cyan, useMaterial3: true, brightness: Brightness.dark),
      home: Material(type: MaterialType.transparency, child: home),
    );
  }
}

/// 끌면 창이 움직이는 영역. `DragToMoveArea`와 달리 더블클릭(최대화)을 받지 않아
/// 안쪽 탭이 더블클릭 대기 없이 바로 처리된다.
class HudDragArea extends StatelessWidget {
  const HudDragArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => windowManager.startDragging(),
      child: child,
    );
  }
}

/// [child]를 제약 없이 배치하고, 그 크기에 맞춰 OS 창 크기를 바꾼다.
class WindowAutoSizer extends StatelessWidget {
  const WindowAutoSizer({super.key, required this.child, this.onResized});

  final Widget child;
  final ValueChanged<Size>? onResized;

  // 창 크기 변경이 겹치면 AppKit이 중첩 리사이즈 한도를 넘어 앱이 죽는다.
  // 진행 중이면 마지막 크기만 기억했다가 끝난 뒤 한 번 더 바꾼다.
  static Size? _queued;
  static ValueChanged<Size>? _queuedCallback;
  static bool _resizing = false;

  Future<void> _resize(Size size) async {
    _queued = Size(size.width.ceilToDouble(), size.height.ceilToDouble());
    _queuedCallback = onResized;
    if (_resizing) return;
    _resizing = true;
    try {
      while (_queued != null) {
        final target = _queued!;
        final callback = _queuedCallback;
        _queued = null;
        try {
          await windowManager.setSize(target);
          callback?.call(target);
        } catch (e) {
          debugPrint('Window resize failed: $e');
        }
      }
    } finally {
      _resizing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return UnconstrainedBox(
      alignment: Alignment.topLeft,
      clipBehavior: Clip.hardEdge,
      child: _SizeReporter(onSize: _resize, child: child),
    );
  }
}

class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({required this.onSize, super.child});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSizeReporter(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderSizeReporter renderObject) {
    renderObject.onSize = onSize;
  }
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onSize);

  ValueChanged<Size> onSize;
  Size? _reported;

  @override
  void performLayout() {
    super.performLayout();
    if (size == _reported) return;
    _reported = size;
    final reported = size;
    final callback = onSize;
    SchedulerBinding.instance.addPostFrameCallback((_) => callback(reported));
  }
}
