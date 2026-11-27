import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

const _bundleId = 'com.example.saohudDesktop';

/// 앱 샌드박스를 끄면 데이터 위치가 `~/Library/Containers/<id>/Data/Library/...`에서
/// `~/Library/...`로 바뀐다. 새 위치가 비어 있으면 예전 기록과 설정을 한 번 옮겨 온다.
Future<void> migrateSandboxData() async {
  final home = Platform.environment['HOME'];
  if (!Platform.isMacOS || home == null) return;
  final container = '$home/Library/Containers/$_bundleId/Data/Library';
  if (!Directory(container).existsSync()) return;

  try {
    final support = await getApplicationSupportDirectory();
    final oldRecords = Directory('$container/Application Support/$_bundleId/records');
    final newRecords = Directory('${support.path}/records');
    if (oldRecords.existsSync() && !newRecords.existsSync()) {
      await support.create(recursive: true);
      await Process.run('cp', ['-R', oldRecords.path, newRecords.path]);
      debugPrint('Migrated records from sandbox container');
    }

    final oldPrefs = '$container/Preferences/$_bundleId.plist';
    final newPrefs = '$home/Library/Preferences/$_bundleId.plist';
    if (File(oldPrefs).existsSync() && !File(newPrefs).existsSync()) {
      await Process.run('defaults', ['import', newPrefs, oldPrefs]);
      debugPrint('Migrated preferences from sandbox container');
    }
  } catch (e) {
    debugPrint('Sandbox data migration failed: $e');
  }
}
