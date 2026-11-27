import 'package:flutter/material.dart';
import 'package:saohud_desktop/config/inventory_items.dart';
import 'package:saohud_desktop/config/market_items.dart';
import 'package:saohud_desktop/config/quest_table.dart';
import 'package:saohud_desktop/hud/hud_window.dart';
import 'package:saohud_desktop/models/hud_action.dart';
import 'package:saohud_desktop/sao/sao_textures.dart';
import 'package:saohud_desktop/services/sound_service.dart';
import 'package:saohud_desktop/widgets/sao_round_button.dart';
import 'package:saohud_desktop/widgets/sao_window_frame.dart';
import 'package:url_launcher/url_launcher.dart';

String _clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

// ───────────────────────── 인벤토리 ─────────────────────────

/// 인벤토리 칸 하나. [icon]이 null이면 빈 칸.
class InventorySlot {
  const InventorySlot({this.icon, this.label, this.count, this.onTap});

  final Widget? icon;
  final String? label;
  final int? count;
  final VoidCallback? onTap;
}

/// 1행 5열 인벤토리. 칸 내용은 [inventoryItems]에서 채운다.
class InventoryPanel extends StatelessWidget {
  const InventoryPanel({super.key, required this.snapshot, required this.onOpenItem});

  static const columns = 5;

  final HudSnapshot snapshot;

  /// 창을 여는 아이템(손거울·심층안 등)을 눌렀을 때.
  final ValueChanged<HudWindowKind> onOpenItem;

  List<InventorySlot> get slots => [
        for (final item in inventoryItems)
          InventorySlot(
            icon: item.icon,
            label: item.label,
            count: item.countOf == null ? null : snapshot.countAny(item.countOf!().toSet()),
            onTap: item.window == null ? null : () => onOpenItem(item.window!),
          ),
      ];

  @override
  Widget build(BuildContext context) {
    final filled = slots;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < columns; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          _InventoryCell(slot: i < filled.length ? filled[i] : const InventorySlot()),
        ],
      ],
    );
  }
}

class _InventoryCell extends StatefulWidget {
  const _InventoryCell({required this.slot});

  final InventorySlot slot;

  @override
  State<_InventoryCell> createState() => _InventoryCellState();
}

class _InventoryCellState extends State<_InventoryCell> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final slot = widget.slot;
    final active = _hover && slot.onTap != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MouseRegion(
          cursor: slot.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            onTap: SaoSounds.withClick(slot.onTap),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: slot.icon == null ? const Color(0xFFE4E4E4) : Colors.white,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: active ? SaoColors.hover : saoWindowLine, width: active ? 2 : 1),
              ),
              child: Stack(
                children: [
                  if (slot.icon != null) Center(child: slot.icon),
                  if (slot.count != null)
                    Positioned(
                      right: 4,
                      bottom: 2,
                      child: Text(
                        '×${slot.count}',
                        style: const TextStyle(color: saoWindowText, fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 14,
          child: Text(slot.label ?? '', style: const TextStyle(color: saoWindowSubText, fontSize: 11)),
        ),
      ],
    );
  }
}

// ───────────────────────── 스킬 ─────────────────────────

/// 분석 동작 목록: 아이콘 · 이름 · 사용 토글.
class SkillsPanel extends StatelessWidget {
  const SkillsPanel({super.key, required this.snapshot, required this.onToggle});

  final HudSnapshot snapshot;
  final void Function(HudAction action, bool enabled) onToggle;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final action in HudAction.skills) ...[
          if (action != HudAction.skills.first) const Divider(height: 1, color: saoWindowLine),
          _SkillRow(
            action: action,
            enabled: !snapshot.disabledSkills.contains(action),
            onChanged: (enabled) => onToggle(action, enabled),
          ),
        ],
      ],
    );
  }
}

class _SkillRow extends StatelessWidget {
  const _SkillRow({required this.action, required this.enabled, required this.onChanged});

  final HudAction action;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: Row(
        children: [
          SaoIconBadge(icon: action.badgeIcon, color: enabled ? SaoColors.hover : const Color(0xFFBDBDBD)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              action.label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: enabled ? saoWindowText : saoWindowSubText, fontSize: 13),
            ),
          ),
          Switch(
            value: enabled,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: SaoColors.hover,
            inactiveThumbColor: Colors.white,
            inactiveTrackColor: const Color(0xFFCCCCCC),
            trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── 퀘스트 ─────────────────────────

/// 레벨별 목표 횟수와 달성 횟수.
class QuestPanel extends StatelessWidget {
  const QuestPanel({super.key, required this.snapshot});

  final HudSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final targets = questTargetsFor(snapshot.level);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Lv.${snapshot.level} 일일 퀘스트', style: const TextStyle(color: saoWindowSubText, fontSize: 12)),
        const SizedBox(height: 6),
        for (final MapEntry(key: action, value: target) in targets.entries)
          _QuestRow(
            action: action,
            done: action == HudAction.drinkWater
                ? snapshot.countAny(HudAction.drinkActions)
                : snapshot.count(action),
            target: target,
            enabled: !snapshot.disabledSkills.contains(action),
          ),
      ],
    );
  }
}

class _QuestRow extends StatelessWidget {
  const _QuestRow({required this.action, required this.done, required this.target, required this.enabled});

  final HudAction action;
  final int done;
  final int target;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final complete = done >= target;
    final color = complete ? const Color(0xFF2E9E3E) : SaoColors.hover;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            SaoIconBadge(icon: action.badgeIcon, size: 22, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    enabled ? action.label : '${action.label} (사용 안 함)',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: saoWindowText, fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: (done / target).clamp(0.0, 1.0),
                      minHeight: 5,
                      color: color,
                      backgroundColor: const Color(0xFFDDDDDD),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 48,
              child: Text(
                '$done / $target',
                textAlign: TextAlign.right,
                style: TextStyle(color: complete ? color : saoWindowText, fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── 리포트 ─────────────────────────

/// 이벤트를 "OO 님이 ~. (HH:mm:ss)" 문장으로 시간순 나열.
class ReportPanel extends StatefulWidget {
  const ReportPanel({super.key, required this.snapshot});

  final HudSnapshot snapshot;

  static String line(String userId, HudEvent event) =>
      '$userId 님이 ${event.action.reportPhrase}. (${_clock(event.at)})';

  @override
  State<ReportPanel> createState() => _ReportPanelState();
}

class _ReportPanelState extends State<ReportPanel> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(ReportPanel old) {
    super.didUpdateWidget(old);
    if (widget.snapshot.events.length != old.snapshot.events.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final events = widget.snapshot.events;
    final userId = widget.snapshot.userId ?? '';
    return SizedBox(
      height: 280,
      child: events.isEmpty
          ? const Center(
              child: Text('아직 기록된 이벤트가 없습니다.', style: TextStyle(color: saoWindowSubText, fontSize: 12)),
            )
          : SelectionArea(
              child: ListView.builder(
                controller: _scroll,
                itemCount: events.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    ReportPanel.line(userId, events[i]),
                    style: const TextStyle(color: saoWindowText, fontSize: 12, height: 1.4),
                  ),
                ),
              ),
            ),
    );
  }
}

// ───────────────────────── 마켓 ─────────────────────────

Future<void> openMarketLink(MarketItem item) async {
  if (!item.hasLink) {
    debugPrint('Market link not set: ${item.id}');
    return;
  }
  final uri = Uri.tryParse(item.url.trim());
  if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
    debugPrint('Market link invalid: ${item.url}');
    return;
  }
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok) debugPrint('Market link failed to open: $uri');
}

class MarketPanel extends StatelessWidget {
  const MarketPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < marketItems.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: saoWindowLine),
          _MarketRow(item: marketItems[i], onTap: () => openMarketLink(marketItems[i])),
        ],
        const SizedBox(height: 10),
        const Text(
          marketPartnersNotice,
          style: TextStyle(color: saoWindowSubText, fontSize: 10, height: 1.35),
        ),
      ],
    );
  }
}

/// 섭취 횟수 임계값에 도달했을 때 HP 바 아래에 뜨는 주문 확인.
class MarketOrderPrompt extends StatelessWidget {
  const MarketOrderPrompt({
    super.key,
    required this.item,
    required this.onConfirm,
    required this.onCancel,
  });

  final MarketItem item;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 280,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F4F4),
        borderRadius: BorderRadius.circular(6),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10, offset: Offset(0, 2))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.only(left: 8, bottom: 8),
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: SaoColors.hover, width: 3),
                bottom: BorderSide(color: saoWindowLine),
              ),
            ),
            child: Row(
              children: [
                SizedBox(width: 28, height: 28, child: Center(child: item.icon)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${item.label}를 주문하시겠습니까?',
                    style: const TextStyle(color: saoWindowText, fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              SaoRoundButton.confirm(tooltip: '주문', onTap: onConfirm, size: 36),
              SaoRoundButton.cancel(tooltip: '닫기', onTap: onCancel, size: 36),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            marketPartnersNotice,
            style: TextStyle(color: saoWindowSubText, fontSize: 9, height: 1.35),
          ),
        ],
      ),
    );
  }
}

class _MarketRow extends StatefulWidget {
  const _MarketRow({required this.item, required this.onTap});

  final MarketItem item;
  final VoidCallback onTap;

  @override
  State<_MarketRow> createState() => _MarketRowState();
}

class _MarketRowState extends State<_MarketRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final ready = widget.item.hasLink;
    return MouseRegion(
      cursor: ready ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: ready ? SaoSounds.withClick(widget.onTap) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          color: _hover && ready ? SaoColors.hover.withValues(alpha: 0.12) : Colors.transparent,
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: _hover && ready ? SaoColors.hover : saoWindowLine,
                    width: _hover && ready ? 2 : 1,
                  ),
                ),
                child: Center(child: widget.item.icon),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.item.label,
                      style: const TextStyle(
                        color: saoWindowText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ready ? '구매 페이지 열기' : '링크 준비 중',
                      style: const TextStyle(color: saoWindowSubText, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.open_in_new,
                size: 16,
                color: ready && _hover ? SaoColors.hover : saoWindowSubText,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── 종료 ─────────────────────────

class LogoutPanel extends StatelessWidget {
  const LogoutPanel({super.key, required this.onConfirm, required this.onCancel});

  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 6, bottom: 18),
          child: Text('종료하시겠습니까?', style: TextStyle(color: saoWindowText, fontSize: 14)),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            SaoRoundButton.confirm(tooltip: '확인', onTap: onConfirm, size: 38),
            SaoRoundButton.cancel(tooltip: '취소', onTap: onCancel, size: 38),
          ],
        ),
      ],
    );
  }
}
