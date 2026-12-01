import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Animated "MicroSlats" background — a faithful port of the web
/// panel's React Bits effect (canvas #bg-slats in panel/index.html,
/// https://reactbits.dev/backgrounds/micro-slats, shaders copied
/// verbatim from MicroSlats.jsx).
///
/// A wall of tiny slats in dark blue #202160 on black #000000 that
/// becomes a rolling sea in perspective, with glinting crests. The
/// field math below is the web panel's `fieldFragment` shader ported
/// line by line (same constants, same formulas), so the app background
/// looks exactly like the panel's:
///
/// - slat 5x15, gap 3, roundness 0.75 (CSS/logical px — the `scale`
///   1.5 in the settings scales the WAVE pattern, not the slats; an
///   earlier hand-made version wrongly drew 7.5x22.5 slats, 1.5x too
///   big).
/// - perspective 0.35 + fog 0.25: slats near the top are smaller in
///   the wave field and dimmer; light = level^1.25 * haze.
/// - four overlapping sine waves (direction 250°, chop 0.55) plus a
///   slow meander, travelling at speed 0.3 — the organic swell, not a
///   single stripe.
/// - glint 0.15 on the wave crests; each slat's alpha IS its light
///   (dim slats fade into the black), and its height swells with the
///   wave level (span).
/// - 2.6s intro: a bright sweep wipes from the top down
///   (easeInOutCubic).
/// - pointer: a finger drag paints "ink" into a trail (cursorSize 40,
///   cursorStrength 0.45, trail 1.4); slats near the trail brighten
///   and swell (glow) and the wave is pushed aside (flow). The web
///   version runs a real fluid sim; here the ink trail + velocity
///   trail approximate it with the same falloff, strengths and decay.
///   `lean` is 0 in the panel settings, so slats never tilt.
///
/// Wrap the whole app in [SlatsBackground]; it paints behind [child]
/// and observes pointer events without absorbing them, so scrolling,
/// taps and text fields keep working. Repaints are throttled to
/// ~30fps (the wave is slow) and slats are batched into one path per
/// colour/alpha bucket, so only the background repaints.
class SlatsBackground extends StatefulWidget {
  final Widget child;

  const SlatsBackground({super.key, required this.child});

  @override
  State<SlatsBackground> createState() => _SlatsBackgroundState();
}

/// One animation frame's worth of background state (public so tests can render the painter directly).
/// [ValueNotifier] so the [CustomPaint] repaints without rebuilding
/// the widget tree.
class SlatsFrame {
  final double time;
  final double intro;
  final List<TrailSample> trail;

  const SlatsFrame({
    required this.time,
    required this.intro,
    required this.trail,
  });
}

/// One pointer-trail sample: where the finger was, how fast it moved,
/// and how strong the ink splat was (0.13 per move, 0.45 on tap-down).
class TrailSample {
  final Offset pos;
  final Offset velocity; // logical px per second.
  final double strength;
  final double age; // seconds since the sample was taken.

  const TrailSample(this.pos, this.velocity, this.strength, this.age);
}

class _SlatsBackgroundState extends State<SlatsBackground>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<SlatsFrame> _frame = ValueNotifier<SlatsFrame>(
    const SlatsFrame(time: 0, intro: 0, trail: []),
  );
  Duration _lastElapsed = Duration.zero;
  double _time = 0;
  double _introClock = 0;
  int _frameCount = 0;

  // Pointer trail (newest last). Pruned each frame (older than 4s).
  final List<TrailSample> _trail = [];
  Offset? _lastPointerPos;
  Duration? _lastPointerTime;
  Duration? _lastSampleTime;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _lastElapsed).inMilliseconds / 1000.0;
    _lastElapsed = elapsed;
    if (dt <= 0) return;
    // Web: time += dt * speed (0.3); introClock += dt / 2.6s.
    _time += dt * SlatsPainter.speed;
    _introClock = (_introClock + dt / SlatsPainter.introDuration)
        .clamp(0.0, 1.0);
    // Age + prune the trail.
    for (var i = 0; i < _trail.length; i++) {
      final s = _trail[i];
      _trail[i] = TrailSample(
        s.pos,
        s.velocity,
        s.strength,
        s.age + dt,
      );
    }
    _trail.removeWhere((s) => s.age > 4.0);
    // ~30fps is plenty for this slow wave; skip every other vsync.
    _frameCount++;
    if (_frameCount % 2 != 0) return;
    final t = _introClock;
    final intro = t < 0.5
        ? 4 * t * t * t
        : 1 - math.pow(-2 * t + 2, 3).toDouble() / 2;
    _frame.value = SlatsFrame(
      time: _time,
      intro: intro,
      trail: List<TrailSample>.unmodifiable(_trail),
    );
  }

  void _addSample(Offset pos, Duration when, double strength) {
    Offset velocity = Offset.zero;
    if (_lastPointerPos != null && _lastPointerTime != null) {
      final dt = (when - _lastPointerTime!).inMilliseconds / 1000.0;
      if (dt > 0.001) {
        velocity = (pos - _lastPointerPos!) / dt;
        // Clamp wild jumps (teleports between events).
        if (velocity.distance > 4000) {
          velocity = velocity * (4000 / velocity.distance);
        }
      }
    }
    _trail.add(TrailSample(pos, velocity, strength, 0));
    _lastPointerPos = pos;
    _lastPointerTime = when;
  }

  void _onPointerDown(PointerDownEvent e) {
    // Web splash on tap-down: one strong ink splat at the point plus
    // three jets around it.
    _lastPointerPos = e.localPosition;
    _lastPointerTime = e.timeStamp;
    _lastSampleTime = e.timeStamp;
    _trail.add(
      TrailSample(e.localPosition, Offset.zero, 0.45, 0),
    );
    for (var j = 0; j < 3; j++) {
      final angle = j * (math.pi * 2 / 3);
      _trail.add(
        TrailSample(
          e.localPosition + Offset(math.cos(angle), math.sin(angle)) * 15,
          Offset.zero,
          0.75,
          0,
        ),
      );
    }
    _pushFrame();
  }

  void _onPointerMove(PointerMoveEvent e) {
    // One ink sample per frame at most (web splats once per rAF).
    final last = _lastSampleTime;
    if (last != null &&
        (e.timeStamp - last).inMilliseconds < 16) {
      _lastPointerPos = e.localPosition;
      _lastPointerTime = e.timeStamp;
      return;
    }
    _lastSampleTime = e.timeStamp;
    _addSample(e.localPosition, e.timeStamp, 0.13);
    _pushFrame();
  }

  void _onPointerUp(PointerUpEvent e) {
    _lastPointerPos = null;
    _lastPointerTime = null;
    _pushFrame();
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _lastPointerPos = null;
    _lastPointerTime = null;
    _pushFrame();
  }

  void _pushFrame() {
    final f = _frame.value;
    _frame.value = SlatsFrame(
      time: f.time,
      intro: f.intro,
      trail: List<TrailSample>.unmodifiable(_trail),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      // Translucent: react to touches anywhere (even empty background)
      // while letting them pass through to buttons, fields and lists.
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(painter: SlatsPainter(_frame)),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class SlatsPainter extends CustomPainter {
  final ValueNotifier<SlatsFrame> frame;

  SlatsPainter(this.frame) : super(repaint: frame);

  // ---- panel settings (verbatim from panel/index.html) ----
  static const double slatW = 5;
  static const double slatH = 15;
  static const double gap = 3;
  static const double roundness = 0.75;
  static const double scale = 1.5;
  static const double speed = 0.3;
  static const double directionDeg = 250;
  static const double chop = 0.55;
  static const double stretch = 0;
  static const double glint = 0.15;
  static const double contrast = 1.25;
  static const double perspective = 0.35;
  static const double fog = 0.25;
  static const double cursorStrength = 0.45;
  static const double cursorSize = 40;
  static const double trail = 1.4;
  static const double introDuration = 2.6;

  static const Color slatColor = Color(0xFF202160);
  static const Color glintColor = Color(0xFFB2AFAF);

  // Wave tables from the field shader.
  static const List<double> _turn = [0.0, -0.95, 0.78, 1.62];
  static const List<double> _length = [2.6, 1.7, 1.12, 0.76];
  static const List<double> _height = [1.0, 0.75, 0.5, 0.3];
  static const List<double> _shift = [0.0, 2.3, 4.1, 1.1];

  static const double _dirRad = directionDeg * math.pi / 180;
  static const double _steep = chop * 0.45;
  static final double _waveTotal = _height.fold<double>(
    0,
    (sum, h) => sum + h * (1 + _steep),
  );
  static final double _horizon = _lerp(8.0, 0.5, perspective);

  // Ink falloff: splat radius = (cursorSize/height)^2 * 0.35 in UV
  // space, i.e. a Gaussian with sigma^2 = cursorSize^2 * 0.35 in px.
  static const double _inkSigma2 = cursorSize * cursorSize * 0.35;
  static final double _inkRadius = math.sqrt(_inkSigma2) * 3;

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  static double _clamp(double v, double lo, double hi) =>
      v < lo ? lo : (v > hi ? hi : v);

  static double _smoothstep(double e0, double e1, double x) {
    final t = _clamp((x - e0) / (e1 - e0), 0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final f = frame.value;
    final w = size.width;
    final h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black,
    );
    if (w <= 0 || h <= 0) return;

    // Grid layout — same as the web `layout()` function.
    const pitchX = slatW + gap;
    const pitchY = slatH + gap;
    final cols = ((w + gap) / pitchX).ceil() + 1;
    final rows = ((h + gap) / pitchY).ceil() + 1;
    final originX = (w - (cols * pitchX - gap)) / 2;
    final originY = (h - (rows * pitchY - gap)) / 2;

    final time = f.time;
    final intro = f.intro;
    final samples = f.trail;
    final front = intro * 1.35;

    // Bucket slats by (tint, alpha) so each bucket is one path draw.
    // Slats never overlap (5 < 8 pitch, 15*span <= 15 < 18 pitch).
    final buckets = <int, Path>{};
    final bucketPaints = <int, Paint>{};

    for (var j = 0; j < rows; j++) {
      final cy = originY + j * pitchY + slatH / 2;
      final v = _clamp(cy / h, 0.0, 1.0);

      // Perspective (field shader): slats near the top sit further
      // away, so the wave pattern stretches there.
      final depth = (1 + _horizon) / (v + _horizon);
      final baseWorldY = (depth - 1) * _horizon * 2.2;

      for (var i = 0; i < cols; i++) {
        final cx = originX + i * pitchX + slatW / 2;

        // Pointer ink + flow at this slat (fluid sim approximation).
        var ink = 0.0;
        var flowX = 0.0;
        var flowY = 0.0;
        for (final s in samples) {
          final dx = cx - s.pos.dx;
          if (dx.abs() > _inkRadius) continue;
          final dy = cy - s.pos.dy;
          if (dy.abs() > _inkRadius) continue;
          final d2 = dx * dx + dy * dy;
          final falloff = math.exp(-d2 / _inkSigma2);
          if (falloff < 0.01) continue;
          // Ink fades with trail 1.4s; velocity advects away faster.
          ink += s.strength *
              falloff *
              math.exp(-s.age / trail);
          final vDecay = math.exp(-s.age);
          flowX += s.velocity.dx * falloff * vDecay;
          flowY += s.velocity.dy * falloff * vDecay;
        }

        // World coords (field shader), displaced by the flow.
        final wx = (cx - w / 2) / h * depth / scale -
            flowX * 0.00018 * depth / scale;
        final wy = baseWorldY / scale - flowY * 0.00018 * depth / scale;

        // Meander (field shader).
        final meander = 0.55 *
                math.sin(
                  (wx * 0.23 + wy * 0.41) * 0.9 + time * 0.13,
                ) +
            0.3 *
                math.sin(
                  (wx * -0.37 + wy * 0.19) * 1.4 - time * 0.09,
                );

        // Four overlapping waves.
        var height = 0.0;
        for (var k = 0; k < 4; k++) {
          final angle = _dirRad + _turn[k];
          final hx = math.cos(angle);
          final hy = math.sin(angle);
          final kk = 2 * math.pi / _length[k];
          final omega = math.sqrt(9.81 * kk) * 0.35;
          final theta = kk * (wx * hx + wy * hy) -
              omega * time +
              _shift[k] +
              meander * (0.6 + 0.3 * k);
          height += _height[k] *
              (math.cos(theta) + _steep * math.cos(2 * theta));
        }
        var level = _clamp(
          0.5 + 0.5 * height / (_waveTotal * 0.85),
          0.0,
          1.0,
        );
        final crest = _smoothstep(0.6, 1.0, level);
        final glintAmt = crest * crest * glint;

        final haze =
            _lerp(1.0, 1.0 - fog, math.pow(1 - v, 1.4).toDouble());
        double light =
            (math.pow(level, contrast).toDouble() + glintAmt * 0.8) * haze;
        final glow = 1 - math.exp(-math.max(ink, 0.0) * cursorStrength * 1.6);
        light = 1 - (1 - _clamp(light, 0.0, 1.0)) * (1 - glow);

        // Intro sweep from the top down.
        final reveal = 1 - _smoothstep(front - 0.35, front, v);
        final sweep = math.exp(
              -math.pow((v - front + 0.22) / 0.07, 2),
            ) *
            (1 - intro);
        light = (light + sweep * 0.8) * reveal;
        light = math.max(light, 0.045 * reveal);
        if (light < 0.02) continue;

        var span = _lerp(1.0 - stretch, 1.0, level) + glow * 0.3;
        span = _clamp(span, 0.08, 1.0) * _lerp(0.1, 1.0, reveal);
        final tint = _clamp(
          math.max(glintAmt * 1.4, glow * 0.9) + sweep,
          0.0,
          1.0,
        );

        // Quantize into a bucket: 16 tint levels x 16 alpha levels.
        final tintLevel = (tint * 15).round();
        final alphaLevel = (_clamp(light, 0.0, 1.0) * 15).round();
        final key = tintLevel * 16 + alphaLevel;
        var path = buckets[key];
        if (path == null) {
          path = Path();
          buckets[key] = path;
          final c = Color.lerp(slatColor, glintColor, tintLevel / 15)!;
          bucketPaints[key] = Paint()
            ..color = c.withOpacity(alphaLevel / 15)
            ..style = PaintingStyle.fill;
        }
        const halfW = slatW / 2;
        final halfH = slatH / 2 * span;
        final radius = roundness * math.min(halfW, halfH);
        path.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(cx, cy),
              width: slatW,
              height: slatH * span,
            ),
            Radius.circular(radius),
          ),
        );
      }
    }

    buckets.forEach((key, path) {
      canvas.drawPath(path, bucketPaints[key]!);
    });
  }

  @override
  bool shouldRepaint(covariant SlatsPainter oldDelegate) => false;
}
