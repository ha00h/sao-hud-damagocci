import 'package:flutter_test/flutter_test.dart';
import 'package:saohud_desktop/services/auth_service.dart';

void main() {
  test('emailForUsername is lowercase ASCII hex for Korean usernames', () {
    final email = AuthService.emailForUsername('강승헌');
    expect(email, startsWith('u'));
    expect(email, endsWith('@users.damagocci-saohud.firebasemail'));
    final local = email.split('@').first;
    expect(local, matches(RegExp(r'^u[0-9a-f]+$')));
    expect(local, equals(local.toLowerCase()));
  });

  test('normalizeUsername lowercases latin and replaces spaces', () {
    expect(AuthService.normalizeUsername('  Kirito Asuna '), 'kirito-asuna');
    expect(AuthService.normalizeUsername('강승헌'), '강승헌');
  });

  test('same username always maps to the same email', () {
    expect(
      AuthService.emailForUsername('강승헌'),
      AuthService.emailForUsername(' 강승헌 '),
    );
  });
}
