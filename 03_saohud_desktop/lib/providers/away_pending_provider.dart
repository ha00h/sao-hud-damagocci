import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 백엔드 soft away (`away_pending`) 상태. null이면 확인 팝업 없음.
class AwayPending {
  const AwayPending({required this.startedAt, required this.timeout});

  final DateTime startedAt;
  final Duration timeout;

  DateTime get endsAt => startedAt.add(timeout);

  Duration remaining([DateTime? now]) {
    final left = endsAt.difference(now ?? DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }
}

final awayPendingProvider = StateProvider<AwayPending?>((ref) => null);
