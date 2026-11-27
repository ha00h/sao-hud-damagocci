import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// 링크 스타트가 끝난 흰 화면 아래에 [child]를 깔고, 흰색을 걷어 낸 뒤 [onDone]을 부른다.
class LinkStartReveal extends StatefulWidget {
  const LinkStartReveal({super.key, required this.child, required this.onDone});

  static const hold = Duration(milliseconds: 250);
  static const fade = Duration(milliseconds: 700);

  final Widget child;
  final VoidCallback onDone;

  @override
  State<LinkStartReveal> createState() => _LinkStartRevealState();
}

class _LinkStartRevealState extends State<LinkStartReveal> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: LinkStartReveal.hold + LinkStartReveal.fade,
  )..forward().whenComplete(() {
      if (mounted) widget.onDone();
    });

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = LinkStartReveal.hold + LinkStartReveal.fade;
    final holdEnd = LinkStartReveal.hold.inMicroseconds / total.inMicroseconds;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        IgnorePointer(
          child: FadeTransition(
            opacity: ReverseAnimation(
              CurvedAnimation(parent: _controller, curve: Interval(holdEnd, 1, curve: Curves.easeInOut)),
            ),
            child: const ColoredBox(color: Colors.white),
          ),
        ),
      ],
    );
  }
}

/// 로그인 직후의 "링크 스타트": 먼 점에서 색 막대가 쏟아져 나오는 터널.
///
/// [minDuration]이 지난 뒤 [ready]면 흰 섬광으로 화면을 덮고 `onFinished(true)`
/// (덮인 화면은 [LinkStartReveal]이 걷어 낸다), [maxDuration]까지 [ready]가 되지 않으면
/// 사라지면서 `onFinished(false)`.
class LinkStartScreen extends StatefulWidget {
  const LinkStartScreen({
    super.key,
    required this.ready,
    required this.onFinished,
    this.minDuration = const Duration(seconds: 2),
    this.maxDuration = const Duration(seconds: 5),
  });

  final bool ready;
  final ValueChanged<bool> onFinished;
  final Duration minDuration;
  final Duration maxDuration;

  @override
  State<LinkStartScreen> createState() => _LinkStartScreenState();
}

class _LinkStartScreenState extends State<LinkStartScreen> with SingleTickerProviderStateMixin {
  static const _fadeIn = 0.25;
  static const _flash = 0.45;
  static const _fadeOut = 0.35;

  late final Ticker _ticker;
  final _tunnel = _Tunnel(math.Random());
  final _time = ValueNotifier<double>(0);
  Duration _last = Duration.zero;

  /// 끝나기 시작한 시각(초)과 성공 여부.
  double? _endAt;
  bool _success = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final t = elapsed.inMicroseconds / 1e6;
    _tunnel.advance(dt, t);
    _time.value = t;

    final endAt = _endAt;
    if (endAt == null) {
      final minS = widget.minDuration.inMicroseconds / 1e6;
      final maxS = widget.maxDuration.inMicroseconds / 1e6;
      if (t >= minS && widget.ready) {
        _endAt = t;
        _success = true;
      } else if (t >= maxS) {
        _endAt = t;
        _success = false;
      }
    } else if (!_done && t - endAt >= (_success ? _flash : _fadeOut)) {
      _done = true;
      _ticker.stop();
      widget.onFinished(_success);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _LinkStartPainter(
          tunnel: _tunnel,
          time: _time,
          opacity: () {
            final t = _time.value;
            final fadeIn = (t / _fadeIn).clamp(0.0, 1.0);
            final endAt = _endAt;
            // 성공하면 흰 화면으로 덮인 채 끝나고, 걷히는 건 [LinkStartReveal]이 맡는다.
            if (endAt == null || _success) return fadeIn;
            return fadeIn * (1 - ((t - endAt) / _fadeOut).clamp(0.0, 1.0));
          },
          flash: () {
            final endAt = _endAt;
            if (endAt == null || !_success) return 0;
            final p = ((_time.value - endAt) / _flash).clamp(0.0, 1.0);
            return Curves.easeIn.transform(p);
          },
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _Streak {
  _Streak(this.angle, this.z, this.length, this.width, this.color);

  double angle;
  double z;
  double length;
  double width;
  Color color;
}

/// 시점 앞쪽(z가 작을수록 가까움)으로 다가오는 막대들.
class _Tunnel {
  _Tunnel(this._random) {
    for (var i = 0; i < count; i++) {
      _streaks.add(_spawn(farthest: false));
    }
  }

  static const count = 420;
  static const _near = 0.04;
  static const _far = 6.0;
  static const _palette = [
    Color(0xFFE53935),
    Color(0xFFFDD835),
    Color(0xFF43C743),
    Color(0xFF26C6DA),
    Color(0xFFE040FB),
    Color(0xFF8A8A8A),
    Color(0xFF1E1E1E),
  ];

  final math.Random _random;
  final List<_Streak> _streaks = [];

  List<_Streak> get streaks => _streaks;

  _Streak _spawn({required bool farthest}) => _Streak(
        _random.nextDouble() * math.pi * 2,
        farthest ? _far * (0.7 + _random.nextDouble() * 0.3) : _near + _random.nextDouble() * _far,
        1.2 + _random.nextDouble() * 3.0,
        0.5 + _random.nextDouble() * 1.0,
        _palette[_random.nextInt(_palette.length)],
      );

  void advance(double dt, double t) {
    // 처음엔 천천히, 점점 빨라진다.
    final speed = 1.2 + 3.5 * (1 - math.exp(-t * 0.9));
    for (var i = 0; i < _streaks.length; i++) {
      final s = _streaks[i];
      s.z -= speed * dt;
      if (s.z < _near) _streaks[i] = _spawn(farthest: true);
    }
  }
}

class _LinkStartPainter extends CustomPainter {
  _LinkStartPainter({required this.tunnel, required this.time, required this.opacity, required this.flash})
      : super(repaint: time);

  final _Tunnel tunnel;
  final ValueNotifier<double> time;
  final double Function() opacity;
  final double Function() flash;

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = opacity();
    if (alpha <= 0) return;
    final center = size.center(Offset.zero);
    final focal = size.shortestSide * 0.09;
    final maxR = size.longestSide;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: alpha));
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);

    // 먼 것부터 그려서 가까운 막대가 위에 오게 한다.
    final streaks = [...tunnel.streaks]..sort((a, b) => b.z.compareTo(a.z));
    final paint = Paint()..isAntiAlias = true;
    for (final s in streaks) {
      final head = focal / s.z;
      final tail = focal / (s.z + s.length);
      if (tail > maxR) continue;
      final maxW = size.shortestSide * 0.05 * s.width;
      final headW = math.min(s.width * focal * 0.075 / s.z, maxW);
      final tailW = math.min(s.width * focal * 0.075 / (s.z + s.length), maxW);
      final dir = Offset(math.cos(s.angle), math.sin(s.angle));
      final normal = Offset(-dir.dy, dir.dx);
      final h = center + dir * math.min(head, maxR * 1.5);
      final tl = center + dir * tail;
      // 멀리 있을수록 옅게 (안개).
      final fog = (1 - (s.z / _Tunnel._far)).clamp(0.0, 1.0);
      final alpha = 0.25 + 0.75 * fog;

      // 어두운 테두리 + 본색.
      paint.color = Color.lerp(s.color, Colors.black, 0.22)!.withValues(alpha: alpha);
      _capsule(canvas, paint, tl, tailW, h, headW, normal);
      paint.color = s.color.withValues(alpha: alpha);
      _capsule(canvas, paint, tl, tailW * 0.78, h, headW * 0.78, normal);
    }

    // 소실점의 빛.
    canvas.drawCircle(
      center,
      focal * 0.35,
      Paint()
        ..color = Colors.white
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, focal * 0.2),
    );

    final f = flash();
    if (f > 0) {
      canvas.drawCircle(
        center,
        maxR * f,
        Paint()..color = Colors.white.withValues(alpha: math.min(1, f * 1.5)),
      );
    }
    canvas.restore();
  }

  /// [a]에서 반지름 [ra], [b]에서 반지름 [rb]인 끝이 둥근 막대.
  static void _capsule(Canvas canvas, Paint paint, Offset a, double ra, Offset b, double rb, Offset normal) {
    canvas.drawPath(
      Path()
        ..moveTo(a.dx + normal.dx * ra, a.dy + normal.dy * ra)
        ..lineTo(b.dx + normal.dx * rb, b.dy + normal.dy * rb)
        ..lineTo(b.dx - normal.dx * rb, b.dy - normal.dy * rb)
        ..lineTo(a.dx - normal.dx * ra, a.dy - normal.dy * ra)
        ..close(),
      paint,
    );
    canvas.drawCircle(a, ra, paint);
    canvas.drawCircle(b, rb, paint);
  }

  @override
  bool shouldRepaint(_LinkStartPainter old) => true;
}
