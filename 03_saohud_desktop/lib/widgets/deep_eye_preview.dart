import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:saohud_desktop/services/socket_service.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// 심층안: 손거울과 같이 프레임을 받되, YOLO 박스·관절점을 같이 그려 보여준다.
///
/// 보이는 동안만 별도 연결을 열고 `get_frame`에 `overlay: true`를 붙여 요청한다.
class DeepEyePreview extends StatefulWidget {
  const DeepEyePreview({
    super.key,
    this.url = kBackendWsUrl,
    this.frameInterval = const Duration(milliseconds: 66),
  });

  final String url;
  final Duration frameInterval;

  @override
  State<DeepEyePreview> createState() => _DeepEyePreviewState();
}

class _DeepEyePreviewState extends State<DeepEyePreview> {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _timer;
  Uint8List? _frame;
  FrameOverlay? _overlay;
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
      _overlay = null;
      _status = status;
    });
    _timer = Timer(const Duration(seconds: 2), _connect);
  }

  void _request() {
    _channel?.sink.add(jsonEncode({'type': 'get_frame', 'overlay': true}));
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
    final map = Map<Object?, Object?>.from(data);

    switch (map['type']) {
      case 'frame':
        final encoded = map['data'];
        if (encoded is String) {
          setState(() {
            _frame = base64Decode(encoded);
            _overlay = FrameOverlay.tryParse(map['overlay']);
          });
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
              // 카메라는 손거울처럼 좌우 반전. 글자·박스는 밖에 그려서 글자가 뒤집히지 않게 한다.
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    Transform.flip(
                      flipX: true,
                      child: Image.memory(frame, fit: BoxFit.cover, gaplessPlayback: true),
                    ),
                    if (_overlay != null)
                      CustomPaint(painter: _OverlayPainter(_overlay!)),
                  ],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.visibility_off_outlined, color: Colors.white54, size: 32),
                    const SizedBox(height: 8),
                    Text(_status, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                  ],
                ),
        ),
      ),
    );
  }
}

class FrameOverlay {
  const FrameOverlay({
    required this.boxes,
    required this.pose,
    this.mouth = const [],
    this.target,
    this.presence,
  });

  final List<OverlayBox> boxes;
  final List<OverlayPoint> pose;
  final List<OverlayPoint> mouth;
  final List<double>? target;
  final String? presence;

  static FrameOverlay? tryParse(Object? raw) {
    if (raw is! Map) return null;
    return FrameOverlay(
      boxes: [
        for (final item in raw['boxes'] as List? ?? const [])
          if (item is Map) OverlayBox.fromJson(item),
      ],
      pose: [
        for (final item in raw['pose'] as List? ?? const [])
          if (item is Map) OverlayPoint.fromJson(item),
      ],
      mouth: [
        for (final item in raw['mouth'] as List? ?? const [])
          if (item is Map) OverlayPoint.fromJson(item),
      ],
      target: (raw['target'] as List?)?.whereType<num>().map((n) => n.toDouble()).toList(),
      presence: raw['presence'] as String?,
    );
  }
}

class OverlayBox {
  const OverlayBox({required this.name, required this.conf, required this.xyxy});

  final String name;
  final double conf;
  final List<double> xyxy;

  factory OverlayBox.fromJson(Map json) => OverlayBox(
        name: json['name'] as String? ?? '?',
        conf: (json['conf'] as num?)?.toDouble() ?? 0,
        xyxy: (json['xyxy'] as List?)?.whereType<num>().map((n) => n.toDouble()).toList() ?? const [0, 0, 0, 0],
      );
}

class OverlayPoint {
  const OverlayPoint({this.id, required this.x, required this.y});

  final String? id;
  final double x;
  final double y;

  factory OverlayPoint.fromJson(Map json) => OverlayPoint(
        id: json['id'] as String?,
        x: (json['x'] as num?)?.toDouble() ?? 0,
        y: (json['y'] as num?)?.toDouble() ?? 0,
      );
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter(this.overlay);

  final FrameOverlay overlay;

  static const _bones = [
    ('l_shoulder', 'r_shoulder'),
    ('l_shoulder', 'l_elbow'),
    ('l_elbow', 'l_wrist'),
    ('l_wrist', 'l_index'),
    ('r_shoulder', 'r_elbow'),
    ('r_elbow', 'r_wrist'),
    ('r_wrist', 'r_index'),
    ('l_shoulder', 'nose'),
    ('r_shoulder', 'nose'),
    ('nose', 'mouth'),
  ];

  static const _boxColors = {
    'person': Color(0xFF00E676),
    'cup': Color(0xFF40C4FF),
    'bottle': Color(0xFF40C4FF),
    'banana': Color(0xFFFFD54F),
    'apple': Color(0xFFFFD54F),
    'sandwich': Color(0xFFFFD54F),
    'orange': Color(0xFFFFD54F),
    'carrot': Color(0xFFFFD54F),
    'hot dog': Color(0xFFFFD54F),
    'pizza': Color(0xFFFFD54F),
    'donut': Color(0xFFFFD54F),
    'cake': Color(0xFFFFD54F),
  };

  @override
  void paint(Canvas canvas, Size size) {
    // 손거울과 같이 X축이 뒤집혀 있으므로 좌표도 좌우 반전해서 그린다.
    Offset pt(double x, double y) => Offset((1 - x) * size.width, y * size.height);

    final pose = {for (final p in overlay.pose) if (p.id != null) p.id!: p};
    final bonePaint = Paint()
      ..color = const Color(0xFFFFEB3B)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    for (final (a, b) in _bones) {
      final pa = pose[a];
      final pb = pose[b];
      if (pa == null || pb == null) continue;
      canvas.drawLine(pt(pa.x, pa.y), pt(pb.x, pb.y), bonePaint);
    }

    final jointPaint = Paint()..color = const Color(0xFFFFEB3B);
    for (final p in overlay.pose) {
      canvas.drawCircle(pt(p.x, p.y), 3.5, jointPaint);
    }

    final mouthPaint = Paint()..color = const Color(0xFFFF6E40);
    for (final p in overlay.mouth) {
      canvas.drawCircle(pt(p.x, p.y), 3, mouthPaint);
    }

    if (overlay.target case final t? when t.length >= 4) {
      final rect = Rect.fromLTRB(
        (1 - t[2]) * size.width,
        t[1] * size.height,
        (1 - t[0]) * size.width,
        t[3] * size.height,
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = const Color(0xFFFFEA00)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }

    for (final box in overlay.boxes) {
      if (box.xyxy.length < 4) continue;
      final color = _boxColors[box.name] ?? const Color(0xFFB0BEC5);
      final rect = Rect.fromLTRB(
        (1 - box.xyxy[2]) * size.width,
        box.xyxy[1] * size.height,
        (1 - box.xyxy[0]) * size.width,
        box.xyxy[3] * size.height,
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = box.name == 'person' ? 2 : 1.5,
      );
      final label = '${box.name} ${box.conf.toStringAsFixed(2)}';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700, shadows: const [
            Shadow(color: Colors.black87, blurRadius: 3),
          ]),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(rect.left, (rect.top - tp.height - 2).clamp(0, size.height)));
    }

    if (overlay.presence case final presence?) {
      final tp = TextPainter(
        text: TextSpan(
          text: presence,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            shadows: [Shadow(color: Colors.black87, blurRadius: 3)],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(8, size.height - tp.height - 8));
    }
  }

  @override
  bool shouldRepaint(_OverlayPainter old) => old.overlay != overlay;
}
