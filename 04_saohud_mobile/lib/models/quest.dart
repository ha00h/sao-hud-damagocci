import 'daily_summary.dart';

/// saohud_desktop의 quest_table.dart와 1:1 동일한 레벨 구간별 일일 퀘스트 목표.
const Map<int, Map<String, int>> questTable = {
  1: {
    'stand_up': 3,
    'stretch_neck': 2,
    'stretch_arms': 2,
    'stretch_waist': 1,
    'drink_water': 4,
  },
  4: {
    'stand_up': 4,
    'stretch_neck': 3,
    'stretch_arms': 3,
    'stretch_waist': 2,
    'drink_water': 5,
  },
  8: {
    'stand_up': 5,
    'stretch_neck': 4,
    'stretch_arms': 4,
    'stretch_waist': 3,
    'drink_water': 6,
  },
  15: {
    'stand_up': 6,
    'stretch_neck': 5,
    'stretch_arms': 5,
    'stretch_waist': 4,
    'drink_water': 8,
  },
};

const List<String> questActionOrder = [
  'stand_up',
  'stretch_neck',
  'stretch_arms',
  'stretch_waist',
  'drink_water',
];

const Set<String> _drinkActionIds = {
  'drink_water',
  'drink_cocacola',
  'drink_pepsi',
};

int questTierForLevel(int level) {
  var tier = questTable.keys.first;
  for (final key in questTable.keys) {
    if (key <= level && key > tier) {
      tier = key;
    }
  }
  return tier;
}

Map<String, int> defaultQuestTargetsForLevel(int level) {
  return Map<String, int>.from(questTable[questTierForLevel(level)]!);
}

class QuestPlan {
  const QuestPlan({
    required this.day,
    required this.targets,
    this.updatedAt,
  });

  final String day;
  final Map<String, int> targets;
  final int? updatedAt;

  factory QuestPlan.fromMap(
    Map<String, dynamic> data, {
    required String fallbackDay,
  }) {
    final rawTargets = data['targets'];
    final parsedTargets = <String, int>{};
    if (rawTargets is Map) {
      rawTargets.forEach((key, value) {
        if (value is num) {
          parsedTargets[key.toString()] = value.round();
        }
      });
    }

    int? updatedAt;
    final rawUpdated = data['updatedAt'];
    if (rawUpdated is int) {
      updatedAt = rawUpdated;
    } else if (rawUpdated is num) {
      updatedAt = rawUpdated.round();
    }

    return QuestPlan(
      day: (data['day'] is String && (data['day'] as String).isNotEmpty)
          ? data['day'] as String
          : fallbackDay,
      targets: parsedTargets,
      updatedAt: updatedAt,
    );
  }

  Map<String, Object?> toMap({DateTime? now}) {
    return {
      'day': day,
      'targets': targets,
      'updatedAt':
          updatedAt ?? (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
    };
  }
}

class QuestProgress {
  const QuestProgress({
    required this.actionId,
    required this.current,
    required this.target,
  });

  final String actionId;
  final int current;
  final int target;

  bool get isCompleted => current >= target;

  int get remaining => current >= target ? 0 : target - current;

  double get ratio => target <= 0 ? 1.0 : (current / target).clamp(0.0, 1.0);
}

List<QuestProgress> buildDailyQuests(
  DailySummary? summary, {
  Map<String, int>? customTargets,
}) {
  final level = summary?.level ?? 1;
  final defaults = defaultQuestTargetsForLevel(level);
  final counts = summary?.eventCounts ?? const <String, int>{};

  return [
    for (final actionId in questActionOrder)
      QuestProgress(
        actionId: actionId,
        current: _countForQuestAction(actionId, counts),
        target: (customTargets != null && customTargets.containsKey(actionId))
            ? customTargets[actionId]!
            : (defaults[actionId] ?? 1),
      ),
  ];
}

int _countForQuestAction(String actionId, Map<String, int> counts) {
  if (actionId == 'drink_water') {
    var total = 0;
    for (final drinkId in _drinkActionIds) {
      total += counts[drinkId] ?? 0;
    }
    return total;
  }
  return counts[actionId] ?? 0;
}

bool isAllQuestsCleared(
  DailySummary? summary, {
  Map<String, int>? customTargets,
}) {
  if (summary == null) return false;
  final quests = buildDailyQuests(summary, customTargets: customTargets);
  return quests.isNotEmpty && quests.every((q) => q.isCompleted);
}
