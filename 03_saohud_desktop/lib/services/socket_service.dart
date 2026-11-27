import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:saohud_desktop/providers/away_pending_provider.dart';
import 'package:saohud_desktop/providers/hud_providers.dart';
import 'package:saohud_desktop/providers/record_provider.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

const kBackendHost = '127.0.0.1';
const kBackendPort = 8080;
const kBackendWsUrl = 'ws://$kBackendHost:$kBackendPort/ws';

/// WebSocket 연결 관리자. [connect] 이후에는 연결될 때까지, 끊기면 다시 연결될 때까지 재시도한다.
class SocketService extends ChangeNotifier {
  SocketService(this._ref);

  /// 재접속 간격. 백엔드는 모델을 다 불러온 뒤에 포트를 열므로 그동안 계속 시도한다.
  static const retryInterval = Duration(seconds: 1);

  final Ref _ref;
  final String _serverUrl = kBackendWsUrl;
  WebSocketChannel? _channel;
  bool _isConnected = false;
  bool _wanted = false;
  bool _connecting = false;
  Timer? _retryTimer;
  Uint8List? _latestFrame;

  /// 연결 상태
  bool get isConnected => _isConnected;

  /// 서버에서 마지막으로 받은 카메라 프레임 (JPEG 바이트). Image.memory로 표시.
  Uint8List? get latestFrame => _latestFrame;

  /// 연결을 시작한다. 실패하거나 끊기면 [retryInterval]마다 다시 시도한다.
  void connect() {
    _wanted = true;
    _attempt();
  }

  Future<void> _attempt() async {
    if (!_wanted || _isConnected || _connecting) return;
    _connecting = true;
    _retryTimer?.cancel();
    try {
      final channel = WebSocketChannel.connect(Uri.parse(_serverUrl));
      await channel.ready;
      if (!_wanted) {
        await channel.sink.close();
        return;
      }
      _channel = channel;
      channel.stream.listen(
        _handleIncomingMessage,
        onError: (Object error) => debugPrint('Socket error: $error'),
        onDone: () {
          if (_channel != channel) return;
          _channel = null;
          _setConnected(false);
          _scheduleRetry();
        },
      );
      _setConnected(true);
      debugPrint('Socket connected: $_serverUrl');
    } catch (_) {
      _scheduleRetry();
    } finally {
      _connecting = false;
    }
  }

  void _scheduleRetry() {
    if (!_wanted) return;
    _retryTimer?.cancel();
    _retryTimer = Timer(retryInterval, _attempt);
  }

  void _setConnected(bool value) {
    if (_isConnected == value) return;
    _isConnected = value;
    notifyListeners();
  }

  /// 수신된 메시지 처리
  /// - {"type": "event", "event": "yawn"|"away_pending"|"away_dismissed"|..., "timestamp": <epoch 초>}
  /// - {"type": "frame", "format": "jpeg", "data": "<base64>", "timestamp": ...}
  /// - {"type": "error", "message": "..."}
  void _handleIncomingMessage(dynamic message) {
    if (message is! String) return;

    final Map<String, dynamic> data;
    try {
      data = jsonDecode(message) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('Invalid socket message: $message');
      return;
    }

    switch (data['type']) {
      case 'event':
        final event = data['event'];
        if (event is! String || event.isEmpty) return;
        debugPrint('Received socket event: $event');
        if (event == 'away_pending') {
          final timeoutSec = switch (data['timeout']) {
            final num value => value.toDouble(),
            _ => 8.0,
          };
          _ref.read(awayPendingProvider.notifier).state = AwayPending(
            startedAt: DateTime.now(),
            timeout: Duration(milliseconds: (timeoutSec * 1000).round()),
          );
          return;
        }
        if (event == 'away_dismissed') {
          _ref.read(awayPendingProvider.notifier).state = null;
          return;
        }
        if (event == 'away') {
          _ref.read(awayPendingProvider.notifier).state = null;
        }
        final timestamp = data['timestamp'];
        _ref.read(hudControllerProvider).perform(
              event,
              source: EventSource.camera,
              at: timestamp is num
                  ? DateTime.fromMillisecondsSinceEpoch((timestamp * 1000).round())
                  : null,
            );
      case 'frame':
        final encoded = data['data'];
        if (encoded is String) {
          _latestFrame = base64Decode(encoded);
          notifyListeners();
        }
      case 'error':
        debugPrint('Server error: ${data['message']}');
      default:
        debugPrint('Unknown socket message: $data');
    }
  }

  /// soft away 팝업에서 '아니요' — 백엔드 soft 취소.
  void cancelAwayPending() => _send({'type': 'away_cancel'});

  /// soft away 팝업에서 '자리 비움' — 즉시 away 확정 요청.
  void confirmAwayPending() => _send({'type': 'away_confirm'});

  void _send(Map<String, dynamic> payload) {
    if (_isConnected && _channel != null) {
      _channel!.sink.add(jsonEncode(payload));
    }
  }

  /// 카메라 프레임 요청. 응답은 [latestFrame]에 저장된다.
  void requestFrame() {
    _send({'type': 'get_frame'});
  }

  /// 연결 해제. 재시도도 멈춘다.
  void disconnect() {
    _wanted = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    final channel = _channel;
    _channel = null;
    channel?.sink.close();
    _setConnected(false);
  }

  @override
  void dispose() {
    disconnect();
    super.dispose();
  }
}

/// Provider 정의
final socketProvider = ChangeNotifierProvider<SocketService>((ref) => SocketService(ref));
