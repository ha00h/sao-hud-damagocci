import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:saohud_desktop/services/socket_service.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// 손거울: 백엔드 카메라 프레임 미리보기.
///
/// 메뉴 창은 HP 창과 엔진이 달라 [SocketService]를 공유할 수 없으므로,
/// 보이는 동안만 별도 연결을 열어 `get_frame`을 반복 요청한다.
/// 이 연결로 들어오는 이벤트는 무시한다 (HP 창이 처리).
class MirrorPreview extends StatefulWidget {
  const MirrorPreview({
    super.key,
    this.url = kBackendWsUrl,
    this.frameInterval = const Duration(milliseconds: 66),
  });

  final String url;
  final Duration frameInterval;

  @override
  State<MirrorPreview> createState() => _MirrorPreviewState();
}

class _MirrorPreviewState extends State<MirrorPreview> {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _timer;
  Uint8List? _frame;
  String _status = '백엔드 연결 중…';
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  @override
  void dispose() {
    _disposed = true;
    _close();
    super.dispose();
  }

  void _close() {
    _timer?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    _channel = null;
    _subscription = null;
  }

  Future<void> _connect() async {
    try {
      final channel = WebSocketChannel.connect(Uri.parse(widget.url));
      await channel.ready;
      if (_disposed) {
        channel.sink.close();
        return;
      }
      _channel = channel;
      _subscription = channel.stream.listen(
        _onMessage,
        onError: (_) => _retryLater('연결 오류'),
        onDone: () => _retryLater('연결이 끊어졌습니다'),
      );
      _request();
    } catch (_) {
      _retryLater('백엔드에 연결할 수 없습니다');
    }
  }

  void _retryLater(String status) {
    if (_disposed) return;
    _close();
    setState(() {
      _frame = null;
      _status = status;
    });
    _timer = Timer(const Duration(seconds: 2), _connect);
  }

  void _request() {
    _channel?.sink.add(jsonEncode({'type': 'get_frame'}));
  }

  void _scheduleRequest(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, _request);
  }

  void _onMessage(dynamic message) {
    if (_disposed || message is! String) return;
    final Object? data;
    try {
      data = jsonDecode(message);
    } catch (_) {
      return;
    }
    if (data is! Map) return;

    switch (data['type']) {
      case 'frame':
        final encoded = data['data'];
        if (encoded is String) {
          setState(() => _frame = base64Decode(encoded));
        }
        _scheduleRequest(widget.frameInterval);
      case 'error':
        if (_frame == null) setState(() => _status = '카메라 준비 중…');
        _scheduleRequest(const Duration(milliseconds: 500));
    }
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: ColoredBox(
          color: const Color(0xFF2A2D36),
          child: frame != null
              ? Transform.flip(
                  flipX: true,
                  child: Image.memory(frame, fit: BoxFit.cover, gaplessPlayback: true),
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.videocam_off_outlined, color: Colors.white54, size: 32),
                    const SizedBox(height: 8),
                    Text(_status, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                  ],
                ),
        ),
      ),
    );
  }
}
