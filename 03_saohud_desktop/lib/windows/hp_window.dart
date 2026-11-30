import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/config/market_items.dart';
import 'package:saohud_desktop/config/status_effects.dart';
import 'package:saohud_desktop/hud/hud_screens.dart';
import 'package:saohud_desktop/hud/hud_window.dart';
import 'package:saohud_desktop/models/hud_action.dart';
import 'package:saohud_desktop/providers/auth_providers.dart';
import 'package:saohud_desktop/providers/away_pending_provider.dart';
import 'package:saohud_desktop/providers/hud_providers.dart';
import 'package:saohud_desktop/providers/record_provider.dart';
import 'package:saohud_desktop/providers/record_sync_provider.dart';
import 'package:saohud_desktop/providers/status_provider.dart';
import 'package:saohud_desktop/providers/usage_provider.dart';
import 'package:saohud_desktop/sao/sao_textures.dart';
import 'package:saohud_desktop/services/auth_service.dart';
import 'package:saohud_desktop/services/backend_launcher.dart';
import 'package:saohud_desktop/services/firebase_bootstrap.dart';
import 'package:saohud_desktop/services/socket_service.dart';
import 'package:saohud_desktop/services/sound_service.dart';
import 'package:saohud_desktop/services/user_profile_service.dart';
import 'package:saohud_desktop/widgets/away_pending_prompt.dart';
import 'package:saohud_desktop/widgets/away_screen.dart';
import 'package:saohud_desktop/widgets/debug_control_panel.dart';
import 'package:saohud_desktop/widgets/hud_panels.dart';
import 'package:saohud_desktop/widgets/link_start.dart';
import 'package:saohud_desktop/widgets/login_card.dart';
import 'package:saohud_desktop/widgets/sao_hp_bar.dart';
import 'package:window_manager/window_manager.dart';

/// 창이 지금 무엇을 보여주는지. 창 크기가 바뀐 뒤 위치 처리를 이걸로 결정한다.
enum _Phase { login, linkStart, loading, hud, awayPending, away }

/// 창 1: 로그인 → HP 바 (부재 시 전체 화면). 소켓·스탯·기록의 원본 상태를 가진다.
class HpWindowScreen extends ConsumerStatefulWidget {
  const HpWindowScreen({super.key});

  @override
  ConsumerState<HpWindowScreen> createState() => _HpWindowScreenState();
}

class _HpWindowScreenState extends ConsumerState<HpWindowScreen> {
  static const _hudInset = Offset(20, 40);
  static const _menuGap = 8.0;

  bool _showDebug = false;
  bool _menuCreated = false;
  WindowController? _menuWindow;
  bool _away = false;

  /// 메뉴에서 연 별도 창. 한 번 만들면 숨겼다 다시 보여주며 재사용한다.
  final Map<HudWindowKind, Future<WindowController>> _panels = {};

  /// 지금 보이는 별도 창 (부재 화면 뒤 복원용).
  final Set<HudWindowKind> _openPanels = {};

  /// 상태 사본을 받는 창 id.
  final Set<String> _subscribers = {};
  HudSnapshot _snapshot = const HudSnapshot();
  String? _pushedJson;

  /// 링크 스타트·부재 화면을 띄울 모니터 영역 (HP 창이 놓인 모니터).
  Rect _screenFrame = Rect.zero;

  /// 백엔드 없이도 로그인을 통과시킨다 (앉아 있는 것으로 간주). 개발·테스트용.
  static const _allowOfflineLogin = bool.fromEnvironment('ALLOW_OFFLINE_LOGIN');

  /// 링크 스타트 중인 아이디.
  String? _linkingId;

  /// 링크 스타트 뒤 흰 화면이 걷히며 HP 바가 드러나는 중.
  bool _revealing = false;
  final _revealBarKey = GlobalKey();
  String _lastId = '';
  String? _loginError;

  /// 이번 실행에서 HP HUD가 준비된 시각. 복원된 옛 away·리빌 전 soft away를 무시한다.
  DateTime? _hudReadyAt;

  /// HP 바를 놓을 위치. null이면 이미 그 위치에 있다.
  Offset? _pendingHudPosition = _hudInset;

  /// 상태이상 창 위쪽이 모니터 위쪽(메뉴 막대 포함)에서 떨어지는 거리.
  static const _debuffTop = 34.0;

  Future<WindowController>? _debuffWindow;
  bool _debuffShown = false;

  /// 섭취 횟수 임계값에 도달했을 때 띄울 주문 제안.
  MarketItem? _orderOffer;

  @override
  void initState() {
    super.initState();
    ref.read(backendLauncherProvider).start();
    ref.read(socketProvider).connect();
    hudHubChannel.setMethodCallHandler(_handleHub);
  }

  @override
  void dispose() {
    hudHubChannel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<dynamic> _handleHub(MethodCall call) async {
    final args = call.arguments as Map?;
    switch (call.method) {
      case 'register':
        _subscribers.add(args!['windowId'] as String);
        return _snapshot.toJson();
      case 'open':
        await _openPanel(HudWindowKind.fromName(args!['kind'] as String?), offsetFromJson(args));
        return null;
      case 'closed':
        final closed = HudWindowKind.fromName(args!['kind'] as String?);
        // 심층안은 항상 유지: 닫아도 바로 다시 연다.
        if (closed == HudWindowKind.deepEye) {
          if (!_away && ref.read(sessionProvider) != null) {
            unawaited(_openPanel(HudWindowKind.deepEye, null));
          }
          return null;
        }
        _openPanels.remove(closed);
        return null;
      case 'perform':
        ref.read(hudControllerProvider).perform(args!['id'] as String);
        return null;
      case 'setSkillEnabled':
        final action = HudAction.fromId(args!['id'] as String);
        if (action != null) ref.read(hudControllerProvider).setSkillEnabled(action, args['enabled'] == true);
        return null;
      case 'showAway':
        await _showAway();
        return null;
      case 'quit':
        _quit();
        return null;
    }
    throw MissingPluginException('Unknown hub method ${call.method}');
  }

  /// 별도 창을 연다. 처음이면 [origin]에 만들고, 이미 있으면 그 자리에 다시 보여준다.
  /// [origin]이 null이면 HP 창이 있는 모니터의 가운데에 (다시 열 때도) 놓는다.
  Future<void> _openPanel(HudWindowKind kind, Offset? origin) async {
    if (_away) return;
    _openPanels.add(kind);
    final center = origin == null ? (await HudScreens.currentScreenFrame()).center : null;
    final existing = _panels[kind];
    if (existing != null) {
      final controller = await existing;
      await controller.invokeMethod(HudWindowMethods.present, placementToJson(center: center));
      return;
    }
    _panels[kind] = WindowController.create(
      WindowConfiguration(
        arguments: HudWindowArgs(kind, origin: origin, center: center).encode(),
        hiddenAtLaunch: true,
      ),
    );
  }

  Future<void> _setPanelsVisible(bool visible) async {
    for (final kind in _openPanels) {
      final controller = await _panels[kind];
      await controller
          ?.invokeMethod(visible ? HudWindowMethods.present : HudWindowMethods.conceal)
          .catchError((Object e) => debugPrint('Panel $kind visibility failed: $e'));
    }
  }

  void _syncSnapshot(HudSnapshot snapshot) {
    _snapshot = snapshot;
    final json = snapshot.toJson();
    final encoded = jsonEncode(json);
    if (encoded == _pushedJson) return;
    _pushedJson = encoded;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final id in _subscribers) {
        WindowController.fromWindowId(id)
            .invokeMethod(HudWindowMethods.snapshot, json)
            .catchError((Object e) => debugPrint('Snapshot push to $id failed: $e'));
      }
    });
  }

  /// 종료할 때 업로드를 기다리는 최대 시간. 넘기면 남은 기록은 다음 로그인 때 올린다.
  static const _quitSyncTimeout = Duration(seconds: 3);

  Future<void> _quit() async {
    final userId = ref.read(sessionProvider);
    await ref.read(hudRecorderProvider).endSession();
    if (userId != null) {
      final sync = ref.read(recordSyncProvider)..stop();
      await sync.sync().timeout(_quitSyncTimeout, onTimeout: () {});
    }
    await AuthService.signOut();
    ref.read(socketProvider).disconnect();
    await ref.read(backendLauncherProvider).stop();
    exit(0);
  }

  /// 로그인 버튼: Firebase Auth 후 링크 스타트.
  Future<void> _startLink(LoginCredentials creds) async {
    setState(() {
      _lastId = creds.username;
      _loginError = null;
    });
    try {
      if (FirebaseBootstrap.isReady) {
        final session = await AuthService.signInOrRegister(
          username: creds.username,
          password: creds.password,
        );
        if (session != null) {
          ref.read(firebaseUidProvider.notifier).state = session.uid;
          // 프로필/마이그레이션 실패해도 Auth 로그인은 통과시킨다.
          try {
            await UserProfileService.ensureProfileAndMigrate(session);
          } catch (e) {
            debugPrint('Profile/migrate after auth: $e');
          }
        } else {
          ref.read(firebaseUidProvider.notifier).state = null;
        }
      } else {
        ref.read(firebaseUidProvider.notifier).state = null;
      }
    } on AuthServiceException catch (e) {
      if (mounted) setState(() => _loginError = e.message);
      return;
    } catch (e) {
      debugPrint('Login failed: $e');
      if (mounted) setState(() => _loginError = '로그인에 실패했습니다.');
      return;
    }

    _screenFrame = await HudScreens.currentScreenFrame();
    if (!mounted) return;
    setState(() {
      _linkingId = creds.username.trim();
      _loginError = null;
    });
  }

  void _finishLink(bool connected) {
    final id = _linkingId;
    if (id == null) return;
    if (connected) unawaited(_login(id));
    setState(() {
      _linkingId = null;
      _revealing = connected;
      if (!connected) _loginError = '서버 연결에 실패했습니다.';
    });
  }

  /// 흰 화면이 걷히면 창을 HP 바 크기·위치로 한 번에 줄인다 (흰 화면 아래 그렸던 자리 그대로).
  Future<void> _endReveal() async {
    final box = _revealBarKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      _pendingHudPosition = null;
      final size = Size(box.size.width.ceilToDouble(), box.size.height.ceilToDouble());
      await windowManager.setBounds(_screenFrame.topLeft + _hudInset & size);
    }
    _hudReadyAt = DateTime.now();
    _revealing = false;
    await windowManager.show();
    await windowManager.focus();
    // 리빌 중에 쌓인 soft away가 있으면 HUD가 뜬 뒤에 확인 UI를 연다.
    if (ref.read(awayPendingProvider) != null) {
      await _showAwayPending();
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _login(String id) async {
    // 로그인 전에 쌓인 soft away는 HUD가 뜨자마자 덮어쓰지 않도록 버린다.
    ref.read(awayPendingProvider.notifier).state = null;
    ref.read(sessionProvider.notifier).state = id;
    final uid = ref.read(firebaseUidProvider);
    final connected = ref.read(socketProvider).isConnected;
    // ALLOW_OFFLINE_LOGIN으로 연결 없이 들어온 경우: 앉아 있는 것으로 보고 시간 경과 스탯 감소를 시작한다.
    if (!connected) {
      ref.read(hudControllerProvider).setSitting(true);
    }
    final level = await ref.read(usageDaysProvider(id).future).catchError((Object _) => 1);
    await ref.read(hudRecorderProvider).startSession(id, level: level, backendConnected: connected);
    ref.read(recordSyncProvider).start(localUserId: id, remoteUserId: uid ?? id);
  }

  Future<void> _prepareFullscreenOverlay() async {
    _pendingHudPosition = await windowManager.getPosition();
    _screenFrame = await HudScreens.currentScreenFrame();
    await _menuWindow?.hide();
    await _setPanelsVisible(false);
    await HudScreens.showDimmers();
  }

  Future<void> _showAwayPending() async {
    if (_away || ref.read(sessionProvider) == null) return;
    // 링크 스타트·리빌 중이거나 HUD가 아직 안 뜬 상태에서 soft away가 오면 창이 사라진 것처럼 보인다.
    if (_revealing || _linkingId != null || _hudReadyAt == null) return;
    await _prepareFullscreenOverlay();
    if (mounted) setState(() {});
  }

  void _dismissAwayPendingUi() {
    if (ref.read(awayPendingProvider) == null && !_away) {
      HudScreens.hideDimmers();
      _menuWindow?.show();
      _setPanelsVisible(true);
    }
  }

  Future<void> _showAway() async {
    if (_away || ref.read(sessionProvider) == null) return;
    if (_revealing || _linkingId != null || _hudReadyAt == null) return;
    ref.read(awayPendingProvider.notifier).state = null;
    await _prepareFullscreenOverlay();
    setState(() => _away = true);
  }

  void _closeAway([HudAction? reason]) {
    if (reason != null) ref.read(hudControllerProvider).perform(reason.id);
    setState(() => _away = false);
    HudScreens.hideDimmers();
    _menuWindow?.show();
    _setPanelsVisible(true);
  }

  /// 상태이상이 하나라도 있으면 HP 창이 있는 모니터 상단 중앙에 상태이상 창을 띄우고, 없으면 숨긴다.
  void _syncDebuffWindow(bool show) {
    if (show == _debuffShown) return;
    _debuffShown = show;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final existing = _debuffWindow;
        if (!show) {
          await (await existing)?.invokeMethod(HudWindowMethods.conceal);
          return;
        }
        final frame = await HudScreens.currentScreenFrame();
        final anchor = Offset(frame.center.dx, frame.top + _debuffTop);
        if (existing != null) {
          await (await existing).invokeMethod(HudWindowMethods.present, placementToJson(origin: anchor));
        } else {
          _debuffWindow = WindowController.create(
            WindowConfiguration(
              arguments: HudWindowArgs(HudWindowKind.debuff, origin: anchor).encode(),
              hiddenAtLaunch: true,
            ),
          );
        }
      } catch (e) {
        debugPrint('Debuff window sync failed: $e');
      }
    });
  }

  Future<void> _onResized(Size size, _Phase phase) async {
    switch (phase) {
      case _Phase.loading:
        return;
      case _Phase.login:
        if (ref.read(sessionProvider) == null) await windowManager.center();
        return;
      case _Phase.away:
      case _Phase.awayPending:
      case _Phase.linkStart:
        await windowManager.setPosition(_screenFrame.topLeft);
        await windowManager.focus();
        return;
      case _Phase.hud:
        final position = _pendingHudPosition;
        if (position != null) {
          _pendingHudPosition = null;
          await windowManager.setPosition(position);
        }
        if (!_menuCreated) {
          _menuCreated = true;
          final origin = await windowManager.getPosition();
          _menuWindow = await WindowController.create(
            WindowConfiguration(
              arguments: HudWindowArgs(
                HudWindowKind.menu,
                origin: Offset(origin.dx, origin.dy + size.height + _menuGap),
              ).encode(),
              hiddenAtLaunch: true,
            ),
          );
          // 심층안은 로그인 후 HUD와 함께 항상 연다.
          final frame = await HudScreens.currentScreenFrame();
          unawaited(_openPanel(
            HudWindowKind.deepEye,
            Offset(frame.right - 440, frame.top + 80),
          ));
        }
    }
  }

  Set<String> _statusIds = const {};

  /// 새로 걸린 상태이상이 있으면 알림음. HP 위험(전투불능)은 경보음.
  void _playStatusSounds(List<StatusRule> statuses) {
    final ids = {for (final rule in statuses) rule.id};
    final added = ids.difference(_statusIds);
    _statusIds = ids;
    if (added.contains('hp_critical')) {
      SaoSounds.play(SaoSound.hpWarning);
    } else if (added.isNotEmpty) {
      SaoSounds.play(SaoSound.debuff);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<HudEvent>>(eventLogProvider, (previous, next) {
      if (next.length <= (previous?.length ?? 0)) return;
      final last = next.last;
      // 로그인 시 복원된 예전 기록·리빌 전 이벤트로는 띄우지 않는다.
      final readyAt = _hudReadyAt;
      if (readyAt == null || !last.at.isAfter(readyAt)) return;
      if (DateTime.now().difference(last.at) >= const Duration(minutes: 1)) return;
      if (last.action == HudAction.away) {
        _showAway();
        return;
      }
      final item = marketItemForAction(last.action);
      if (item != null && shouldOfferMarketOrder(item, next) && mounted) {
        setState(() => _orderOffer = item);
      }
    });
    ref.listen<AwayPending?>(awayPendingProvider, (previous, next) {
      if (next != null && previous == null) {
        _showAwayPending();
      } else if (next == null && previous != null && !_away) {
        _dismissAwayPendingUi();
        if (mounted) setState(() {});
      }
    });
    final userId = ref.watch(sessionProvider);
    final texturesReady = ref.watch(saoTexturesProvider).hasValue;
    final awayPending = ref.watch(awayPendingProvider);
    final statuses = userId == null ? const <StatusRule>[] : ref.watch(statusEffectsProvider);
    _syncSnapshot(HudSnapshot(
      userId: userId,
      level: userId == null ? 1 : ref.watch(usageDaysProvider(userId)).valueOrNull ?? 1,
      events: ref.watch(eventLogProvider),
      disabledSkills: ref.watch(disabledSkillsProvider),
      statuses: [for (final rule in statuses) rule.id],
    ));
    _syncDebuffWindow(statuses.isNotEmpty && texturesReady && !_away && awayPending == null);
    _playStatusSounds(statuses);

    final _Phase phase;
    final Widget content;
    if (userId == null && _linkingId != null) {
      phase = _Phase.linkStart;
      content = SizedBox.fromSize(
        size: _screenFrame.size,
        child: LinkStartScreen(
          ready: _allowOfflineLogin || ref.watch(socketProvider.select((s) => s.isConnected)),
          onFinished: _finishLink,
        ),
      );
    } else if (userId == null) {
      phase = _Phase.login;
      content = LoginCard(initialId: _lastId, error: _loginError, onSubmit: _startLink, onCancel: _quit);
    } else if (_revealing) {
      // 텍스처 로딩보다 리빌을 우선한다. 로딩 중 1x1로 줄이면 창이 사라진 것처럼 보인다.
      phase = _Phase.linkStart;
      content = SizedBox.fromSize(
        size: _screenFrame.size == Size.zero ? const Size(800, 600) : _screenFrame.size,
        child: texturesReady
            ? LinkStartReveal(
                onDone: _endReveal,
                child: Stack(
                  children: [
                    Positioned(
                      left: _hudInset.dx,
                      top: _hudInset.dy,
                      child: KeyedSubtree(key: _revealBarKey, child: SaoHpBar(username: userId)),
                    ),
                  ],
                ),
              )
            : const ColoredBox(color: Colors.white),
      );
    } else if (!texturesReady) {
      phase = _Phase.loading;
      content = const SizedBox(
        width: 280,
        height: 72,
        child: ColoredBox(
          color: Color(0xCC111111),
          child: Center(
            child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        ),
      );
    } else if (_away) {
      phase = _Phase.away;
      content = SizedBox.fromSize(
        size: _screenFrame.size,
        child: AwayScreen(onSelect: _closeAway, onDismiss: _closeAway),
      );
    } else if (awayPending != null) {
      phase = _Phase.awayPending;
      content = SizedBox.fromSize(
        size: _screenFrame.size,
        child: AwayPendingPrompt(
          pending: awayPending,
          onConfirm: () => ref.read(socketProvider).confirmAwayPending(),
          onCancel: () => ref.read(socketProvider).cancelAwayPending(),
        ),
      );
    } else {
      phase = _Phase.hud;
      final offer = _orderOffer;
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HudDragArea(
            child: SaoHpBar(
              username: userId,
              onDoubleTap: () => setState(() => _showDebug = !_showDebug),
            ),
          ),
          if (offer != null)
            MarketOrderPrompt(
              item: offer,
              onConfirm: () {
                openMarketLink(offer);
                setState(() => _orderOffer = null);
              },
              onCancel: () => setState(() => _orderOffer = null),
            ),
          if (_showDebug)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: SizedBox(width: 560, child: DebugControlPanel()),
            ),
        ],
      );
    }

    return WindowAutoSizer(
      onResized: (size) => _onResized(size, phase),
      child: content,
    );
  }
}
