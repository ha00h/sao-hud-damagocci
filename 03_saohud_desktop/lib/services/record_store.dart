import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 기록 형식 버전. 기록 필드 구성이 바뀌면 올린다.
const recordSchemaVersion = 1;

/// 스탯 효과·퀘스트·상태이상 표의 버전. 표 수치를 바꾸면 올려서 어떤 기준으로 쌓인 기록인지 구분한다.
const recordConfigVersion = 1;

/// 기록 종류. Firestore 컬렉션과 1:1로 대응한다.
abstract final class RecordKind {
  /// 로그인 ~ 종료 한 번의 시작/끝.
  static const sessionStart = 'session_start';
  static const sessionEnd = 'session_end';

  /// 동작 하나 (리포트 한 줄).
  static const event = 'event';

  /// 상태이상 하나가 걸렸다가 풀린 구간.
  static const status = 'status';

  /// 스탯 추이 그래프용 주기 기록.
  static const statSample = 'stat_sample';
}

/// 사용자별·날짜별 JSON Lines 파일에 기록을 덧붙인다.
///
/// 경로: `{root}/records/{userId}/{yyyy-MM-dd}.jsonl` (날짜는 로컬 기준)
/// 한 줄이 기록 하나: `{"id", "kind", "at"(UTC epoch ms), ...}`. 카메라 정보는 저장하지 않는다.
class RecordStore {
  RecordStore({Future<Directory> Function()? root}) : _root = root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _root;
  Future<void> _pending = Future.value();

  static final _random = Random.secure();

  /// 업로드 시 중복을 막기 위한 기록 id (무작위 128비트, 16진수).
  static String newId() => [for (var i = 0; i < 16; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();

  static String dayKey(DateTime local) =>
      '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';

  Future<Directory> _userDir(String userId) async {
    final dir = Directory('${(await _root()).path}/records/${Uri.encodeComponent(userId)}');
    await dir.create(recursive: true);
    return dir;
  }

  Future<File> _dayFile(String userId, String day) async => File('${(await _userDir(userId)).path}/$day.jsonl');

  Future<File> _file(String userId, DateTime at) => _dayFile(userId, dayKey(at.toLocal()));

  /// 업로드한 위치: 날짜 → 그 파일에서 올린 기록 수.
  Future<File> _cursorFile(String userId) async => File('${(await _userDir(userId)).path}/upload_cursor.json');

  /// 기록 하나를 덧붙인다. [record]에 `id`가 없으면 새로 만든다. 쓰기는 들어온 순서대로 처리된다.
  Future<void> append(String userId, String kind, DateTime at, Map<String, Object?> record) {
    final line = jsonEncode({
      'id': record['id'] ?? newId(),
      'kind': kind,
      'at': at.toUtc().millisecondsSinceEpoch,
      for (final entry in record.entries)
        if (entry.key != 'id') entry.key: entry.value,
    });
    final write = _pending.then((_) async {
      try {
        final file = await _file(userId, at);
        await file.writeAsString('$line\n', mode: FileMode.append, flush: true);
      } catch (e) {
        debugPrint('Record write failed: $e');
      }
    });
    _pending = write;
    return write;
  }

  /// 아직 쓰지 못한 기록을 모두 쓸 때까지 기다린다.
  Future<void> flush() => _pending;

  /// 그날의 기록 (쓴 순서). 깨진 줄은 건너뛴다.
  Future<List<Map<String, dynamic>>> readDay(String userId, DateTime day) =>
      readDayKey(userId, dayKey(day.toLocal()));

  /// 기록 파일이 있는 날짜 (`yyyy-MM-dd`, 오래된 순).
  Future<List<String>> days(String userId) async {
    final dir = await _userDir(userId);
    final days = [
      await for (final entity in dir.list())
        if (entity is File && entity.path.endsWith('.jsonl'))
          entity.uri.pathSegments.last.replaceAll('.jsonl', ''),
    ]..sort();
    return days;
  }

  /// 날짜별로 이미 올린 기록 수.
  Future<Map<String, int>> uploadedCounts(String userId) async {
    final file = await _cursorFile(userId);
    if (!await file.exists()) return {};
    try {
      return (jsonDecode(await file.readAsString()) as Map<String, dynamic>)
          .map((day, count) => MapEntry(day, (count as num).toInt()));
    } catch (_) {
      return {};
    }
  }

  Future<void> setUploadedCount(String userId, String day, int count) async {
    final counts = await uploadedCounts(userId)
      ..[day] = count;
    await (await _cursorFile(userId)).writeAsString(jsonEncode(counts), flush: true);
  }

  Future<List<Map<String, dynamic>>> readDayKey(String userId, String day) async {
    await flush();
    final file = await _dayFile(userId, day);
    if (!await file.exists()) return const [];
    final records = <Map<String, dynamic>>[];
    for (final line in await file.readAsLines()) {
      if (line.trim().isEmpty) continue;
      try {
        records.add(jsonDecode(line) as Map<String, dynamic>);
      } catch (_) {
        debugPrint('Skipping broken record line');
      }
    }
    return records;
  }
}
