import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'fluid_sim.dart';

/// Animated "MicroSlats" background — a faithful port of the web
/// panel's React Bits effect (canvas #bg-slats in panel/index.html,
/// https://reactbits.dev/backgrounds/micro-slats, shaders copied
/// verbatim from MicroSlats.jsx, fluid pipeline ported from the
/// panel's vanilla-WebGL2 code).
///
/// A wall of tiny slats in dark blue #202160 on black #000000 that
/// becomes a rolling sea in perspective, with glinting crests. Two
/// parts, both ported line by line from the panel:
///
/// 1. The field math is the web panel's `fieldFragment` shader
///    (same constants, same formulas):
///    - slat 5x15, gap 3, roundness 0.75 (CSS/logical px — the
///      `scale` 1.5 in the settings scales the WAVE pattern, not the
///      slats).
///    - perspective 0.35 + fog 0.25: slats near the top are smaller
///      in the wave field and dimmer; light = level^1.25 * haze.
///    - four overlapping sine waves (direction 250°, chop 0.55)
///      plus a slow meander, travelling at speed 0.3.
///    - glint 0.15 on the wave crests; each slat's alpha IS its
///      light (dim slats fade into the black), and its height swells
///      with the wave level (span).
///    - 2.6s intro: a bright sweep wipes from the top down
///      (easeInOutCubic).
///    - `lean` is 0 in the panel settings, so slats never tilt.
///
/// 2. The interaction is the panel's real fluid simulation
///    ([FluidSim]): a velocity + ink field on a 96-cell grid. A
///    finger drag paints velocity + ink (splat force 6900, ink 0.13
///    per move); a tap fires a splash — three jets at 120° that spin
///    the fluid outward (push = SPLAT_FORCE * 0.08, ink 0.75) plus a
///    0.45 ink splat at the centre — and the pressure solve + advection
///    (16 Jacobi iterations, fade 1/trail) carry the disturbance
///    across the slats for up to 7s. That is the panel's "水花"
///    (water splash): slats near the splash brighten, swell and are
///    pushed aside by the flow, then settle back.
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

/// One animation frame's worth of background state (public so tests
/// can render the painter directly). [ValueNotifier] so the
/// [CustomPaint] repaints without rebuilding the widget tree.
/// [fluid] is the live fluid simulation, or null when it is quiet
/// (no pointer interaction in the last 7s) — the painter then skips
/// the fluid sampling entirely.
class SlatsFrame {
  final double time;
  final double intro;
  final FluidSim? fluid;

  const SlatsFrame({
    required this.time,
    required this.intro,
    this.fluid,
  });
}

/// One queued pointer splat, exactly like the panel's `splats` array:
/// [u]/[v] is the UV point, [du]/[dv] the pointer velocity (screen
/// heights per event), [turn] is null for a drag splat or the splash
/// angle (radians) for a tap.
class _Splat {
  final double u;
  final double v;
  final double du;
  final double dv;
  final double? turn;

  const _Splat(this.u, this.v, this.du, this.dv, this.turn);
}

class _SlatsBackgroundState extends State<SlatsBackground>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<SlatsFrame> _frame = ValueNotifier<SlatsFrame>(
    const SlatsFrame(time: 0, intro: 0),
  );
  Duration _lastElapsed = Duration.zero;
  double _time = 0;
  double _elapsed = 0;
  double _introClock = 0;
  int _frameCount = 0;
  double _pendingFluidDt = 0;

  // Fluid simulation (built once the layout size is known).
  FluidSim? _fluid;
  double? _fluidAspect;
  Size? _size;

  // Pointer splats queued since the last frame (panel: `splats`).
  final List<_Splat> _splats = [];
  double _splashTurn = 0;
  double _fluidUntil = -1;
  bool _fluidDirty = false;

  // Pointer tracking (panel: `pointer`).
  Offset? _pointerPos;
  bool _pointerTracked = false;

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
    _elapsed += dt;
    _pendingFluidDt += dt;
    // Web: time += dt * speed (0.3); introClock += dt / 2.6s.
    _time += dt * SlatsPainter.speed;
    _introClock = (_introClock + dt / SlatsPainter.introDuration)
        .clamp(0.0, 1.0);

    // (Re)build the fluid grid when the layout aspect changes.
    final size = _size;
    if (size != null && size.width > 0 && size.height > 0) {
      final aspect = size.width / size.height;
      if (_fluid == null || _fluidAspect != aspect) {
        _fluid = FluidSim.forSize(size.width, size.height);
        _fluidAspect = aspect;
        _fluidDirty = false;
        _splats.clear();
      }
    }

    // ~30fps is plenty for this slow wave; skip every other vsync.
    _frameCount++;
    if (_frameCount % 2 != 0) return;

    final fluid = _fluid;
    if (fluid != null && _splats.isNotEmpty) {
      _applySplats(fluid, size);
      _splats.clear();
      _fluidDirty = true;
    }
    final fluidActive = fluid != null && _elapsed < _fluidUntil;
    if (fluid != null) {
      if (fluidActive) {
        // Panel clamps the fluid dt to [1/240, 1/30].
        final stepDt = _pendingFluidDt < 1 / 240
            ? 1 / 240
            : (_pendingFluidDt > 1 / 30 ? 1 / 30 : _pendingFluidDt);
        fluid.step(stepDt);
      } else if (_fluidDirty) {
        fluid.clear();
        _fluidDirty = false;
      }
    }
    _pendingFluidDt = 0;

    final t = _introClock;
    final intro = t < 0.5
        ? 4 * t * t * t
        : 1 - math.pow(-2 * t + 2, 3).toDouble() / 2;
    _frame.value = SlatsFrame(
      time: _time,
      intro: intro,
      fluid: fluidActive ? fluid : null,
    );
  }

  /// Drain the queued splats into the fluid field, exactly like the
  /// panel's frame loop (move splat, or 3-jet splash on tap).
  void _applySplats(FluidSim fluid, Size? size) {
    final h = size?.height ?? 1;
    final radius = math.pow(SlatsPainter.cursorSize / h, 2) * 0.35;
    for (final sp in _splats) {
      if (sp.turn == null) {
        // Drag: velocity splat (SPLAT_FORCE) + ink 0.13.
        fluid.splatVelocity(
          sp.u,
          sp.v,
          sp.du * FluidSim.splatForce,
          sp.dv * FluidSim.splatForce,
          radius,
        );
        fluid.splatInk(sp.u, sp.v, 0.13, radius);
        continue;
      }
      // Tap splash: three jets at 120° that spin the fluid outward,
      // plus a 0.45 ink splat at the centre.
      final turn = sp.turn!;
      final jet = radius * 0.55;
      final reach = math.sqrt(jet * 0.5) * 1.9;
      const push = FluidSim.splatForce * 0.08;
      for (var j = 0; j < FluidSim.splashJets; j++) {
        final angle = turn + (j / FluidSim.splashJets) * math.pi * 2;
        final dx = math.cos(angle);
        final dy = math.sin(angle);
        final pu = sp.u + (dx * reach) / fluid.aspect;
        final pv = sp.v + dy * reach;
        final spinX = (dx - dy) * math.sqrt1_2 * push;
        final spinY = (dy + dx) * math.sqrt1_2 * push;
        fluid.splatVelocity(pu, pv, spinX, spinY, jet);
        fluid.splatInk(pu, pv, 0.75, jet);
      }
      fluid.splatInk(sp.u, sp.v, 0.45, radius);
    }
  }

  /// Queue a splat (panel: `queue`). Keeps the fluid alive for
  /// max(1.5, trail * 5) seconds after the last splat.
  void _queue(double u, double v, double du, double dv, double? turn) {
    if (_splats.length > 32) _splats.removeAt(0);
    _splats.add(_Splat(u, v, du, dv, turn));
    _fluidUntil = _elapsed + FluidSim.activeWindow;
  }

  /// UV location of a pointer event (panel: `locate`).
  ({double u, double v, bool inside}) _locate(Offset pos) {
    final size = _size;
    if (size == null || size.width <= 0 || size.height <= 0) {
      return (u: 0, v: 0, inside: false);
    }
    final x = pos.dx;
    final y = pos.dy;
    return (
      u: x / size.width,
      v: 1 - y / size.height,
      inside: x >= 0 &&
          y >= 0 &&
          x <= size.width &&
          y <= size.height,
    );
  }

  void _onPointerDown(PointerDownEvent e) {
    // Panel: tap queues a splash (turn rotates by 2.39996 each tap).
    // It does NOT set the move-tracking position.
    if (_fluid == null) return;
    final spot = _locate(e.localPosition);
    if (!spot.inside) return;
    _splashTurn += 2.39996;
    _queue(spot.u, spot.v, 0, 0, _splashTurn);
    _pushFrame();
  }

  void _onPointerMove(PointerMoveEvent e) {
    final size = _size;
    if (_fluid == null || size == null) {
      _pointerTracked = false;
      return;
    }
    final spot = _locate(e.localPosition);
    if (!spot.inside) {
      _pointerTracked = false;
      return;
    }
    if (_pointerTracked && _pointerPos != null) {
      final prev = _pointerPos!;
      if (e.localPosition.dx != prev.dx ||
          e.localPosition.dy != prev.dy) {
        _queue(
          spot.u,
          spot.v,
          (e.localPosition.dx - prev.dx) / size.height,
          (prev.dy - e.localPosition.dy) / size.height,
          null,
        );
      }
    }
    _pointerPos = e.localPosition;
    _pointerTracked = true;
    _pushFrame();
  }

  void _onPointerUp(PointerUpEvent e) {
    _pointerPos = null;
    _pointerTracked = false;
    _pushFrame();
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _pointerPos = null;
    _pointerTracked = false;
    _pushFrame();
  }

  void _pushFrame() {
    final f = _frame.value;
    _frame.value = SlatsFrame(
      time: f.time,
      intro: f.intro,
      fluid: f.fluid,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (size.width > 0 && size.height > 0) _size = size;
        return Listener(
          // Translucent: react to touches anywhere (even empty
          // background) while letting them pass through to buttons,
          // fields and lists.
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
      },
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
    final fluid = f.fluid;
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

        // Fluid flow + ink at this slat (field shader: flow =
        // velocity * fluidTexel * size, ink = ink field). When the
        // fluid is quiet there is no flow and no ink.
        var flowX = 0.0;
        var flowY = 0.0;
        var ink = 0.0;
        if (fluid != null) {
          final uvX = _clamp(cx / w, 0.0, 1.0);
          final uvY = _clamp(1 - cy / h, 0.0, 1.0);
          final sample = fluid.sample(uvX, uvY);
          flowX = sample.$1 * (w / fluid.w);
          flowY = sample.$2 * (h / fluid.h);
          ink = sample.$3;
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
