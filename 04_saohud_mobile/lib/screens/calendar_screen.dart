import 'package:flutter/material.dart';

import '../models/daily_summary.dart';
import '../models/quest.dart';
import '../services/day_repository.dart';
import '../ui/hud_widgets.dart';
import '../ui/labels.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({
    super.key,
    required this.userId,
    required this.repository,
    required this.selectedDate,
    required this.onSelectDate,
    required this.onOpenDailyReport,
  });

  final String userId;
  final DayRepository repository;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<DateTime> onOpenDailyReport;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late int _year;
  late int _month;
  Map<String, DailySummary> _monthSummaries = const {};
  bool _loading = true;
  Object? _error;
  int _requestId = 0;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  bool get _isCurrentMonth => _year == _today.year && _month == _today.month;

  @override
  void initState() {
    super.initState();
    _year = widget.selectedDate.year;
    _month = widget.selectedDate.month;
    _loadMonth();
  }

  @override
  void didUpdateWidget(covariant CalendarScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _loadMonth();
    } else if (oldWidget.selectedDate.year != widget.selectedDate.year ||
        oldWidget.selectedDate.month != widget.selectedDate.month) {
      _year = widget.selectedDate.year;
      _month = widget.selectedDate.month;
      _loadMonth();
    }
  }

  Future<void> _loadMonth({bool showSpinner = true}) async {
    final reqId = ++_requestId;
    if (showSpinner && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final data = await widget.repository.fetchMonth(
        widget.userId,
        _year,
        _month,
      );
      if (!mounted || reqId != _requestId) return;
      setState(() {
        _monthSummaries = data;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || reqId != _requestId) return;
      setState(() {
        _monthSummaries = const {};
        _loading = false;
        _error = e;
      });
    }
  }

  void _shiftMonth(int delta) {
    final next = DateTime(_year, _month + delta, 1);
    final currentMonthStart = DateTime(_today.year, _today.month, 1);
    if (next.isAfter(currentMonthStart)) return;
    setState(() {
      _year = next.year;
      _month = next.month;
    });
    _loadMonth();
  }

  void _jumpToCurrentMonth() {
    setState(() {
      _year = _today.year;
      _month = _today.month;
    });
    widget.onSelectDate(_today);
    _loadMonth();
  }

  @override
  Widget build(BuildContext context) {
    final selectedKey = formatDayKey(widget.selectedDate);
    final selectedSummary = _monthSummaries[selectedKey];

    final recordedDays = _monthSummaries.length;
    final totalSeconds = _monthSummaries.values.fold<int>(
      0,
      (sum, item) => sum + item.totalSessionSeconds,
    );
    final totalSessions = _monthSummaries.values.fold<int>(
      0,
      (sum, item) => sum + item.sessionCount,
    );
    final clearedDays = _monthSummaries.values
        .where((item) => isAllQuestsCleared(item))
        .length;

    return RefreshIndicator(
      color: HudColors.cyan,
      backgroundColor: HudColors.surface,
      onRefresh: () => _loadMonth(showSpinner: false),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          _MonthHeaderBar(
            year: _year,
            month: _month,
            isCurrentMonth: _isCurrentMonth,
            onPrev: () => _shiftMonth(-1),
            onNext: _isCurrentMonth ? null : () => _shiftMonth(1),
            onJumpCurrent: _isCurrentMonth ? null : _jumpToCurrentMonth,
          ),
          const SizedBox(height: 12),
          _MonthSummaryPanel(
            recordedDays: recordedDays,
            totalSeconds: totalSeconds,
            totalSessions: totalSessions,
            clearedDays: clearedDays,
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 64),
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
                    '월간 기록을 불러오지 못했습니다',
                    style: TextStyle(
                      color: HudColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _error.toString(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: HudColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _loadMonth,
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
            _CalendarGridPanel(
              year: _year,
              month: _month,
              today: _today,
              selectedDate: widget.selectedDate,
              summaries: _monthSummaries,
              onTapDay: widget.onSelectDate,
            ),
            const SizedBox(height: 12),
            _SelectedDayPreviewCard(
              date: widget.selectedDate,
              summary: selectedSummary,
              onOpenReport: () => widget.onOpenDailyReport(widget.selectedDate),
            ),
          ],
        ],
      ),
    );
  }
}

class _MonthHeaderBar extends StatelessWidget {
  const _MonthHeaderBar({
    required this.year,
    required this.month,
    required this.isCurrentMonth,
    required this.onPrev,
    required this.onNext,
    required this.onJumpCurrent,
  });

  final int year;
  final int month;
  final bool isCurrentMonth;
  final VoidCallback onPrev;
  final VoidCallback? onNext;
  final VoidCallback? onJumpCurrent;

  @override
  Widget build(BuildContext context) {
    return HudPanel(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(
        children: [
          IconButton(
            tooltip: '이전 달',
            onPressed: onPrev,
            icon: const Icon(Icons.chevron_left, color: HudColors.cyan),
          ),
          Expanded(
            child: Center(
              child: Text(
                '$year년 $month월',
                style: const TextStyle(
                  color: HudColors.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          if (onJumpCurrent != null)
            TextButton(
              onPressed: onJumpCurrent,
              style: TextButton.styleFrom(
                foregroundColor: HudColors.cyan,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text(
                '이번 달',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          IconButton(
            tooltip: '다음 달',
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

class _MonthSummaryPanel extends StatelessWidget {
  const _MonthSummaryPanel({
    required this.recordedDays,
    required this.totalSeconds,
    required this.totalSessions,
    required this.clearedDays,
  });

  final int recordedDays;
  final int totalSeconds;
  final int totalSessions;
  final int clearedDays;

  @override
  Widget build(BuildContext context) {
    return HudPanel(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Row(
        children: [
          _MonthStatCell(label: '출석', value: '$recordedDays일'),
          _MonthStatCell(label: '누적 접속', value: formatDuration(totalSeconds)),
          _MonthStatCell(label: '세션', value: '$totalSessions회'),
          _MonthStatCell(
            label: '올클리어',
            value: '$clearedDays일',
            valueColor: HudColors.emerald,
          ),
        ],
      ),
    );
  }
}

class _MonthStatCell extends StatelessWidget {
  const _MonthStatCell({
    required this.label,
    required this.value,
    this.valueColor = HudColors.textPrimary,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Expanded(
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
            style: TextStyle(
              color: valueColor,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _CalendarGridPanel extends StatelessWidget {
  const _CalendarGridPanel({
    required this.year,
    required this.month,
    required this.today,
    required this.selectedDate,
    required this.summaries,
    required this.onTapDay,
  });

  final int year;
  final int month;
  final DateTime today;
  final DateTime selectedDate;
  final Map<String, DailySummary> summaries;
  final ValueChanged<DateTime> onTapDay;

  @override
  Widget build(BuildContext context) {
    const weekdayLabels = ['일', '월', '화', '수', '목', '금', '토'];
    final firstOfMonth = DateTime(year, month, 1);
    final leadingEmpty = firstOfMonth.weekday % 7; // Sunday = 0
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final totalCells = ((leadingEmpty + daysInMonth + 6) ~/ 7) * 7;

    return HudPanel(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Text(
                    weekdayLabels[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: i == 0
                          ? HudColors.rose.withValues(alpha: 0.85)
                          : i == 6
                              ? HudColors.cyan.withValues(alpha: 0.85)
                              : HudColors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: totalCells,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              childAspectRatio: 0.92,
            ),
            itemBuilder: (context, index) {
              final dayNum = index - leadingEmpty + 1;
              if (dayNum < 1 || dayNum > daysInMonth) {
                return const SizedBox.shrink();
              }

              final date = DateTime(year, month, dayNum);
              final isFuture = date.isAfter(today);
              final isSelected = isSameCalendarDay(date, selectedDate);
              final isToday = isSameCalendarDay(date, today);
              final dayKey = formatDayKey(date);
              final summary = summaries[dayKey];
              final hasRecord = summary != null;
              final cleared = isAllQuestsCleared(summary);

              final dotColor = cleared
                  ? HudColors.emerald
                  : hasRecord
                      ? HudColors.cyan
                      : Colors.transparent;

              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: isFuture ? null : () => onTapDay(date),
                child: Container(
                  decoration: BoxDecoration(
                    color: isSelected
                        ? HudColors.cyan.withValues(alpha: 0.2)
                        : hasRecord
                            ? HudColors.surfaceHighlight
                            : HudColors.background.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected
                          ? HudColors.cyan
                          : isToday
                              ? HudColors.cyan.withValues(alpha: 0.45)
                              : hasRecord
                                  ? HudColors.border
                                  : Colors.transparent,
                      width: isSelected ? 1.4 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$dayNum',
                        style: TextStyle(
                          color: isFuture
                              ? HudColors.textSecondary.withValues(alpha: 0.35)
                              : isSelected
                                  ? HudColors.cyan
                                  : HudColors.textPrimary,
                          fontSize: 13,
                          fontWeight: isSelected || hasRecord
                              ? FontWeight.w800
                              : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: dotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          const Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _LegendDot(color: HudColors.cyan, label: '기록 있음'),
              SizedBox(width: 14),
              _LegendDot(color: HudColors.emerald, label: '퀘스트 올클리어'),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            color: HudColors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _SelectedDayPreviewCard extends StatelessWidget {
  const _SelectedDayPreviewCard({
    required this.date,
    required this.summary,
    required this.onOpenReport,
  });

  final DateTime date;
  final DailySummary? summary;
  final VoidCallback onOpenReport;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final quests = buildDailyQuests(s);
    final clearedCount = quests.where((q) => q.isCompleted).length;

    return HudPanel(
      glow: s != null,
      accentColor: HudColors.cyan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  formatDayDisplay(date),
                  style: const TextStyle(
                    color: HudColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (s?.level != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: HudColors.cyan.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: HudColors.cyan.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    '레벨 ${s!.level}',
                    style: const TextStyle(
                      color: HudColors.cyan,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (s == null)
            const Text(
              '이 날 저장된 일일 리포트가 없습니다.',
              style: TextStyle(color: HudColors.textSecondary, fontSize: 13),
            )
          else ...[
            Text(
              '세션 ${s.sessionCount}회 · 접속 ${formatDuration(s.totalSessionSeconds)} · 퀘스트 $clearedCount/${quests.length}',
              style: const TextStyle(
                color: HudColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: onOpenReport,
              style: FilledButton.styleFrom(
                backgroundColor: HudColors.cyan,
                foregroundColor: HudColors.background,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text(
                '일일 리포트 상세 보기',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
