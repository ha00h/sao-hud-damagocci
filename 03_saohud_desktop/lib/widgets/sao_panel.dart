import 'package:flutter/material.dart';
import 'package:saohud_desktop/models/hud_action.dart';
import 'package:saohud_desktop/widgets/sao_round_button.dart';

const _panelText = Color(0xFF555555);
const _panelSubText = Color(0xFF999999);

/// SAO 메뉴의 흰 정보 패널.
class SaoPanel extends StatelessWidget {
  const SaoPanel({super.key, required this.title, required this.child, this.width = 260});

  final String title;
  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      margin: const EdgeInsets.all(6),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F4F4),
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: const TextStyle(color: _panelText, fontSize: 13, fontWeight: FontWeight.w600)),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, thickness: 1, color: Color(0xFF888888)),
          ),
          child,
        ],
      ),
    );
  }
}

class SaoPanelMessage extends StatelessWidget {
  const SaoPanelMessage(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(message, textAlign: TextAlign.center, style: const TextStyle(color: _panelSubText, fontSize: 12)),
    );
  }
}

/// 확인/취소 버튼이 있는 질문 패널.
class SaoConfirmPanel extends StatelessWidget {
  const SaoConfirmPanel({
    super.key,
    required this.title,
    required this.message,
    required this.onConfirm,
    required this.onCancel,
  });

  final String title;
  final String message;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return SaoPanel(
      title: title,
      width: 220,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 16),
            child: Text(message, style: const TextStyle(color: _panelText, fontSize: 13)),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              SaoRoundButton.confirm(tooltip: '확인', onTap: onConfirm, size: 36),
              SaoRoundButton.cancel(tooltip: '취소', onTap: onCancel, size: 36),
            ],
          ),
        ],
      ),
    );
  }
}

/// 최신순 동작 기록 목록.
class HudEventList extends StatelessWidget {
  const HudEventList({super.key, required this.events, required this.emptyMessage});

  final List<HudEvent> events;
  final String emptyMessage;

  static String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) return SaoPanelMessage(emptyMessage);

    final latestFirst = events.reversed.toList();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 220),
      child: ListView.separated(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: latestFirst.length,
        separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFDDDDDD)),
        itemBuilder: (context, i) {
          final event = latestFirst[i];
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Text(_time(event.at), style: const TextStyle(color: _panelSubText, fontSize: 11)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(event.action.label, style: const TextStyle(color: _panelText, fontSize: 12)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}