import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saohud_desktop/services/backend_launcher.dart';

void main() {
  test('parses backend stage lines', () {
    expect(BackendStage.fromStageLine('[STAGE] boot'), BackendStage.loadingModels);
    expect(BackendStage.fromStageLine('[STAGE] models'), BackendStage.modelsReady);
    expect(BackendStage.fromStageLine('[STAGE] camera'), BackendStage.cameraReady);
    expect(BackendStage.fromStageLine('[STAGE] camera_failed'), BackendStage.cameraFailed);
    expect(BackendStage.fromStageLine('[STAGE] port_in_use 127.0.0.1:8080'), BackendStage.external);
    expect(BackendStage.fromStageLine('[STAGE] unknown'), isNull);
    expect(BackendStage.fromStageLine('INFO: Uvicorn running'), isNull);
  });

  test('finds python_backend with a venv above the app', () {
    final root = Directory.systemTemp.createTempSync('backend_find');
    addTearDown(() => root.deleteSync(recursive: true));
    final backend = Directory('${root.path}/python_backend')..createSync();
    File('${backend.path}/main.py').writeAsStringSync('');
    final app = Directory('${root.path}/saohud_desktop/build/Status HUD.app/Contents/MacOS')..createSync(recursive: true);

    expect(BackendCommand.findDev(from: app.path), isNull, reason: 'no .venv yet');

    final python = Platform.isWindows
        ? File('${backend.path}/.venv/Scripts/python.exe')
        : File('${backend.path}/.venv/bin/python');
    python.createSync(recursive: true);
    final command = BackendCommand.findDev(from: app.path)!;
    expect(command.workingDirectory, backend.path);
    expect(command.executable, python.path);
    expect(command.arguments, ['main.py']);
  });

  test('finds python_backend beside a Windows Release exe', () {
    final root = Directory.systemTemp.createTempSync('backend_find_win_release');
    addTearDown(() => root.deleteSync(recursive: true));
    final release = Directory('${root.path}/Release')..createSync();
    final backend = Directory('${release.path}/python_backend')..createSync();
    File('${backend.path}/main.py').writeAsStringSync('');

    expect(BackendCommand.findDev(from: release.path), isNull, reason: 'no .venv yet');

    final python = Platform.isWindows
        ? File('${backend.path}/.venv/Scripts/python.exe')
        : File('${backend.path}/.venv/bin/python');
    python.createSync(recursive: true);
    final command = BackendCommand.findDev(from: release.path)!;
    expect(command.workingDirectory, backend.path);
    expect(command.executable, python.path);
  });

  test('finds python_backend beside a macOS .app bundle', () {
    final root = Directory.systemTemp.createTempSync('backend_find_mac_app');
    addTearDown(() => root.deleteSync(recursive: true));
    final macos = Directory('${root.path}/Status HUD.app/Contents/MacOS')..createSync(recursive: true);
    final backend = Directory('${root.path}/python_backend')..createSync();
    File('${backend.path}/main.py').writeAsStringSync('');

    expect(BackendCommand.findDev(from: macos.path), isNull, reason: 'no .venv yet');

    final python = Platform.isWindows
        ? File('${backend.path}/.venv/Scripts/python.exe')
        : File('${backend.path}/.venv/bin/python');
    python.createSync(recursive: true);
    final command = BackendCommand.findDev(from: macos.path)!;
    expect(command.workingDirectory, backend.path);
    expect(command.executable, python.path);
  });
}
