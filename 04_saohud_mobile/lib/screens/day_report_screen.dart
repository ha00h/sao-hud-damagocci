import 'package:flutter/material.dart';

import '../models/daily_summary.dart';
import '../services/day_repository.dart';
import '../ui/hud_widgets.dart';
import '../ui/labels.dart';

class DayReportScreen extends StatefulWidget {
  const DayReportScreen({
    super.key,
    required this.userId,
    this.displayName,
    required this.repository,
    required this.selectedDate,
    required this.onSelectDate,
  });

  final String userId;
  final String? displayName;
  final DayRepository repository;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelectDate;

  @override
  State<DayReportScreen> createState() => _DayReportScreenState();
}

class _DayReportScreenState extends State<DayReportScreen> {
  DailySummary? _summary;
  List<String> _recentDays = const [];
  bool _loading = true;
  Object? _error;
  int _requestId = 0;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  bool get _isToday => isSameCalendarDay(widget.selectedDate, _today);

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  @override
  void didUpdateWidget(covariant DayReportScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _loadInitial();
    } else if (!isSameCalendarDay(oldWidget.selectedDate, widget.selectedDate)) {
      _loadDay();
    }
  }

  Future<void> _loadInitial() async {
    await Future.wait([
      _loadDay(),
      _loadRecentDays(),
    ]);
  }

  Future<void> _loadRecentDays() async {
    try {
      final days = await widget.repository.fetchRecentDays(
        widget.userId,
        limit: 14,
      );
      if (!mounted) return;
      setState(() => _recentDays = days);
    } catch (_) {
      // Recent day chips are optional; keep screen usable if query fails.
    }
  }

  Future<void> _loadDay({bool showSpinner = true}) async {
    final reqId = ++_requestId;
    if (showSpinner && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final dayKey = formatDayKey(widget.selectedDate);
      final result = await widget.repository.fetchDay(widget.userId, dayKey);
      if (!mounted || reqId != _requestId) return;
      setState(() {
        _summary = result;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || reqId != _requestId) return;
      setState(() {
        _summary = null;
        _loading = false;
        _error = e;
      });
    }
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      _loadDay(showSpinner: false),
      _loadRecentDays(),
    ]);
  }

  void _selectDate(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    if (normalized.isAfter(_today)) return;
    if (isSameCalendarDay(normalized, widget.selectedDate)) return;
    widget.onSelectDate(normalized);
  }

  void _shiftDay(int delta) {
    _selectDate(widget.selectedDate.add(Duration(days: delta)));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: widget.selectedDate,
      firstDate: DateTime(2024, 1, 1),
      lastDate: _today,
    );
    if (picked == null) return;
    _selectDate(picked);
  }

  @override
  Widget build(BuildContext context) {
    final selectedKey = formatDayKey(widget.selectedDate);

    return RefreshIndicator(
      color: HudColors.cyan,
      backgroundColor: HudColors.surface,
      onRefresh: _refreshAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          _HudDateBar(
            date: widget.selectedDate,
            isToday: _isToday,
            onPrev: () => _shiftDay(-1),
            onNext: _isToday ? null : () => _shiftDay(1),
            onPickDate: _pickDate,
            onJumpToday: _isToday ? null : () => _selectDate(_today),
          ),
          if (_recentDays.isNotEmpty) ...[
            const SizedBox(height: 10),
            _RecentDaysStrip(
              days: _recentDays,
              selectedDayKey: selectedKey,
              onSelectDay: (dayKey) {
                final parsed = parseDayKey(dayKey);
                if (parsed != null) _selectDate(parsed);
              },
            ),
          ],
          const SizedBox(height: 14),
          if (_loading)
            const _LoadingSection()
          else if (_error != null)
            _ErrorSection(
              error: _error!,
              onRetry: () => _loadDay(),
            )
          else if (_summary == null)
            _EmptyDaySection(dayKey: selectedKey)
          else
            _SummaryContent(
              summary: _summary!,
              displayName: widget.displayName,
            ),
        ],
      ),
    );
  }
}

class _HudDateBar extends StatelessWidget {
  const _HudDateBar({
    required this.date,
    required this.isToday,
    required this.onPrev,
    required this.onNext,
    required this.onPickDate,
    required this.onJumpToday,
  });

  final DateTime date;
  final bool isToday;
  final VoidCallback onPrev;
  final VoidCallback? onNext;
  final VoidCallback onPickDate;
  final VoidCallback? onJumpToday;

  @override
  Widget build(BuildContext context) {
    return HudPanel(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(
        children: [
          IconButton(
            tooltip: '이전 날짜',
            onPressed: onPrev,
            icon: const Icon(Icons.chevron_left, color: HudColors.cyan),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onPickDate,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      formatDayDisplay(date),
                      style: const TextStyle(
                        color: HudColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (isToday) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: HudColors.cyan.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: HudColors.cyan.withValues(alpha: 0.5),
                          ),
                        ),
                        child: const Text(
                          '오늘',
                          style: TextStyle(
                            color: HudColors.cyan,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (onJumpToday != null)
            TextButton(
              onPressed: onJumpToday,
              style: TextButton.styleFrom(
                foregroundColor: HudColors.cyan,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(44, 36),
              ),
              child: const Text(
                '오늘',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          IconButton(
            tooltip: '다음 날짜',
            onPressed: onNext,
            icon: Icon(
              Icons.chevron_right,
              color: onNext == null
                  ? HudColors.textSecondary.withValues(alpha: 0.3)
                  : HudColors.cyan,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentDaysStrip extends StatelessWidget {
  const _RecentDaysStrip({
    required this.days,
    required this.selectedDayKey,
    required this.onSelectDay,
  });

  final List<String> days;
  final String selectedDayKey;
  final ValueChanged<String> onSelectDay;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: days.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final dayKey = days[index];
          final selected = dayKey == selectedDayKey;
          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => onSelectDay(dayKey),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? HudColors.cyan.withValues(alpha: 0.18)
                    : HudColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected ? HudColors.cyan : HudColors.border,
                  width: selected ? 1.2 : 1,
                ),
              ),
              child: Text(
                formatShortDayChip(dayKey),
                style: TextStyle(
                  color: selected ? HudColors.cyan : HudColors.textSecondary,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LoadingSection extends StatelessWidget {
  const _LoadingSection();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 84),
      child: Center(
        child: CircularProgressIndicator(color: HudColors.cyan),
      ),
    );
  }
}

class _ErrorSection extends StatelessWidget {
  const _ErrorSection({
    required this.error,
    required this.onRetry,
  });

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return HudPanel(
      accentColor: HudColors.rose,
      glow: true,
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 40,
            color: HudColors.rose,
          ),
          const SizedBox(height: 12),
          const Text(
            '리포트를 불러오지 못했습니다',
            style: TextStyle(
              color: HudColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            error.toString(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: HudColors.textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: onRetry,
            style: FilledButton.styleFrom(
              backgroundColor: HudColors.rose,
              foregroundColor: Colors.white,
            ),
            child: const Text('다시 시도'),
          ),
        ],
      ),
    );
  }
}

class _EmptyDaySection extends StatelessWidget {
  const _EmptyDaySection({required this.dayKey});

  final String dayKey;

  @override
  Widget build(BuildContext context) {
    return HudPanel(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      child: Column(
        children: [
          Icon(
            Icons.hourglass_empty_rounded,
            size: 42,
            color: HudColors.textSecondary.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 12),
          const Text(
            '이 날 기록이 없습니다',
            style: TextStyle(
              color: HudColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$dayKey 기록이 아직 동기화되지 않았습니다.\n아래로 당겨 새로고침해 보세요.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: HudColors.textSecondary,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryContent extends StatelessWidget {
  const _SummaryContent({
    required this.summary,
    this.displayName,
  });

  final DailySummary summary;
  final String? displayName;

  @override
  Widget build(BuildContext context) {
    final topEvents = summary.topEvents(limit: 8);
    final topStatuses = summary.topStatuses(limit: 8);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PlayerStatusPanel(
          summary: summary,
          displayName: displayName,
        ),
        const SizedBox(height: 12),
        _StatsPanel(stats: summary.lastStats),
        const SizedBox(height: 12),
        _RankedHudPanel(
          title: '주요 활동',
          icon: Icons.bolt_rounded,
          accentColor: HudColors.cyan,
          emptyText: '기록된 활동이 없습니다.',
          items: [
            for (final entry in topEvents)
              _RankedItem(
                label: actionLabel(entry.key),
                valueText: '${entry.value}회',
                rawValue: entry.value,
                icon: actionIcon(entry.key),
              ),
          ],
        ),
        const SizedBox(height: 12),
        _RankedHudPanel(
          title: '상태이상',
          icon: Icons.monitor_heart_outlined,
          accentColor: HudColors.amber,
          emptyText: '기록된 상태이상이 없습니다.',
          items: [
            for (final entry in topStatuses)
              _RankedItem(
                label: statusLabel(entry.key),
                valueText: formatDuration(entry.value),
                rawValue: entry.value,
                icon: statusIcon(entry.key),
                color: statusColor(entry.key),
              ),
          ],
        ),
        const SizedBox(height: 18),
        _FooterInfo(summary: summary),
      ],
    );
  }
}

class _PlayerStatusPanel extends StatelessWidget {
  const _PlayerStatusPanel({
    required this.summary,
    this.displayName,
  });

  final DailySummary summary;
  final String? displayName;

  @override
  Widget build(BuildContext context) {
    final hasRange = summary.firstAt != null && summary.lastAt != null;
    final shownName =
        (displayName != null && displayName!.trim().isNotEmpty)
            ? displayName!.trim()
            : summary.userId;

    return HudPanel(
      glow: true,
      accentColor: HudColors.cyan,
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      HudColors.cyan.withValues(alpha: 0.22),
                      HudColors.violet.withValues(alpha: 0.14),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: HudColors.cyan.withValues(alpha: 0.65),
                  ),
                ),
                child: Column(
                  children: [
                    const Text(
                      '레벨',
                      style: TextStyle(
                        color: HudColors.cyan,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      summary.level != null ? '${summary.level}' : '-',
                      style: const TextStyle(
                        color: HudColors.textPrimary,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shownName,
                      style: const TextStyle(
                        color: HudColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      hasRange
                          ? '활동 구간 ${formatSyncTime(summary.firstAt)} ~ ${formatSyncTime(summary.lastAt)}'
                          : '하루 책상 활동 요약',
                      style: const TextStyle(
                        color: HudColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MetricTile(
                  label: '세션',
                  value: '${summary.sessionCount}회',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MetricTile(
                  label: '접속 시간',
                  value: formatDuration(summary.totalSessionSeconds),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MetricTile(
                  label: '자리비움',
                  value: formatDuration(summary.awaySeconds),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: HudColors.background.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: HudColors.border),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: const TextStyle(
              color: HudColors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: HudColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatsPanel extends StatelessWidget {
  const _StatsPanel({required this.stats});

  final StatsSnapshot? stats;

  @override
  Widget build(BuildContext context) {
    final s = stats;

    return HudPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const HudSectionHeader(
            title: '능력치',
            icon: Icons.shield_outlined,
            accentColor: HudColors.emerald,
          ),
          const SizedBox(height: 14),
          if (s == null || s.isEmpty)
            const Text(
              '저장된 능력치 기록이 없습니다.',
              style: TextStyle(color: HudColors.textSecondary),
            )
          else ...[
            _HudGaugeRow(
              label: 'HP',
              value: s.hp,
              maxValue: 200,
              color: HudColors.emerald,
            ),
            const SizedBox(height: 12),
            _HudGaugeRow(
              label: 'SP',
              value: s.sp,
              maxValue: 100,
              color: HudColors.amber,
            ),
            const SizedBox(height: 12),
            _HudGaugeRow(
              label: 'MP',
              value: s.mp,
              maxValue: 100,
              color: HudColors.cyan,
            ),
            const SizedBox(height: 12),
            _HudGaugeRow(
              label: '피로도',
              value: s.fatigue,
              maxValue: 100,
              color: HudColors.rose,
            ),
          ],
        ],
      ),
    );
  }
}

class _HudGaugeRow extends StatelessWidget {
  const _HudGaugeRow({
    required this.label,
    required this.value,
    required this.maxValue,
    required this.color,
  });

  final String label;
  final double? value;
  final double maxValue;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final normalized =
        value == null ? 0.0 : (value! / maxValue).clamp(0.0, 1.0);
    final display = value == null ? '-' : '${value!.round()}';
    final maxDisplay = maxValue.round();

    return Row(
      children: [
        SizedBox(
          width: 48,
          child: Text(
            label,
            style: const TextStyle(
              color: HudColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: Container(
            height: 12,
            decoration: BoxDecoration(
              color: HudColors.background,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: HudColors.border),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: normalized,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        color.withValues(alpha: 0.75),
                        color,
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.55),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 54,
          child: Text(
            value == null ? '-' : '$display/$maxDisplay',
            textAlign: TextAlign.right,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}

class _RankedItem {
  const _RankedItem({
    required this.label,
    required this.valueText,
    required this.rawValue,
    required this.icon,
    this.color,
  });

  final String label;
  final String valueText;
  final int rawValue;
  final IconData icon;
  final Color? color;
}

class _RankedHudPanel extends StatelessWidget {
  const _RankedHudPanel({
    required this.title,
    required this.icon,
    required this.accentColor,
    required this.emptyText,
    required this.items,
  });

  final String title;
  final IconData icon;
  final Color accentColor;
  final String emptyText;
  final List<_RankedItem> items;

  @override
  Widget build(BuildContext context) {
    final maxVal = items.isEmpty ? 1 : items.first.rawValue.clamp(1, 1 << 30);

    return HudPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HudSectionHeader(
            title: title,
            icon: icon,
            accentColor: accentColor,
          ),
          const SizedBox(height: 14),
          if (items.isEmpty)
            Text(
              emptyText,
              style: const TextStyle(color: HudColors.textSecondary),
            )
          else
            Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _RankedHudRow(
                    rank: i + 1,
                    item: items[i],
                    ratio: (items[i].rawValue / maxVal).clamp(0.0, 1.0),
                    accentColor: accentColor,
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _RankedHudRow extends StatelessWidget {
  const _RankedHudRow({
    required this.rank,
    required this.item,
    required this.ratio,
    required this.accentColor,
  });

  final int rank;
  final _RankedItem item;
  final double ratio;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final rowColor = item.color ?? accentColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: rowColor.withValues(alpha: rank == 1 ? 0.22 : 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: rowColor.withValues(alpha: rank == 1 ? 0.65 : 0.35),
                ),
              ),
              child: Icon(
                item.icon,
                size: 16,
                color: rowColor,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                item.label,
                style: const TextStyle(
                  color: HudColors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              item.valueText,
              style: TextStyle(
                color: rank == 1 ? rowColor : HudColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: Container(
            height: 4,
            width: double.infinity,
            color: HudColors.background,
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: ratio,
              child: Container(
                color: rowColor.withValues(alpha: rank == 1 ? 0.85 : 0.5),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FooterInfo extends StatelessWidget {
  const _FooterInfo({required this.summary});

  final DailySummary summary;

  @override
  Widget build(BuildContext context) {
    final syncText = formatSyncTime(summary.updatedAt);
    return Text(
      '데스크톱 동기화 · $syncText',
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: HudColors.textSecondary,
        fontSize: 12,
      ),
    );
  }
}
