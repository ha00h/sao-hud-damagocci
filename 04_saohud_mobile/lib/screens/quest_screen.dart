import 'package:flutter/material.dart';

import '../models/daily_summary.dart';
import '../models/quest.dart';
import '../services/day_repository.dart';
import '../ui/hud_widgets.dart';
import '../ui/labels.dart';

class QuestScreen extends StatefulWidget {
  const QuestScreen({
    super.key,
    required this.userId,
    required this.repository,
    required this.selectedDate,
    required this.onSelectDate,
  });

  final String userId;
  final DayRepository repository;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelectDate;

  @override
  State<QuestScreen> createState() => _QuestScreenState();
}

class _QuestScreenState extends State<QuestScreen> {
  DailySummary? _summary;
  QuestPlan? _selectedPlan;
  QuestPlan? _tomorrowPlan;
  bool _loading = true;
  Object? _error;
  int _requestId = 0;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime get _tomorrow => _today.add(const Duration(days: 1));

  bool get _isToday => isSameCalendarDay(widget.selectedDate, _today);

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant QuestScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId ||
        !isSameCalendarDay(oldWidget.selectedDate, widget.selectedDate)) {
      _loadData();
    }
  }

  Future<void> _loadData({bool showSpinner = true}) async {
    final reqId = ++_requestId;
    if (showSpinner && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final selectedKey = formatDayKey(widget.selectedDate);
      final tomorrowKey = formatDayKey(_tomorrow);

      final results = await Future.wait([
        widget.repository.fetchDay(widget.userId, selectedKey),
        widget.repository.fetchQuestPlan(widget.userId, selectedKey),
        widget.repository.fetchQuestPlan(widget.userId, tomorrowKey),
      ]);

      if (!mounted || reqId != _requestId) return;
      setState(() {
        _summary = results[0] as DailySummary?;
        _selectedPlan = results[1] as QuestPlan?;
        _tomorrowPlan = results[2] as QuestPlan?;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || reqId != _requestId) return;
      setState(() {
        _summary = null;
        _selectedPlan = null;
        _loading = false;
        _error = e;
      });
    }
  }

  void _shiftDay(int delta) {
    final next = widget.selectedDate.add(Duration(days: delta));
    if (next.isAfter(_today)) return;
    widget.onSelectDate(next);
  }

  Future<void> _openTomorrowQuestEditor() async {
    final level = _summary?.level ?? 1;
    final defaultTargets = defaultQuestTargetsForLevel(level);
    final initialTargets = Map<String, int>.from(defaultTargets);
    if (_tomorrowPlan != null) {
      initialTargets.addAll(_tomorrowPlan!.targets);
    }

    final savedPlan = await showModalBottomSheet<QuestPlan>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _TomorrowQuestEditorSheet(
        tomorrow: _tomorrow,
        userId: widget.userId,
        repository: widget.repository,
        initialTargets: initialTargets,
        defaultTargets: defaultTargets,
      ),
    );

    if (savedPlan == null || !mounted) return;
    setState(() => _tomorrowPlan = savedPlan);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${formatShortDayChip(savedPlan.day)} 내일 퀘스트가 저장되었습니다.',
        ),
        backgroundColor: HudColors.surfaceHighlight,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final quests = buildDailyQuests(
      _summary,
      customTargets: _selectedPlan?.targets,
    );
    final clearedCount = quests.where((q) => q.isCompleted).length;
    final totalCount = quests.length;
    final allCleared = totalCount > 0 && clearedCount == totalCount;
    final level = _summary?.level ?? 1;
    final tier = questTierForLevel(level);

    return RefreshIndicator(
      color: HudColors.cyan,
      backgroundColor: HudColors.surface,
      onRefresh: () => _loadData(showSpinner: false),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          _TomorrowQuestBanner(
            tomorrow: _tomorrow,
            tomorrowPlan: _tomorrowPlan,
            onConfigure: _openTomorrowQuestEditor,
          ),
          const SizedBox(height: 12),
          HudPanel(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Row(
              children: [
                IconButton(
                  tooltip: '이전 날짜',
                  onPressed: () => _shiftDay(-1),
                  icon: const Icon(Icons.chevron_left, color: HudColors.cyan),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      formatDayDisplay(widget.selectedDate),
                      style: const TextStyle(
                        color: HudColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                if (!_isToday)
                  TextButton(
                    onPressed: () => widget.onSelectDate(_today),
                    style: TextButton.styleFrom(
                      foregroundColor: HudColors.cyan,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text(
                      '오늘',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                IconButton(
                  tooltip: '다음 날짜',
                  onPressed: _isToday ? null : () => _shiftDay(1),
                  icon: Icon(
                    Icons.chevron_right,
                    color: _isToday
                        ? HudColors.textSecondary.withValues(alpha: 0.3)
                        : HudColors.cyan,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 72),
              child: Center(
                child: CircularProgressIndicator(color: HudColors.cyan),
              ),
            )
          else if (_error != null)
            HudPanel(
              accentColor: HudColors.rose,
              glow: true,
              child: Column(
                children: [
                  const Text(
                    '퀘스트 현황을 불러오지 못했습니다',
                    style: TextStyle(
                      color: HudColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _loadData,
                    style: FilledButton.styleFrom(
                      backgroundColor: HudColors.rose,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('다시 시도'),
                  ),
                ],
              ),
            )
          else ...[
            _QuestOverviewPanel(
              level: level,
              tier: tier,
              clearedCount: clearedCount,
              totalCount: totalCount,
              allCleared: allCleared,
              hasRecord: _summary != null,
              hasCustomPlan: _selectedPlan != null,
            ),
            const SizedBox(height: 12),
            HudPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HudSectionHeader(
                    title: '일일 퀘스트 목록',
                    icon: Icons.emoji_events_rounded,
                    accentColor: allCleared ? HudColors.emerald : HudColors.amber,
                    trailing: Text(
                      '$clearedCount / $totalCount 완료',
                      style: TextStyle(
                        color: allCleared ? HudColors.emerald : HudColors.amber,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (var i = 0; i < quests.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    _QuestTile(quest: quests[i]),
                  ],
                ],
              ),
            ),
            if (_summary == null) ...[
              const SizedBox(height: 12),
              const Text(
                '이 날 동기화된 기록이 없어 기본 목표(0회)로 표시됩니다.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: HudColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _TomorrowQuestBanner extends StatelessWidget {
  const _TomorrowQuestBanner({
    required this.tomorrow,
    required this.tomorrowPlan,
    required this.onConfigure,
  });

  final DateTime tomorrow;
  final QuestPlan? tomorrowPlan;
  final VoidCallback onConfigure;

  @override
  Widget build(BuildContext context) {
    final configured = tomorrowPlan != null;
    final accent = configured ? HudColors.emerald : HudColors.violet;
    final dayText = formatShortDayChip(formatDayKey(tomorrow));

    return HudPanel(
      glow: true,
      accentColor: accent,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: accent.withValues(alpha: 0.5)),
            ),
            child: Icon(
              configured ? Icons.event_available_rounded : Icons.tune_rounded,
              color: accent,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '내일 퀘스트 설정 ($dayText)',
                  style: const TextStyle(
                    color: HudColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  configured
                      ? '커스텀 목표가 예약되었습니다.'
                      : '내일 달성할 퀘스트 목표를 미리 정해보세요.',
                  style: const TextStyle(
                    color: HudColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: onConfigure,
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: HudColors.background,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              minimumSize: Size.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              configured ? '수정' : '설정',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _TomorrowQuestEditorSheet extends StatefulWidget {
  const _TomorrowQuestEditorSheet({
    required this.tomorrow,
    required this.userId,
    required this.repository,
    required this.initialTargets,
    required this.defaultTargets,
  });

  final DateTime tomorrow;
  final String userId;
  final DayRepository repository;
  final Map<String, int> initialTargets;
  final Map<String, int> defaultTargets;

  @override
  State<_TomorrowQuestEditorSheet> createState() =>
      _TomorrowQuestEditorSheetState();
}

class _TomorrowQuestEditorSheetState extends State<_TomorrowQuestEditorSheet> {
  late Map<String, int> _targets;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _targets = Map<String, int>.from(widget.initialTargets);
  }

  void _adjust(String actionId, int delta) {
    final current = _targets[actionId] ?? 1;
    final next = (current + delta).clamp(1, 20);
    setState(() => _targets[actionId] = next);
  }

  void _resetDefaults() {
    setState(() => _targets = Map<String, int>.from(widget.defaultTargets));
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final plan = QuestPlan(
        day: formatDayKey(widget.tomorrow),
        targets: Map<String, int>.from(_targets),
        updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
      );
      await widget.repository.saveQuestPlan(widget.userId, plan);
      if (!mounted) return;
      Navigator.of(context).pop(plan);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '저장에 실패했습니다: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: HudColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(
          top: BorderSide(color: HudColors.cyan, width: 1.2),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: HudColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '내일 퀘스트 목표 설정',
                          style: TextStyle(
                            color: HudColors.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          formatDayDisplay(widget.tomorrow),
                          style: const TextStyle(
                            color: HudColors.cyan,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _saving ? null : _resetDefaults,
                    style: TextButton.styleFrom(
                      foregroundColor: HudColors.textSecondary,
                    ),
                    child: const Text('기본값'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              for (final actionId in questActionOrder) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: HudColors.background.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: HudColors.border),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        actionIcon(actionId),
                        size: 18,
                        color: HudColors.cyan,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          actionLabel(actionId),
                          style: const TextStyle(
                            color: HudColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '${actionLabel(actionId)} 감소',
                        onPressed: _saving ? null : () => _adjust(actionId, -1),
                        icon: const Icon(Icons.remove_circle_outline),
                        color: HudColors.textSecondary,
                        visualDensity: VisualDensity.compact,
                      ),
                      SizedBox(
                        width: 40,
                        child: Text(
                          '${_targets[actionId] ?? 1}회',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: HudColors.cyan,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '${actionLabel(actionId)} 증가',
                        onPressed: _saving ? null : () => _adjust(actionId, 1),
                        icon: const Icon(Icons.add_circle_outline),
                        color: HudColors.cyan,
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(
                  _error!,
                  style: const TextStyle(color: HudColors.rose, fontSize: 12),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: HudColors.cyan,
                  foregroundColor: HudColors.background,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: HudColors.background,
                        ),
                      )
                    : const Text(
                        '내일 퀘스트 저장',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuestOverviewPanel extends StatelessWidget {
  const _QuestOverviewPanel({
    required this.level,
    required this.tier,
    required this.clearedCount,
    required this.totalCount,
    required this.allCleared,
    required this.hasRecord,
    required this.hasCustomPlan,
  });

  final int level;
  final int tier;
  final int clearedCount;
  final int totalCount;
  final bool allCleared;
  final bool hasRecord;
  final bool hasCustomPlan;

  @override
  Widget build(BuildContext context) {
    final ratio =
        totalCount <= 0 ? 0.0 : (clearedCount / totalCount).clamp(0.0, 1.0);
    final percent = (ratio * 100).round();
    final accent = allCleared ? HudColors.emerald : HudColors.amber;

    return HudPanel(
      glow: true,
      accentColor: accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: accent.withValues(alpha: 0.6)),
                ),
                child: Text(
                  allCleared
                      ? '오늘 퀘스트 올클리어!'
                      : hasCustomPlan
                          ? '커스텀 목표 적용'
                          : '레벨 $level · $tier레벨 구간',
                  style: TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                '$percent%',
                style: TextStyle(
                  color: accent,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 12,
            decoration: BoxDecoration(
              color: HudColors.background,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: HudColors.border),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: ratio,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [accent.withValues(alpha: 0.75), accent],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hasRecord
                ? '총 $totalCount개 중 $clearedCount개 달성 (음료 계열은 물 마시기에 합산)'
                : '데스크톱에서 활동이 기록되면 자동으로 진행도가 올라갑니다.',
            style: const TextStyle(
              color: HudColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuestTile extends StatelessWidget {
  const _QuestTile({required this.quest});

  final QuestProgress quest;

  @override
  Widget build(BuildContext context) {
    final completed = quest.isCompleted;
    final accent = completed ? HudColors.emerald : HudColors.cyan;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: HudColors.background.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: completed
              ? HudColors.emerald.withValues(alpha: 0.55)
              : HudColors.border,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: accent.withValues(alpha: 0.5)),
                ),
                child: Icon(
                  completed
                      ? Icons.check_circle_rounded
                      : actionIcon(quest.actionId),
                  size: 18,
                  color: accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      actionLabel(quest.actionId),
                      style: const TextStyle(
                        color: HudColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      completed ? '목표 달성 완료' : '${quest.remaining}회 남음',
                      style: TextStyle(
                        color: completed
                            ? HudColors.emerald
                            : HudColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${quest.current} / ${quest.target}',
                  style: TextStyle(
                    color: accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Container(
              height: 6,
              width: double.infinity,
              color: HudColors.surface,
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: quest.ratio,
                child: Container(color: accent),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
