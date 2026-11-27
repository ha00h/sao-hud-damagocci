import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/hud/hud_window.dart';
import 'package:saohud_desktop/services/firebase_bootstrap.dart';
import 'package:saohud_desktop/services/sandbox_migration.dart';
import 'package:saohud_desktop/windows/debuff_window.dart';
import 'package:saohud_desktop/windows/hp_window.dart';
import 'package:saohud_desktop/windows/menu_window.dart';
import 'package:saohud_desktop/windows/panel_window.dart';
import 'package:window_manager/window_manager.dart';

/// 창마다 별도의 Flutter 엔진이 이 진입점을 실행하고, 인자로 어떤 창인지 구분한다.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();

  final controller = await WindowController.fromCurrentEngine();
  final windowArgs = HudWindowArgs.decode(controller.arguments);
  if (windowArgs.kind == HudWindowKind.hp) {
    await migrateSandboxData();
    await FirebaseBootstrap.init();
  }

  runApp(ProviderScope(
    child: HudApp(
      home: switch (windowArgs.kind) {
        HudWindowKind.hp => const HpWindowScreen(),
        HudWindowKind.menu => MenuWindowScreen(origin: windowArgs.origin ?? Offset.zero),
        HudWindowKind.debuff => DebuffWindowScreen(args: windowArgs),
        _ => PanelWindowScreen(args: windowArgs),
      },
    ),
  ));
}
