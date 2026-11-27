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

    File('${backend.path}/.venv/bin/python').createSync(recursive: true);
    final command = BackendCommand.findDev(from: app.path)!;
    expect(command.workingDirectory, backend.path);
    expect(command.executable, '${backend.path}/.venv/bin/python');
    expect(command.arguments, ['main.py']);
  });
}
