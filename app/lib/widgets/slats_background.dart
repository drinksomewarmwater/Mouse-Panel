import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Animated "MicroSlats" background, recreating the web panel's
/// React Bits effect (canvas #bg-slats) in Flutter.
///
/// A full-screen grid of small rounded slats (pill shapes) in dark blue
/// #202160 on a black #000000 background. A slow idle wave travels
/// across the grid (speed 0.3, direction 250 degrees) making slats
/// gently swell and brighten; slats near a finger/drag tilt and swell
/// with a light glint #b2afaf, fading out after the touch lifts
/// (trail). A 2.6s intro fades the effect in at app start.
///
/// Wrap the whole app (or a screen) in [SlatsBackground]; it paints
/// behind [child] and observes pointer events without absorbing them,
/// so scrolling, taps and text fields keep working. The slats are drawn
/// with a single [CustomPaint] driven by a ticker, so only the
/// background repaints — [child] is not rebuilt on animation ticks.
class SlatsBackground extends StatefulWidget {
  final Widget child;

  const SlatsBackground({super.key, required this.child});

  @override
  State<SlatsBackground> createState() => _SlatsBackgroundState();
}

/// One animation frame's worth of background state, pushed through a
/// [ValueNotifier] so the [CustomPaint] repaints without rebuilding
/// the widget tree.
class _SlatsFrame {
  final double time;
  final Offset? pointer;
  final double energy;
  final double intro;

  const _SlatsFrame({
    required this.time,
    required this.pointer,
    required this.energy,
    required this.intro,
  });
}

class _SlatsBackgroundState extends State<SlatsBackground>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<_SlatsFrame> _frame = ValueNotifier<_SlatsFrame>(
    const _SlatsFrame(time: 0, pointer: null, energy: 0, intro: 0),
  );
  Duration _lastElapsed = Duration.zero;
  Offset? _pointerPos;
  double _energy = 0;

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
    final dt =
        (elapsed - _lastElapsed).inMilliseconds / 1000.0;
    _lastElapsed = elapsed;
    // Fade the touch energy out after the finger lifts (trail).
    if (_pointerPos == null && _energy > 0) {
      _energy = (_energy - dt / 1.2).clamp(0.0, 1.0);
    }
    final t = elapsed.inMilliseconds / 1000.0;
    final introRaw = (t / 2.6).clamp(0.0, 1.0);
    // Ease-out cubic for the 2.6s intro.
    final intro = 1 - math.pow(1 - introRaw, 3).toDouble();
    _frame.value = _SlatsFrame(
      time: t,
      pointer: _pointerPos,
      energy: _energy,
      intro: intro,
    );
  }

  void _onPointerDown(PointerDownEvent e) {
    _pointerPos = e.localPosition;
    _energy = 1;
    _pushFrame();
  }

  void _onPointerMove(PointerMoveEvent e) {
    _pointerPos = e.localPosition;
    _energy = 1;
    _pushFrame();
  }

  void _onPointerUp(PointerUpEvent e) {
    _pointerPos = null;
    _pushFrame();
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _pointerPos = null;
    _pushFrame();
  }

  void _pushFrame() {
    final f = _frame.value;
    _frame.value = _SlatsFrame(
      time: f.time,
      pointer: _pointerPos,
      energy: _energy,
      intro: f.intro,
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
            child: CustomPaint(painter: _SlatsPainter(_frame)),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _SlatsPainter extends CustomPainter {
  final ValueNotifier<_SlatsFrame> frame;

  _SlatsPainter(this.frame) : super(repaint: frame);

  // Web MicroSlats settings (preset swell): slatWidth 5, slatHeight 15,
  // gap 3, scale 1.5 -> effective 7.5 x 22.5, gap 4.5 (logical px).
  static const double _slatW = 7.5;
  static const double _slatH = 22.5;
  static const double _gap = 4.5;

  /// Touch influence radius (web cursorSize 40, scaled for fingers).
  static const double _cursorRadius = 90.0;

  static const Color _slatColor = Color(0xFF202160);
  static const Color _glintColor = Color(0xFFB2AFAF);

  /// Precomputed slat -> glint gradient so per-slat color is a cheap
  /// palette lookup instead of a lerp allocation.
  static final List<Color> _palette = List<Color>.generate(
    64,
    (i) => Color.lerp(_slatColor, _glintColor, i / 63)!,
  );

  /// Idle wave: direction 250 degrees, slow travel (web speed 0.3).
  static const double _waveDir = 250 * math.pi / 180;
  static const double _wavelength = 260.0;
  static const double _waveSpeed = 25.0; // logical px per second.
  static final double _cosD = math.cos(_waveDir);
  static final double _sinD = math.sin(_waveDir);

  @override
  void paint(Canvas canvas, Size size) {
    final f = frame.value;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black,
    );
    const pitchX = _slatW + _gap;
    const pitchY = _slatH + _gap;
    final cols = ((size.width + _gap) / pitchX).ceil() + 1;
    final rows = ((size.height + _gap) / pitchY).ceil() + 1;
    final originX = (size.width - (cols * pitchX - _gap)) / 2;
    final originY = (size.height - (rows * pitchY - _gap)) / 2;
    const omega = 2 * math.pi * _waveSpeed / _wavelength;
    final pointer = f.pointer;
    final energy = f.energy;
    final intro = f.intro;
    final paint = Paint();
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        final cx = originX + i * pitchX + _slatW / 2;
        final cy = originY + j * pitchY + _slatH / 2;
        // Idle wave: traveling sine along direction 250 degrees.
        final proj = cx * _cosD + cy * _sinD;
        final phase = (proj * 2 * math.pi / _wavelength) - f.time * omega;
        final wave = (math.sin(phase) + 1) / 2; // 0..1
        // Touch influence: Gaussian falloff around the finger.
        var influence = 0.0;
        var tilt = 0.0;
        if (pointer != null && energy > 0.01) {
          final dx = cx - pointer.dx;
          final dy = cy - pointer.dy;
          final d2 = dx * dx + dy * dy;
          influence =
              energy * math.exp(-d2 / (_cursorRadius * _cursorRadius));
          if (influence > 0.01) {
            // Slats lean away from the finger, like a ripple.
            tilt = influence * 0.32 * (dx / _cursorRadius).clamp(-1.0, 1.0);
          }
        }
        final scale = 1 + wave * 0.10 + influence * 0.55;
        final w = _slatW * scale;
        final h = _slatH * scale;
        // Light: idle wave shimmer + strong glint near the finger.
        final light = (wave * 0.30 + influence * 0.85).clamp(0.0, 1.0);
        final base = _palette[(light * 63).round()];
        paint.color = intro >= 1 ? base : base.withOpacity(intro);
        final rect = Rect.fromCenter(
          center: Offset(cx, cy),
          width: w,
          height: h,
        );
        final rrect = RRect.fromRectAndRadius(
          rect,
          Radius.circular(w / 2),
        );
        if (tilt.abs() > 0.02) {
          canvas.save();
          canvas.translate(cx, cy);
          canvas.rotate(tilt);
          canvas.translate(-cx, -cy);
          canvas.drawRRect(rrect, paint);
          canvas.restore();
        } else {
          canvas.drawRRect(rrect, paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SlatsPainter oldDelegate) => false;
}
