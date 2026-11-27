import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Firestore `users/{uid}` 경로용. Auth 성공 전에는 null.
final firebaseUidProvider = StateProvider<String?>((ref) => null);
