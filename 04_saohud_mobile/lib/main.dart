import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'screens/main_shell.dart';
import 'screens/user_setup_screen.dart';
import 'services/auth_service.dart';
import 'services/day_repository.dart';
import 'ui/hud_widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const SaoHudMobileApp());
}

class SaoHudMobileApp extends StatelessWidget {
  const SaoHudMobileApp({
    super.key,
    this.authService,
    this.repository,
    this.userPrefs,
    this.initialDate,
  });

  final AuthService? authService;
  final DayRepository? repository;
  final UserPrefs? userPrefs;
  final DateTime? initialDate;

  @override
  Widget build(BuildContext context) {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: HudColors.cyan,
      brightness: Brightness.dark,
      surface: HudColors.surface,
    );

    return MaterialApp(
      title: '일일 리포트',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: HudColors.background,
        colorScheme: baseScheme.copyWith(
          primary: HudColors.cyan,
          onPrimary: HudColors.background,
          surface: HudColors.surface,
          onSurface: HudColors.textPrimary,
          onSurfaceVariant: HudColors.textSecondary,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: HudColors.background,
          foregroundColor: HudColors.textPrimary,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
        ),
        dividerColor: HudColors.border,
      ),
      home: _RootGate(
        authService: authService ?? FirebaseAuthService(),
        repository: repository ?? FirestoreDayRepository(),
        userPrefs: userPrefs ?? UserPrefs(),
        initialDate: initialDate,
      ),
    );
  }
}

class _RootGate extends StatefulWidget {
  const _RootGate({
    required this.authService,
    required this.repository,
    required this.userPrefs,
    this.initialDate,
  });

  final AuthService authService;
  final DayRepository repository;
  final UserPrefs userPrefs;
  final DateTime? initialDate;

  @override
  State<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<_RootGate> {
  AuthSession? _session;
  String? _lastUsername;
  bool _loadingSession = true;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    final saved = await widget.userPrefs.loadSession();
    final live = widget.authService.currentSession;

    AuthSession? active;
    if (live != null) {
      final displayName =
          (live.displayName != live.uid && live.displayName.isNotEmpty)
              ? live.displayName
              : (saved?.uid == live.uid ? saved!.displayName : live.displayName);
      active = AuthSession(uid: live.uid, displayName: displayName);
      await widget.userPrefs.saveSession(active);
    }

    if (!mounted) return;
    setState(() {
      _session = active;
      _lastUsername = saved?.displayName;
      _loadingSession = false;
    });
  }

  Future<void> _handleAuthenticated(AuthSession session) async {
    await widget.userPrefs.saveSession(session);
    if (!mounted) return;
    setState(() {
      _session = session;
      _lastUsername = session.displayName;
    });
  }

  Future<void> _handleSignOut() async {
    await widget.authService.signOut();
    await widget.userPrefs.clearSession();
    if (!mounted) return;
    setState(() => _session = null);
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingSession) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: HudColors.cyan),
        ),
      );
    }

    if (_session == null) {
      return UserSetupScreen(
        authService: widget.authService,
        initialUsername: _lastUsername,
        onAuthenticated: _handleAuthenticated,
      );
    }

    return MainShell(
      session: _session!,
      repository: widget.repository,
      initialDate: widget.initialDate,
      onSignOut: _handleSignOut,
    );
  }
}
