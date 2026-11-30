import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saohud_desktop/services/socket_service.dart';

/// 백엔드 프로세스의 진행 단계. 백엔드가 표준 출력에 남기는 `[STAGE] <이름>`과 맞춘다
/// (`python_backend/damagocci/stage.py`).
enum BackendStage {
  /// 아직 아무것도 하지 않음.
  idle,

  /// 이미 다른 곳에서 실행 중인 백엔드를 쓴다 (직접 켠 경우).
  external,

  /// 프로세스를 띄움. 파이썬·라이브러리 로딩 중.
  launching,

  /// `[STAGE] boot`: 모델 로딩 중.
  loadingModels,

  /// `[STAGE] models`: 모델 로딩 완료, 서버를 여는 중.
  modelsReady,

  /// `[STAGE] camera`: 카메라까지 열림.
  cameraReady,

  /// `[STAGE] camera_failed`: 카메라를 열 수 없음 (권한 대기 등). 백엔드가 계속 다시 시도한다.
  cameraFailed,

  /// 백엔드를 찾지 못했거나 프로세스가 끝나 버림.
  failed;

  static BackendStage? fromStageLine(String line) {
    const prefix = '[STAGE] ';
    if (!line.startsWith(prefix)) return null;
    return switch (line.substring(prefix.length).split(' ').first.trim()) {
      'boot' => loadingModels,
      'models' => modelsReady,
      'camera' => cameraReady,
      'camera_failed' => cameraFailed,
      'port_in_use' => external,
      _ => null,
    };
  }
}

@immutable
class BackendStatus {
  const BackendStatus(this.stage, {this.message, this.logPath});

  final BackendStage stage;

  /// 실패 이유 등 사람에게 보여줄 설명.
  final String? message;

  /// 앱이 띄운 백엔드의 출력이 쌓이는 파일.
  final String? logPath;

  BackendStatus copyWith(BackendStage stage, {String? message}) =>
      BackendStatus(stage, message: message ?? this.message, logPath: logPath);
}

/// 백엔드를 실행하는 방법.
@immutable
class BackendCommand {
  const BackendCommand(this.executable, this.arguments, this.workingDirectory);

  final String executable;
  final List<String> arguments;
  final String workingDirectory;

  /// 앱/개발 모드: 실행 파일 기준으로 위로 올라가며 `python_backend`를 찾는다.
  /// Release 옆(`…/Release/python_backend`) 또는 모노레포(`…/damagocci/python_backend`) 배치를 지원한다.
  /// `--dart-define=BACKEND_DIR=...`로 직접 지정할 수도 있다.
  static BackendCommand? findDev({String? from, String? backendDir}) {
    final configured = backendDir ?? const String.fromEnvironment('BACKEND_DIR');
    final candidates = <String>[
      if (configured.isNotEmpty) configured,
      for (var dir = Directory(from ?? File(Platform.resolvedExecutable).parent.path);
          dir.parent.path != dir.path;
          dir = dir.parent)
        '${dir.path}${Platform.pathSeparator}python_backend',
    ];
    for (final path in candidates) {
      final python = _venvPython(path);
      if (python != null && File('$path${Platform.pathSeparator}main.py').existsSync()) {
        return BackendCommand(python, const ['main.py'], path);
      }
    }
    return null;
  }

  /// macOS/Linux: `.venv/bin/python`, Windows: `.venv/Scripts/python.exe`
  static String? _venvPython(String backendPath) {
    final sep = Platform.pathSeparator;
    final candidates = Platform.isWindows
        ? <String>['$backendPath$sep.venv${sep}Scripts${sep}python.exe']
        : <String>[
            '$backendPath$sep.venv${sep}bin${sep}python',
            '$backendPath$sep.venv${sep}bin${sep}python3',
          ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    return null;
  }
}

/// 앱이 켜질 때 백엔드를 띄우고, 앱을 끌 때 같이 끈다. 이미 떠 있는 백엔드가 있으면 그것을 쓴다.
class BackendLauncher {
  BackendLauncher(this._onStatus);

  /// 정상 종료 신호 후 이만큼 기다려도 안 끝나면 강제로 끈다.
  static const stopTimeout = Duration(seconds: 3);

  final void Function(BackendStatus status) _onStatus;
  BackendStatus _status = const BackendStatus(BackendStage.idle);
  Process? _process;
  IOSink? _log;

  BackendStatus get status => _status;

  void _set(BackendStatus status) {
    _status = status;
    _onStatus(status);
  }

  Future<void> start() async {
    if (_process != null || _status.stage != BackendStage.idle) return;
    if (await _backendListening()) {
      _set(const BackendStatus(BackendStage.external));
      return;
    }
    final command = BackendCommand.findDev();
    if (command == null) {
      _set(const BackendStatus(BackendStage.failed, message: '백엔드(python_backend)를 찾을 수 없습니다.'));
      return;
    }

    final logFile = await _logFile();
    _log = logFile.openWrite();
    _set(BackendStatus(BackendStage.launching, logPath: logFile.path));
    try {
      final process = await Process.start(
        command.executable,
        command.arguments,
        workingDirectory: command.workingDirectory,
        environment: {
          'PYTHONUNBUFFERED': '1',
          'DAMAGOCCI_PARENT_PID': '$pid',
          'DAMAGOCCI_DEBUG_VIEW': const bool.fromEnvironment('BACKEND_DEBUG_VIEW') ? '1' : '0',
        },
      );
      _process = process;
      debugPrint('Backend started (pid ${process.pid}): ${command.workingDirectory}');
      for (final stream in [process.stdout, process.stderr]) {
        stream.transform(utf8.decoder).transform(const LineSplitter()).listen(_onLine);
      }
      unawaited(process.exitCode.then((code) => _onExit(process, code)));
    } catch (e) {
      _set(_status.copyWith(BackendStage.failed, message: '백엔드를 실행하지 못했습니다: $e'));
    }
  }

  void _onLine(String line) {
    _log?.writeln(line);
    final stage = BackendStage.fromStageLine(line);
    if (stage != null) _set(_status.copyWith(stage));
  }

  void _onExit(Process process, int code) {
    if (_process != process) return;
    _process = null;
    debugPrint('Backend exited with $code');
    // 포트가 이미 쓰이는 경우(직접 켠 백엔드)는 그쪽에 연결하면 된다.
    if (_status.stage == BackendStage.external) return;
    _set(_status.copyWith(BackendStage.failed, message: '백엔드가 종료되었습니다 (코드 $code).'));
  }

  /// 앱이 띄운 백엔드만 끈다.
  Future<void> stop() async {
    final process = _process;
    _process = null;
    if (process != null) {
      process.kill(ProcessSignal.sigterm);
      final code = await process.exitCode.timeout(stopTimeout, onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        return -1;
      });
      debugPrint('Backend stopped ($code)');
    }
    await _log?.flush();
    await _log?.close();
    _log = null;
  }

  static Future<bool> _backendListening() async {
    try {
      final socket = await Socket.connect(kBackendHost, kBackendPort, timeout: const Duration(milliseconds: 300));
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<File> _logFile() async {
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/logs');
    await dir.create(recursive: true);
    return File('${dir.path}/backend.log');
  }
}

/// 백엔드 진행 상태. 로그인 화면의 로딩 표시 등에 쓴다.
final backendStatusProvider = StateProvider<BackendStatus>((ref) => const BackendStatus(BackendStage.idle));

final backendLauncherProvider = Provider<BackendLauncher>((ref) {
  final launcher = BackendLauncher((status) => ref.read(backendStatusProvider.notifier).state = status);
  ref.onDispose(launcher.stop);
  return launcher;
});
