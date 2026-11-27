import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/day_repository.dart';
import '../ui/hud_widgets.dart';
import '../ui/sao_round_button.dart';

const _saoLabelColor = Color(0xFF5E5E5E);
const _saoLabelStyle = TextStyle(
  color: _saoLabelColor,
  fontSize: 15,
  fontWeight: FontWeight.w700,
);

/// PC(saohud_desktop)와 동일한 SAO "Welcome" 로그인 다이얼로그.
class UserSetupScreen extends StatefulWidget {
  const UserSetupScreen({
    super.key,
    required this.authService,
    required this.onAuthenticated,
    this.initialUsername,
  });

  final AuthService authService;
  final Future<void> Function(AuthSession session) onAuthenticated;
  final String? initialUsername;

  @override
  State<UserSetupScreen> createState() => _UserSetupScreenState();
}

class _UserSetupScreenState extends State<UserSetupScreen> {
  late final TextEditingController _usernameController;
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _submitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _usernameController = TextEditingController(
      text: widget.initialUsername?.trim().isNotEmpty == true
          ? widget.initialUsername!.trim()
          : UserPrefs.defaultUserId,
    );
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _handleClear() {
    if (_submitting) return;
    _passwordController.clear();
    setState(() => _errorText = null);
  }

  Future<void> _handleSubmit() async {
    if (_submitting) return;
    final username = _usernameController.text.trim();
    final password = _passwordController.text;

    if (username.isEmpty) {
      setState(() => _errorText = 'Username을 입력해 주세요.');
      return;
    }
    if (password.length < 6) {
      setState(() => _errorText = '비밀번호는 6자 이상이어야 합니다.');
      return;
    }

    setState(() {
      _errorText = null;
      _submitting = true;
    });

    try {
      final session = await widget.authService.signInOrRegister(
        username: username,
        password: password,
      );
      await widget.onAuthenticated(session);
    } on AuthServiceException catch (e) {
      if (!mounted) return;
      setState(() => _errorText = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorText = '로그인에 실패했습니다: $e');
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: HudColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    decoration: const BoxDecoration(
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black54,
                          blurRadius: 24,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // SAO Welcome 상단 헤더
                        Container(
                          height: 74,
                          alignment: Alignment.center,
                          color:
                              const Color(0xFFF2F2F2).withValues(alpha: 0.95),
                          child: const Text(
                            'Welcome',
                            style: TextStyle(
                              color: _saoLabelColor,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        // 입력 영역 (PC LoginCard와 동일 톤)
                        Container(
                          padding: const EdgeInsets.fromLTRB(16, 26, 16, 26),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFFC4C4C4).withValues(alpha: 0.94),
                            border: const Border.symmetric(
                              horizontal: BorderSide(color: Color(0xFFAAAAAA)),
                            ),
                          ),
                          child: Column(
                            children: [
                              _SaoLabeledField(
                                fieldKey: const Key('login_username_field'),
                                label: 'Username:',
                                controller: _usernameController,
                                enabled: !_submitting,
                                textInputAction: TextInputAction.next,
                                onSubmitted: _handleSubmit,
                              ),
                              const SizedBox(height: 20),
                              _SaoLabeledField(
                                fieldKey: const Key('login_password_field'),
                                label: 'Password:',
                                controller: _passwordController,
                                enabled: !_submitting,
                                obscureText: _obscurePassword,
                                textInputAction: TextInputAction.done,
                                onSubmitted: _handleSubmit,
                                suffix: GestureDetector(
                                  onTap: () {
                                    setState(
                                      () =>
                                          _obscurePassword = !_obscurePassword,
                                    );
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    child: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                      size: 16,
                                      color: _saoLabelColor,
                                    ),
                                  ),
                                ),
                              ),
                              if (_errorText case final error?) ...[
                                const SizedBox(height: 16),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Padding(
                                      padding: EdgeInsets.only(top: 1),
                                      child: Icon(
                                        Icons.error_outline_rounded,
                                        size: 16,
                                        color: Color(0xFFC62828),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        error,
                                        softWrap: true,
                                        style: const TextStyle(
                                          color: Color(0xFFC62828),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          height: 1.25,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        // 하단 O / X 버튼 바
                        Container(
                          height: 82,
                          color:
                              const Color(0xFFE6E6E6).withValues(alpha: 0.95),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              SaoRoundButton.confirm(
                                tooltip: '로그인',
                                loading: _submitting,
                                onTap: _handleSubmit,
                              ),
                              SaoRoundButton.cancel(
                                tooltip: '초기화',
                                onTap: _submitting ? null : _handleClear,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'PC와 동일한 이름·비밀번호로 로그인합니다 (6자 이상)',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: HudColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SaoLabeledField extends StatelessWidget {
  const _SaoLabeledField({
    required this.fieldKey,
    required this.label,
    required this.controller,
    required this.onSubmitted,
    required this.enabled,
    required this.textInputAction,
    this.obscureText = false,
    this.suffix,
  });

  final Key fieldKey;
  final String label;
  final TextEditingController controller;
  final VoidCallback onSubmitted;
  final bool enabled;
  final TextInputAction textInputAction;
  final bool obscureText;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 82, child: Text(label, style: _saoLabelStyle)),
        const SizedBox(width: 6),
        Expanded(
          child: Container(
            height: 34,
            decoration: BoxDecoration(
              color: const Color(0xFFD6D6D6),
              border: Border.all(color: const Color(0xFF6E6E6E)),
              boxShadow: const [
                BoxShadow(color: Colors.white54, offset: Offset(0, 1)),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: fieldKey,
                    controller: controller,
                    enabled: enabled,
                    obscureText: obscureText,
                    textInputAction: textInputAction,
                    onSubmitted: (_) => onSubmitted(),
                    cursorColor: _saoLabelColor,
                    style: const TextStyle(
                      color: Color(0xFF333333),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                    ),
                  ),
                ),
                ?suffix,
              ],
            ),
          ),
        ),
      ],
    );
  }
}
