import 'package:flutter/material.dart';
import 'package:saohud_desktop/hud/hud_window.dart';
import 'package:saohud_desktop/widgets/sao_round_button.dart';

const _labelColor = Color(0xFF5E5E5E);
const _labelStyle = TextStyle(
  color: _labelColor,
  fontSize: 16,
  fontWeight: FontWeight.w700,
  fontFamily: 'Avenir Next Condensed',
);

class LoginCredentials {
  const LoginCredentials({required this.username, required this.password});
  final String username;
  final String password;
}

/// SAO "Welcome" 로그인 다이얼로그 (Username + Password → Firebase Auth).
class LoginCard extends StatefulWidget {
  const LoginCard({super.key, required this.onSubmit, this.onCancel, this.initialId = '', this.error});

  final ValueChanged<LoginCredentials> onSubmit;
  final VoidCallback? onCancel;
  final String initialId;

  /// 직전 로그인이 실패한 이유. 버튼 위에 보여준다.
  final String? error;

  @override
  State<LoginCard> createState() => _LoginCardState();
}

class _LoginCardState extends State<LoginCard> {
  late final _idController = TextEditingController(text: widget.initialId);
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _idController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _submit() {
    final id = _idController.text.trim();
    final password = _passwordController.text;
    if (id.isEmpty) return;
    widget.onSubmit(LoginCredentials(username: id, password: password));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 300,
      margin: const EdgeInsets.all(12),
      decoration: const BoxDecoration(
        boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 12)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HudDragArea(
            child: Container(
              height: 72,
              alignment: Alignment.center,
              color: const Color(0xFFF2F2F2).withValues(alpha: 0.92),
              child: const Text('Welcome', style: TextStyle(
                color: _labelColor,
                fontSize: 26,
                fontWeight: FontWeight.w700,
                fontFamily: 'Avenir Next Condensed',
              )),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(10, 26, 16, 26),
            decoration: BoxDecoration(
              color: const Color(0xFFC4C4C4).withValues(alpha: 0.9),
              border: const Border.symmetric(horizontal: BorderSide(color: Color(0xFFAAAAAA))),
            ),
            child: Column(
              children: [
                _LabeledField(
                  label: 'Username:',
                  controller: _idController,
                  autofocus: true,
                  onSubmitted: _submit,
                ),
                const SizedBox(height: 22),
                _LabeledField(
                  label: 'Password:',
                  controller: _passwordController,
                  obscureText: true,
                  onSubmitted: _submit,
                ),
                if (widget.error case final error?) ...[
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(Icons.error_outline_rounded, size: 16, color: Color(0xFFC62828)),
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
          Container(
            height: 76,
            color: const Color(0xFFE6E6E6).withValues(alpha: 0.92),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                SaoRoundButton.confirm(tooltip: '로그인', onTap: _submit),
                SaoRoundButton.cancel(tooltip: '종료', onTap: widget.onCancel),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({
    required this.label,
    required this.controller,
    required this.onSubmitted,
    this.autofocus = false,
    this.obscureText = false,
  });

  final String label;
  final TextEditingController controller;
  final VoidCallback onSubmitted;
  final bool autofocus;
  final bool obscureText;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 78, child: Text(label, style: _labelStyle)),
        const SizedBox(width: 6),
        Expanded(
          child: Container(
            height: 22,
            decoration: BoxDecoration(
              color: const Color(0xFFD6D6D6),
              border: Border.all(color: const Color(0xFF6E6E6E)),
              boxShadow: const [BoxShadow(color: Colors.white54, offset: Offset(0, 1))],
            ),
            child: TextField(
              controller: controller,
              autofocus: autofocus,
              obscureText: obscureText,
              onSubmitted: (_) => onSubmitted(),
              cursorColor: _labelColor,
              cursorHeight: 14,
              style: const TextStyle(color: Color(0xFF333333), fontSize: 13),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
