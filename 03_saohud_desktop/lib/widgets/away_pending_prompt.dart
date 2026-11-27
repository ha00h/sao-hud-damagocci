import 'dart:async';

import 'package:flutter/material.dart';
import 'package:saohud_desktop/providers/away_pending_provider.dart';
import 'package:saohud_desktop/sao/sao_textures.dart';
import 'package:saohud_desktop/widgets/sao_round_button.dart';
import 'package:saohud_desktop/widgets/sao_window_frame.dart';

/// 자리 비움 soft 확인. 가운데 카드 + 카운트다운.
/// 확정/취소는 버튼으로 백엔드에 보내고, 시간 초과 확정은 백엔드 `away` 이벤트를 기다린다.
class AwayPendingPrompt extends StatefulWidget {
  const AwayPendingPrompt({
    super.key,
    required this.pending,
    required this.onConfirm,
    required this.onCancel,
  });

  final AwayPending pending;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  State<AwayPendingPrompt> createState() => _AwayPendingPromptState();
}

class _AwayPendingPromptState extends State<AwayPendingPrompt> {
  Timer? _ticker;
  var _acted = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _act(VoidCallback action) {
    if (_acted) return;
    _acted = true;
    action();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = widget.pending.remaining().inSeconds;
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.45),
      child: Center(
        child: Container(
          width: 300,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            color: const Color(0xFFF4F4F4),
            borderRadius: BorderRadius.circular(6),
            boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 12, offset: Offset(0, 3))],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.only(left: 8, bottom: 10),
                decoration: const BoxDecoration(
                  border: Border(
                    left: BorderSide(color: SaoColors.hover, width: 3),
                    bottom: BorderSide(color: saoWindowLine),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.directions_run, size: 18, color: saoWindowText),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '자리에 안 계신가요?',
                        style: TextStyle(color: saoWindowText, fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                seconds > 0 ? '$seconds초 후 자리 비움으로 확정됩니다' : '자리 비움으로 확정 중…',
                textAlign: TextAlign.center,
                style: const TextStyle(color: saoWindowSubText, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  SaoRoundButton.confirm(
                    tooltip: '자리 비움',
                    onTap: () => _act(widget.onConfirm),
                    size: 38,
                  ),
                  SaoRoundButton.cancel(
                    tooltip: '아니요',
                    onTap: () => _act(widget.onCancel),
                    size: 38,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
