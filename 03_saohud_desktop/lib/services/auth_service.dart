import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:saohud_desktop/firebase_options.dart';
import 'package:saohud_desktop/services/firebase_bootstrap.dart';

/// 로그인 결과. [uid]는 Firestore 경로, [displayName]은 HUD 표시용 Username.
class AuthSession {
  const AuthSession({
    required this.uid,
    required this.displayName,
    this.idToken,
    this.refreshToken,
  });

  final String uid;
  final String displayName;
  final String? idToken;
  final String? refreshToken;
}

/// Username+비밀번호 → Firebase Email/Password.
///
/// macOS 네이티브 firebase_auth는 Keychain entitlement+개발 서명이 필요해서
/// Identity Toolkit REST로 가입/로그인한다 (키체인 불필요).
abstract final class AuthService {
  static const _emailDomain = 'users.damagocci-saohud.firebasemail';
  static const _identityBase = 'https://identitytoolkit.googleapis.com/v1';

  static AuthSession? _current;

  static AuthSession? get currentSession => _current;

  /// Username → 정규화. 영문은 소문자, 공백은 `-`.
  static String normalizeUsername(String raw) {
    final trimmed = raw.trim();
    final buf = StringBuffer();
    for (final rune in trimmed.runes) {
      final ch = String.fromCharCode(rune);
      if (ch == ' ' || ch == '\t') {
        buf.write('-');
      } else if (ch.toUpperCase() != ch.toLowerCase()) {
        buf.write(ch.toLowerCase());
      } else {
        buf.write(ch);
      }
    }
    return buf.toString();
  }

  /// Firebase는 비ASCII 이메일을 거절하고 소문자로 정규화한다 → UTF-8 hex.
  static String emailForUsername(String username) {
    final normalized = normalizeUsername(username);
    final hex = utf8.encode(normalized).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return 'u$hex@$_emailDomain';
  }

  static String get _apiKey {
    try {
      return DefaultFirebaseOptions.currentPlatform.apiKey;
    } catch (_) {
      return '';
    }
  }

  /// Firebase가 준비되지 않았으면 null (로컬 Username만 사용).
  static Future<AuthSession?> signInOrRegister({
    required String username,
    required String password,
  }) async {
    final displayName = username.trim();
    if (displayName.isEmpty) {
      throw AuthServiceException('Username을 입력해 주세요.');
    }
    if (password.length < 6) {
      throw AuthServiceException('비밀번호는 6자 이상이어야 합니다.');
    }
    if (!FirebaseBootstrap.isReady) return null;

    final apiKey = _apiKey;
    if (apiKey.isEmpty || apiKey == 'REPLACE_ME') {
      throw AuthServiceException('Firebase API 키가 없습니다.');
    }

    final email = emailForUsername(displayName);
    try {
      return await _signUp(apiKey: apiKey, email: email, password: password, displayName: displayName);
    } on AuthServiceException catch (e) {
      if (e.code == 'EMAIL_EXISTS') {
        try {
          return await _signIn(apiKey: apiKey, email: email, password: password, displayName: displayName);
        } on AuthServiceException catch (signInError) {
          if (signInError.code == 'INVALID_LOGIN_CREDENTIALS' ||
              signInError.code == 'INVALID_PASSWORD' ||
              signInError.code == 'EMAIL_NOT_FOUND') {
            throw AuthServiceException('이미 가입된 Username입니다. 비밀번호를 확인해 주세요.');
          }
          rethrow;
        }
      }
      rethrow;
    }
  }

  static Future<AuthSession> _signUp({
    required String apiKey,
    required String email,
    required String password,
    required String displayName,
  }) async {
    final data = await _post(
      '$_identityBase/accounts:signUp?key=$apiKey',
      {
        'email': email,
        'password': password,
        'displayName': displayName,
        'returnSecureToken': true,
      },
    );
    final uid = data['localId'] as String?;
    if (uid == null || uid.isEmpty) {
      throw AuthServiceException('가입에 실패했습니다.');
    }
    final session = AuthSession(
      uid: uid,
      displayName: displayName,
      idToken: data['idToken'] as String?,
      refreshToken: data['refreshToken'] as String?,
    );
    _current = session;
    return session;
  }

  static Future<AuthSession> _signIn({
    required String apiKey,
    required String email,
    required String password,
    required String displayName,
  }) async {
    final data = await _post(
      '$_identityBase/accounts:signInWithPassword?key=$apiKey',
      {
        'email': email,
        'password': password,
        'returnSecureToken': true,
      },
    );
    final uid = data['localId'] as String?;
    if (uid == null || uid.isEmpty) {
      throw AuthServiceException('로그인에 실패했습니다.');
    }
    final session = AuthSession(
      uid: uid,
      displayName: displayName,
      idToken: data['idToken'] as String?,
      refreshToken: data['refreshToken'] as String?,
    );
    _current = session;
    return session;
  }

  static Future<Map<String, dynamic>> _post(String url, Map<String, dynamic> body) async {
    try {
      final resp = await http.post(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      );
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) {
        throw AuthServiceException('로그인 응답이 올바르지 않습니다.');
      }
      if (resp.statusCode >= 400) {
        final err = decoded['error'];
        final message = err is Map ? (err['message'] as String? ?? '') : '';
        debugPrint('Auth REST ${resp.statusCode}: $message');
        throw AuthServiceException(_messageForRest(message), code: message.split(' ').first);
      }
      return decoded;
    } on AuthServiceException {
      rethrow;
    } catch (e) {
      debugPrint('Auth REST failed: $e');
      throw AuthServiceException('네트워크 오류입니다.');
    }
  }

  static Future<void> signOut() async {
    _current = null;
  }

  static String _messageForRest(String raw) {
    final code = raw.split(' ').first;
    return switch (code) {
      'EMAIL_EXISTS' => '이미 가입된 Username입니다.',
      'INVALID_LOGIN_CREDENTIALS' || 'INVALID_PASSWORD' => '비밀번호가 올바르지 않습니다.',
      'EMAIL_NOT_FOUND' => '계정을 찾을 수 없습니다.',
      'WEAK_PASSWORD' => '비밀번호가 너무 짧습니다.',
      'TOO_MANY_ATTEMPTS_TRY_LATER' => '시도가 너무 많습니다. 잠시 후 다시 시도해 주세요.',
      'OPERATION_NOT_ALLOWED' => 'Email/Password 로그인이 아직 켜져 있지 않습니다.',
      'INVALID_EMAIL' => 'Username 형식을 확인할 수 없습니다.',
      _ => raw.isNotEmpty ? raw : '로그인에 실패했습니다.',
    };
  }
}

class AuthServiceException implements Exception {
  AuthServiceException(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() => message;
}
