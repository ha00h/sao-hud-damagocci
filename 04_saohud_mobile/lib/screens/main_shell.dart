import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/day_repository.dart';
import '../ui/hud_widgets.dart';
import 'calendar_screen.dart';
import 'day_report_screen.dart';
import 'quest_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({
    super.key,
    required this.session,
    required this.repository,
    required this.onSignOut,
    this.initialDate,
  });

  final AuthSession session;
  final DayRepository repository;
  final Future<void> Function() onSignOut;
  final DateTime? initialDate;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;
  late DateTime _selectedDate;

  static const _tabTitles = ['일일 보기', '캘린더', '퀘스트'];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final base = widget.initialDate ?? DateTime(now.year, now.month, now.day);
    _selectedDate = DateTime(base.year, base.month, base.day);
  }

  void _handleSelectDate(DateTime date) {
    setState(() {
      _selectedDate = DateTime(date.year, date.month, date.day);
    });
  }

  void _openDailyReportFor(DateTime date) {
    setState(() {
      _selectedDate = DateTime(date.year, date.month, date.day);
      _currentIndex = 0;
    });
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: HudColors.surface,
        title: const Text(
          '로그아웃',
          style: TextStyle(
            color: HudColors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          '${widget.session.displayName} 계정에서 로그아웃할까요?',
          style: const TextStyle(color: HudColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: HudColors.rose,
              foregroundColor: Colors.white,
            ),
            child: const Text('로그아웃'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.onSignOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: HudColors.cyan,
                borderRadius: BorderRadius.circular(2),
                boxShadow: [
                  BoxShadow(
                    color: HudColors.cyan.withValues(alpha: 0.6),
                    blurRadius: 8,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              _tabTitles[_currentIndex],
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: _confirmSignOut,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: HudColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: HudColors.cyan.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.person_outline,
                      size: 16,
                      color: HudColors.cyan,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      widget.session.displayName,
                      style: const TextStyle(
                        color: HudColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _currentIndex,
        children: [
          DayReportScreen(
            userId: widget.session.uid,
            displayName: widget.session.displayName,
            repository: widget.repository,
            selectedDate: _selectedDate,
            onSelectDate: _handleSelectDate,
          ),
          CalendarScreen(
            userId: widget.session.uid,
            repository: widget.repository,
            selectedDate: _selectedDate,
            onSelectDate: _handleSelectDate,
            onOpenDailyReport: _openDailyReportFor,
          ),
          QuestScreen(
            userId: widget.session.uid,
            repository: widget.repository,
            selectedDate: _selectedDate,
            onSelectDate: _handleSelectDate,
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: HudColors.surface,
          border: Border(
            top: BorderSide(color: HudColors.border, width: 1),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          backgroundColor: HudColors.surface,
          indicatorColor: HudColors.cyan.withValues(alpha: 0.18),
          height: 66,
          onDestinationSelected: (index) {
            setState(() => _currentIndex = index);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard_rounded, color: HudColors.cyan),
              label: '일일 보기',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              selectedIcon:
                  Icon(Icons.calendar_month_rounded, color: HudColors.cyan),
              label: '캘린더',
            ),
            NavigationDestination(
              icon: Icon(Icons.emoji_events_outlined),
              selectedIcon:
                  Icon(Icons.emoji_events_rounded, color: HudColors.cyan),
              label: '퀘스트',
            ),
          ],
        ),
      ),
    );
  }
}
