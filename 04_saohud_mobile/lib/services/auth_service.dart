import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// 로그인 세션. [uid]는 Firestore 경로 키, [displayName]은 HUD 표시용 이름.
class AuthSession {
  const AuthSession({
    required this.uid,
    required this.displayName,
  });

  final String uid;
  final String displayName;
}

class AuthServiceException implements Exception {
  AuthServiceException(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract class AuthService {
  AuthSession? get currentSession;

  Future<AuthSession> signInOrRegister({
    required String username,
    required String password,
  });

  Future<void> signOut();
}

/// Username+비밀번호 → Firebase Email/Password (합성 이메일).
/// saohud_desktop/lib/services/auth_service.dart와 동일한 정규화/도메인 규칙을 사용.
class FirebaseAuthService implements AuthService {
  FirebaseAuthService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
  })  : _authOverride = auth,
        _firestoreOverride = firestore;

  static const emailDomain = 'users.damagocci-saohud.firebasemail';

  final FirebaseAuth? _authOverride;
  final FirebaseFirestore? _firestoreOverride;

  FirebaseAuth get _firebaseAuth => _authOverride ?? FirebaseAuth.instance;
  FirebaseFirestore get _firebaseFirestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  /// Username → Auth 이메일 로컬부. 영문은 소문자, 공백은 `-`.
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
  /// saohud_desktop/lib/services/auth_service.dart와 100% 동일.
  static String emailForUsername(String username) {
    final normalized = normalizeUsername(username);
    final hex = utf8
        .encode(normalized)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return 'u$hex@$emailDomain';
  }

  @override
  AuthSession? get currentSession {
    final user = _firebaseAuth.currentUser;
    if (user == null) return null;
    final name = user.displayName?.trim();
    return AuthSession(
      uid: user.uid,
      displayName: (name != null && name.isNotEmpty) ? name : user.uid,
    );
  }

  @override
  Future<AuthSession> signInOrRegister({
    required String username,
    required String password,
  }) async {
    final displayName = username.trim();
    if (displayName.isEmpty) {
      throw AuthServiceException('플레이어 이름을 입력해 주세요.');
    }
    if (password.length < 6) {
      throw AuthServiceException('비밀번호는 6자 이상이어야 합니다.');
    }

    final email = emailForUsername(displayName);
    AuthSession session;
    try {
      final cred = await _firebaseAuth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      await cred.user?.updateDisplayName(displayName);
      final uid = cred.user?.uid;
      if (uid == null) throw AuthServiceException('가입에 실패했습니다.');
      session = AuthSession(uid: uid, displayName: displayName);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use' ||
          e.code == 'credential-already-in-use') {
        session = await _signIn(
          email: email,
          password: password,
          displayName: displayName,
        );
      } else {
        throw AuthServiceException(_messageFor(e));
      }
    } catch (e) {
      if (e is AuthServiceException) rethrow;
      debugPrint('Auth register failed: $e');
      throw AuthServiceException('로그인에 실패했습니다.');
    }

    await _ensureUserProfile(session);
    return session;
  }

  Future<AuthSession> _signIn({
    required String email,
    required String password,
    required String displayName,
  }) async {
    try {
      final cred = await _firebaseAuth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final user = cred.user;
      if (user == null) throw AuthServiceException('로그인에 실패했습니다.');
      if (user.displayName == null || user.displayName!.isEmpty) {
        await user.updateDisplayName(displayName);
      }
      return AuthSession(
        uid: user.uid,
        displayName: user.displayName?.trim().isNotEmpty == true
            ? user.displayName!.trim()
            : displayName,
      );
    } on FirebaseAuthException catch (e) {
      throw AuthServiceException(_messageFor(e));
    }
  }

  Future<void> _ensureUserProfile(AuthSession session) async {
    try {
      await _firebaseFirestore.collection('users').doc(session.uid).set(
        {
          'displayName': session.displayName,
          'updatedAt': DateTime.now().toUtc().millisecondsSinceEpoch,
        },
        SetOptions(merge: true),
      );
    } catch (e) {
      debugPrint('Failed to ensure user profile: $e');
    }
  }

  @override
  Future<void> signOut() async {
    await _firebaseAuth.signOut();
  }

  static String _messageFor(FirebaseAuthException e) => switch (e.code) {
        'wrong-password' ||
        'invalid-credential' ||
        'INVALID_LOGIN_CREDENTIALS' =>
          '비밀번호가 올바르지 않습니다.',
        'user-not-found' => '계정을 찾을 수 없습니다.',
        'weak-password' => '비밀번호가 너무 짧습니다. (6자 이상)',
        'invalid-email' => '사용할 수 없는 이름 형식입니다.',
        'too-many-requests' => '시도가 너무 많습니다. 잠시 후 다시 시도해 주세요.',
        'network-request-failed' => '네트워크 연결을 확인해 주세요.',
        'operation-not-allowed' => 'Email/Password 로그인이 활성화되어 있지 않습니다.',
        _ => e.message?.isNotEmpty == true
            ? e.message!
            : '로그인에 실패했습니다. (${e.code})',
      };
}
