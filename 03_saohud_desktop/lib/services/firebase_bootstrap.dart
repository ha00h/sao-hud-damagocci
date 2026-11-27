import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:saohud_desktop/firebase_options.dart';

/// Firebase 초기화. 옵션이 없으면 조용히 건너뛰고 로컬 기록만 유지한다.
abstract final class FirebaseBootstrap {
  static bool _ready = false;

  static bool get isReady => _ready;

  static bool get _optionsFilled {
    try {
      final o = DefaultFirebaseOptions.currentPlatform;
      return o.apiKey != 'REPLACE_ME' && o.projectId != 'REPLACE_ME' && o.appId != 'REPLACE_ME';
    } catch (_) {
      return false;
    }
  }

  static Future<void> init() async {
    if (_ready) return;
    if (!_optionsFilled) {
      debugPrint('Firebase: not configured (upload stays local).');
      return;
    }
    try {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      _ready = true;
      debugPrint('Firebase: ready');
    } catch (e) {
      debugPrint('Firebase init failed: $e');
    }
  }
}
