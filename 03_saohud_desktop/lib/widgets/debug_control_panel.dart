import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/models/hud_action.dart';
import 'package:saohud_desktop/providers/hud_providers.dart';
import 'package:saohud_desktop/providers/record_provider.dart';
import 'package:saohud_desktop/providers/stats_provider.dart';

class DebugControlPanel extends ConsumerWidget {
  const DebugControlPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(statsProvider);
    final notifier = ref.read(statsProvider.notifier);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF151824).withValues(alpha: 0.92),
        border: Border.all(color: Colors.white24),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'DEBUG CONTROLLER',
                style: TextStyle(color: Color(0xFF00ffff), fontSize: 12),
              ),
              Icon(Icons.settings, color: Color(0xFF00ffff), size: 16),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildSliderPicker('HP', stats.hp, notifier.updateHp, Colors.green, max: SAOStats.maxHp),
              const SizedBox(width: 8),
              _buildSliderPicker('SP', stats.sp, notifier.updateSp, Colors.blue, max: SAOStats.maxSp),
              const SizedBox(width: 8),
              _buildSliderPicker('MP', stats.mp, notifier.updateMp, const Color(0xFFFF00FF), max: SAOStats.maxMp),
              const SizedBox(width: 8),
              _buildSliderPicker('피로도', stats.fatigue, notifier.updateFatigue, Colors.purple, max: SAOStats.maxFatigue),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final action in HudAction.skills) _buildEventButton(ref, action),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSliderPicker(
    String label,
    double value,
    ValueChanged<double> onChanged,
    Color color, {
    double max = 100,
  }) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10)),
          Slider(
            value: value.clamp(0, max),
            min: 0,
            max: max,
            onChanged: onChanged,
            activeColor: color,
            inactiveColor: color.withValues(alpha: 0.3),
          ),
        ],
      ),
    );
  }

  Widget _buildEventButton(WidgetRef ref, HudAction action) {
    return OutlinedButton(
      onPressed: () => ref.read(hudControllerProvider).perform(action.id, source: EventSource.debug),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: const Color(0xFF222232).withValues(alpha: 0.8),
        side: const BorderSide(color: Color(0xFF00ffff), width: 1),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
      child: Text('${action.label} (${action.id})', style: const TextStyle(fontSize: 10)),
    );
  }
}
