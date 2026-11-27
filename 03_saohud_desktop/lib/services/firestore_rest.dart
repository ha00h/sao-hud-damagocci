import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:saohud_desktop/firebase_options.dart';
import 'package:saohud_desktop/services/auth_service.dart';

/// macOS REST Auth의 idToken으로 Firestore에 접근한다.
/// (네이티브 firebase_auth 키체인 없이 locked rules를 만족시키기 위함)
abstract final class FirestoreRest {
  static const _base =
      'https://firestore.googleapis.com/v1/projects/damagocci-saohud/databases/(default)/documents';

  static String? get _idToken => AuthService.currentSession?.idToken;

  static Future<String> _token() async {
    final token = _idToken;
    if (token == null || token.isEmpty) {
      throw StateError('FirestoreRest: Auth idToken 없음');
    }
    return token;
  }

  static Map<String, String> _headers(String token) => {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };

  /// merge patch. [fields]는 Dart 값(map/list/num/string/bool).
  static Future<void> setMerge(String docPath, Map<String, dynamic> fields) async {
    final token = await _token();
    final mask = fields.keys.map((k) => 'updateMask.fieldPaths=${Uri.encodeQueryComponent(k)}').join('&');
    final url = Uri.parse('$_base/$docPath?$mask');
    final body = jsonEncode({'fields': _encodeFields(fields)});
    final resp = await http.patch(url, headers: _headers(token), body: body);
    if (resp.statusCode >= 400) {
      debugPrint('FirestoreRest setMerge $docPath → ${resp.statusCode} ${resp.body}');
      throw StateError('FirestoreRest setMerge failed: ${resp.statusCode}');
    }
  }

  static Future<Map<String, dynamic>?> getDoc(String docPath) async {
    final token = await _token();
    final resp = await http.get(Uri.parse('$_base/$docPath'), headers: _headers(token));
    if (resp.statusCode == 404) return null;
    if (resp.statusCode >= 400) {
      debugPrint('FirestoreRest get $docPath → ${resp.statusCode} ${resp.body}');
      throw StateError('FirestoreRest get failed: ${resp.statusCode}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return _decodeFields(data['fields'] as Map<String, dynamic>? ?? {});
  }

  /// 컬렉션 문서 목록. [collectionPath] 예: `users/uid/days`
  static Future<List<({String id, Map<String, dynamic> data})>> listCollection(
    String collectionPath, {
    int pageSize = 100,
  }) async {
    final token = await _token();
    final uri = Uri.parse('$_base/$collectionPath?pageSize=$pageSize');
    final resp = await http.get(uri, headers: _headers(token));
    if (resp.statusCode == 404) return [];
    if (resp.statusCode >= 400) {
      // 레거시 users/강승헌 읽기는 locked rules에서 거부될 수 있음
      debugPrint('FirestoreRest list $collectionPath → ${resp.statusCode}');
      throw StateError('FirestoreRest list failed: ${resp.statusCode}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final docs = data['documents'] as List? ?? [];
    return [
      for (final raw in docs)
        if (raw is Map<String, dynamic>)
          (
            id: (raw['name'] as String).split('/').last,
            data: _decodeFields(raw['fields'] as Map<String, dynamic>? ?? {}),
          ),
    ];
  }

  /// 배치 쓰기 (최대 ~500). [writes]: path → fields (merge).
  static Future<void> commitMerge(Map<String, Map<String, dynamic>> writes) async {
    if (writes.isEmpty) return;
    final token = await _token();
    final projectId = DefaultFirebaseOptions.currentPlatform.projectId;
    final url = Uri.parse(
      'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents:commit',
    );
    final body = {
      'writes': [
        for (final e in writes.entries)
          {
            'update': {
              'name': 'projects/$projectId/databases/(default)/documents/${e.key}',
              'fields': _encodeFields(e.value),
            },
            'updateMask': {'fieldPaths': e.value.keys.toList()},
          },
      ],
    };
    final resp = await http.post(url, headers: _headers(token), body: jsonEncode(body));
    if (resp.statusCode >= 400) {
      debugPrint('FirestoreRest commit → ${resp.statusCode} ${resp.body}');
      throw StateError('FirestoreRest commit failed: ${resp.statusCode}');
    }
  }

  static Map<String, dynamic> _encodeFields(Map<String, dynamic> fields) => {
        for (final e in fields.entries) e.key: _encodeValue(e.value),
      };

  static Map<String, dynamic> _encodeValue(dynamic value) {
    if (value == null) return {'nullValue': null};
    if (value is bool) return {'booleanValue': value};
    if (value is int) return {'integerValue': '$value'};
    if (value is double) return {'doubleValue': value};
    if (value is String) return {'stringValue': value};
    if (value is List) {
      return {
        'arrayValue': {'values': [for (final v in value) _encodeValue(v)]},
      };
    }
    if (value is Map) {
      return {
        'mapValue': {
          'fields': {
            for (final e in value.entries) '${e.key}': _encodeValue(e.value),
          },
        },
      };
    }
    return {'stringValue': '$value'};
  }

  static Map<String, dynamic> _decodeFields(Map<String, dynamic> fields) => {
        for (final e in fields.entries) e.key: _decodeValue(e.value as Map<String, dynamic>),
      };

  static dynamic _decodeValue(Map<String, dynamic> value) {
    if (value.containsKey('nullValue')) return null;
    if (value.containsKey('booleanValue')) return value['booleanValue'];
    if (value.containsKey('integerValue')) return int.tryParse('${value['integerValue']}') ?? value['integerValue'];
    if (value.containsKey('doubleValue')) return value['doubleValue'];
    if (value.containsKey('stringValue')) return value['stringValue'];
    if (value.containsKey('arrayValue')) {
      final values = (value['arrayValue'] as Map?)?['values'] as List? ?? [];
      return [for (final v in values) _decodeValue(v as Map<String, dynamic>)];
    }
    if (value.containsKey('mapValue')) {
      final fields = (value['mapValue'] as Map?)?['fields'] as Map<String, dynamic>? ?? {};
      return _decodeFields(fields);
    }
    return value;
  }
}
