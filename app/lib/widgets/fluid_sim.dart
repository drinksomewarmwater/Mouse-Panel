import 'dart:math' as math;
import 'dart:typed_data';

/// CPU port of the MicroSlats fluid simulation — the exact pipeline
/// from panel/index.html's vanilla-WebGL2 port of the React Bits
/// MicroSlats component (MIT + Commons Clause, shaders copied verbatim
/// from MicroSlats.jsx), with the panel's exact settings.
///
/// The panel runs this on the GPU (96x~213 half-float textures); here
/// it runs on the CPU in Float32List grids, same constants, same
/// formulas, same order of passes:
///
///   FLUID_SIZE = 96 (short side of the grid, aspect-matched),
///   PRESSURE_STEPS = 16 Jacobi iterations,
///   SPLAT_FORCE = 6900, SPLASH_JETS = 3,
///   swirl = 0, so the curl/vorticity passes are skipped exactly as
///   the panel skips them (`if (s.swirl > 0)`),
///   trail = 1.4 -> fade = 1 / 1.4 per second.
///
/// One step (the panel's `stepFluid`, same order):
///   1. divergence (mirrored velocity at the edges),
///   2. pressure decay x0.8, then 16 Jacobi iterations,
///   3. gradient subtraction (projection),
///   4. semi-Lagrangian advection of velocity (fade * 1.4),
///   5. semi-Lagrangian advection of ink (fade).
///
/// UV space: u = x / width, v = 1 - y / height (v = 0 is the bottom
/// of the screen, matching the WebGL fluid textures). Grid row j = 0
/// is v = 0. A splat at (u, v) adds a Gaussian (aspect-corrected,
/// radius in UV^2) to the field, exactly like the panel's splat
/// shader. Sampling is bilinear with CLAMP_TO_EDGE, like GLSL
/// texture() with LINEAR filtering.
///
/// The fluid is only stepped while it is "active" (the panel keeps it
/// alive for max(1.5, trail * 5) = 7s after the last splat); when it
/// goes quiet the fields are cleared, exactly like the panel's
/// `clearFluid`. The caller (SlatsBackground) owns that timing.
class FluidSim {
  // ---- panel constants (verbatim) ----
  static const int fluidSize = 96;
  static const int pressureSteps = 16;
  static const double splatForce = 6900;
  static const int splashJets = 3;
  static const double trail = 1.4;

  /// Active window after the last splat, seconds
  /// (panel: Math.max(1.5, trail * 5)).
  static const double activeWindow = 7.0;

  final int w;
  final int h;
  final double aspect;

  // Ping-pong fields: read/write pairs, swapped after each pass.
  late Float32List _vxR, _vxW, _vyR, _vyW;
  late Float32List _inkR, _inkW;
  late Float32List _pR, _pW;
  late Float32List _div;

  FluidSim._(this.w, this.h, this.aspect) {
    final n = w * h;
    _vxR = Float32List(n);
    _vxW = Float32List(n);
    _vyR = Float32List(n);
    _vyW = Float32List(n);
    _inkR = Float32List(n);
    _inkW = Float32List(n);
    _pR = Float32List(n);
    _pW = Float32List(n);
    _div = Float32List(n);
  }

  /// Grid for a canvas of [width] x [height] logical px, exactly
  /// like the panel's buildFluid().
  factory FluidSim.forSize(double width, double height) {
    final aspect = width / height;
    final w = math.max(
      8,
      (aspect >= 1 ? fluidSize * aspect : fluidSize).round(),
    );
    final h = math.max(
      8,
      (aspect >= 1 ? fluidSize : fluidSize / aspect).round(),
    );
    return FluidSim._(w, h, aspect);
  }

  double get texelX => 1 / w;
  double get texelY => 1 / h;

  // ---- splats (panel's splat shader, in place) ----

  /// Add [value] * Gaussian falloff to [field] around UV point
  /// (u, v). Offset.x is aspect-corrected, like the shader.
  void _splat(
    Float32List field,
    double u,
    double v,
    double value,
    double radius,
  ) {
    // Falloff below ~0.001 is invisible: d2 < radius * ln(1000).
    final ext = math.sqrt(radius * 6.9);
    var i0 = ((u - ext / aspect) * w - 0.5).ceil();
    var i1 = ((u + ext / aspect) * w - 0.5).floor();
    var j0 = ((v - ext) * h - 0.5).ceil();
    var j1 = ((v + ext) * h - 0.5).floor();
    if (i0 < 0) i0 = 0;
    if (i1 >= w) i1 = w - 1;
    if (j0 < 0) j0 = 0;
    if (j1 >= h) j1 = h - 1;
    for (var j = j0; j <= j1; j++) {
      final dy = (j + 0.5) / h - v;
      final row = j * w;
      for (var i = i0; i <= i1; i++) {
        var ox = (i + 0.5) / w - u;
        ox *= aspect;
        final d2 = ox * ox + dy * dy;
        final falloff = math.exp(-d2 / radius);
        if (falloff < 0.001) continue;
        field[row + i] += value * falloff;
      }
    }
  }

  /// Velocity splat (panel: splat(fluid.velocity, point, value, radius)).
  void splatVelocity(
    double u,
    double v,
    double vx,
    double vy,
    double radius,
  ) {
    _splat(_vxR, u, v, vx, radius);
    _splat(_vyR, u, v, vy, radius);
  }

  /// Ink splat (panel: splat(fluid.ink, point, [value, 0, 0], radius)).
  void splatInk(double u, double v, double value, double radius) {
    _splat(_inkR, u, v, value, radius);
  }

  // ---- one fluid step (panel's stepFluid) ----

  /// Advance the simulation by [dt] seconds (already clamped to
  /// [1/240, 1/30] by the caller, like the panel's frame loop).
  void step(double dt) {
    final fade = 1 / math.max(0.1, math.min(10, trail));
    _divergence();
    // Pressure decay x0.8, then Jacobi.
    for (var i = 0; i < _pR.length; i++) {
      _pW[i] = _pR[i] * 0.8;
    }
    _swapP();
    for (var iter = 0; iter < pressureSteps; iter++) {
      _pressureJacobi();
      _swapP();
    }
    _project();
    _swapVel();
    // Advect velocity with the (just projected) velocity field, then
    // advect ink with the NEW velocity — same order as the panel
    // (velocity advect swaps before the ink advect reads velocity).
    _advect(_vxR, _vyR, _vxR, _vyR, _vxW, _vyW, fade * 1.4, dt);
    _swapVel();
    _advect(_vxR, _vyR, _inkR, null, _inkW, null, fade, dt);
    _swapInk();
  }

  void _swapVel() {
    var t = _vxR;
    _vxR = _vxW;
    _vxW = t;
    t = _vyR;
    _vyR = _vyW;
    _vyW = t;
  }

  void _swapInk() {
    final t = _inkR;
    _inkR = _inkW;
    _inkW = t;
  }

  void _swapP() {
    final t = _pR;
    _pR = _pW;
    _pW = t;
  }

  /// Divergence of the velocity field (panel's divergenceFragment).
  /// Edges mirror the velocity (no through-flow).
  void _divergence() {
    for (var j = 0; j < h; j++) {
      final row = j * w;
      for (var i = 0; i < w; i++) {
        final idx = row + i;
        final vx = _vxR[idx];
        final vy = _vyR[idx];
        final left = i == 0 ? -vx : _vxR[idx - 1];
        final right = i == w - 1 ? -vx : _vxR[idx + 1];
        final top = j == h - 1 ? -vy : _vyR[idx + w];
        final bottom = j == 0 ? -vy : _vyR[idx - w];
        _div[idx] = 0.5 * ((right - left) + (top - bottom));
      }
    }
  }

  /// One Jacobi iteration for pressure (panel's pressureFragment).
  /// Neighbour reads clamp to the edge texel, like texture().
  void _pressureJacobi() {
    // Interior (no edge checks).
    for (var j = 1; j < h - 1; j++) {
      final row = j * w;
      for (var i = 1; i < w - 1; i++) {
        final idx = row + i;
        _pW[idx] = (_pR[idx - 1] +
                _pR[idx + 1] +
                _pR[idx - w] +
                _pR[idx + w] -
                _div[idx]) *
            0.25;
      }
    }
    // Borders (clamped reads = own value).
    for (var i = 0; i < w; i++) {
      // Bottom row j = 0: bottom neighbour is self.
      var idx = i;
      _pW[idx] = (_pR[idx == 0 ? 0 : idx - 1] +
              _pR[idx == w - 1 ? w - 1 : idx + 1] +
              _pR[idx + w] +
              _pR[idx] -
              _div[idx]) *
          0.25;
      // Top row j = h - 1: top neighbour is self.
      idx = (h - 1) * w + i;
      _pW[idx] = (_pR[idx == (h - 1) * w ? idx : idx - 1] +
              _pR[idx == h * w - 1 ? idx : idx + 1] +
              _pR[idx] +
              _pR[idx - w] -
              _div[idx]) *
          0.25;
    }
    for (var j = 1; j < h - 1; j++) {
      // Left column i = 0: left neighbour is self.
      var idx = j * w;
      _pW[idx] = (_pR[idx] +
              _pR[idx + 1] +
              _pR[idx - w] +
              _pR[idx + w] -
              _div[idx]) *
          0.25;
      // Right column i = w - 1: right neighbour is self.
      idx = j * w + w - 1;
      _pW[idx] = (_pR[idx - 1] +
              _pR[idx] +
              _pR[idx - w] +
              _pR[idx + w] -
              _div[idx]) *
          0.25;
    }
  }

  /// Gradient subtraction (panel's projectFragment): velocity -=
  /// grad(pressure), with clamped pressure reads at the edges.
  void _project() {
    for (var j = 0; j < h; j++) {
      final row = j * w;
      for (var i = 0; i < w; i++) {
        final idx = row + i;
        final p = _pR[idx];
        final pLeft = i == 0 ? p : _pR[idx - 1];
        final pRight = i == w - 1 ? p : _pR[idx + 1];
        final pTop = j == h - 1 ? p : _pR[idx + w];
        final pBottom = j == 0 ? p : _pR[idx - w];
        _vxW[idx] = _vxR[idx] - (pRight - pLeft);
        _vyW[idx] = _vyR[idx] - (pTop - pBottom);
      }
    }
  }

  /// Semi-Lagrangian advection (panel's advectFragment): sample
  /// [srcX]/[srcY] (or [srcX] alone when [srcY] is null, for ink)
  /// at `from = uv - dt * vel(uv) * texel`, then divide by
  /// (1 + fade * dt). [velX]/[velY] supply the velocity used for
  /// `from`; [dstX]/[dstY] receive the result ([dstY] null = ink).
  void _advect(
    Float32List velX,
    Float32List velY,
    Float32List srcX,
    Float32List? srcY,
    Float32List dstX,
    Float32List? dstY,
    double fade,
    double dt,
  ) {
    final denom = 1 + fade * dt;
    for (var j = 0; j < h; j++) {
      final v = (j + 0.5) / h;
      final row = j * w;
      for (var i = 0; i < w; i++) {
        final u = (i + 0.5) / w;
        final idx = row + i;
        final vx = _sample(velX, u, v);
        final vy = _sample(velY, u, v);
        final fromU = u - dt * vx * texelX;
        final fromV = v - dt * vy * texelY;
        dstX[idx] = _sample(srcX, fromU, fromV) / denom;
        if (srcY != null && dstY != null) {
          dstY[idx] = _sample(srcY, fromU, fromV) / denom;
        }
      }
    }
  }

  /// Bilinear sample of [field] at UV (u, v), CLAMP_TO_EDGE, like
  /// GLSL texture() with LINEAR filtering.
  double _sample(Float32List field, double u, double v) {
    final x = u * w - 0.5;
    final y = v * h - 0.5;
    final i0 = x.floor();
    final j0 = y.floor();
    final fx = x - i0;
    final fy = y - j0;
    final i0c = i0 < 0 ? 0 : (i0 >= w ? w - 1 : i0);
    final i1c = i0 + 1 < 0 ? 0 : (i0 + 1 >= w ? w - 1 : i0 + 1);
    final j0c = j0 < 0 ? 0 : (j0 >= h ? h - 1 : j0);
    final j1c = j0 + 1 < 0 ? 0 : (j0 + 1 >= h ? h - 1 : j0 + 1);
    final a = field[j0c * w + i0c];
    final b = field[j0c * w + i1c];
    final c = field[j1c * w + i0c];
    final d = field[j1c * w + i1c];
    return (a * (1 - fx) + b * fx) * (1 - fy) +
        (c * (1 - fx) + d * fx) * fy;
  }

  /// Sample velocity (x, y) and ink at UV (u, v) — what the field
  /// shader reads per slat. Returns (velX, velY, ink).
  (double, double, double) sample(double u, double v) {
    return (
      _sample(_vxR, u, v),
      _sample(_vyR, u, v),
      _sample(_inkR, u, v),
    );
  }

  /// Zero velocity, ink and pressure (panel's clearFluid).
  void clear() {
    _vxR.fillRange(0, _vxR.length, 0);
    _vxW.fillRange(0, _vxW.length, 0);
    _vyR.fillRange(0, _vyR.length, 0);
    _vyW.fillRange(0, _vyW.length, 0);
    _inkR.fillRange(0, _inkR.length, 0);
    _inkW.fillRange(0, _inkW.length, 0);
    _pR.fillRange(0, _pR.length, 0);
    _pW.fillRange(0, _pW.length, 0);
  }
}
