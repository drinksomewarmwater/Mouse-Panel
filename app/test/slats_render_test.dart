import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mouse_panel/widgets/fluid_sim.dart';
import 'package:mouse_panel/widgets/slats_background.dart';

/// Renders the SlatsPainter directly (no widget framework, no ticker)
/// and saves PNGs, so the result can be inspected visually and
/// compared with the web panel's MicroSlats background.
Future<void> _save(
  SlatsFrame frame,
  Size size,
  String name,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, size.width, size.height));
  final notifier = ValueNotifier<SlatsFrame>(frame);
  SlatsPainter(notifier).paint(canvas, size);
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.toInt(), size.height.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  await File('/tmp/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  notifier.dispose();
}

/// Apply a tap splash at UV (u, v), exactly like the panel's frame
/// loop (3 jets + centre ink splat).
void _tapSplash(FluidSim fluid, double u, double v, double turn, double h) {
  final radius = math.pow(SlatsPainter.cursorSize / h, 2) * 0.35;
  final jet = radius * 0.55;
  final reach = math.sqrt(jet * 0.5) * 1.9;
  const push = FluidSim.splatForce * 0.08;
  for (var j = 0; j < FluidSim.splashJets; j++) {
    final angle = turn + (j / FluidSim.splashJets) * math.pi * 2;
    final dx = math.cos(angle);
    final dy = math.sin(angle);
    final pu = u + (dx * reach) / fluid.aspect;
    final pv = v + dy * reach;
    final spinX = (dx - dy) * math.sqrt1_2 * push;
    final spinY = (dy + dx) * math.sqrt1_2 * push;
    fluid.splatVelocity(pu, pv, spinX, spinY, jet);
    fluid.splatInk(pu, pv, 0.75, jet);
  }
  fluid.splatInk(u, v, 0.45, radius);
}

void main() {
  test('render slats painter to PNG', () async {
    const size = Size(412, 915);
    // Idle wave: a few moments after the intro, plus a later moment.
    for (final t in [3.0, 9.0]) {
      await _save(
        SlatsFrame(time: t, intro: 1.0),
        size,
        'slats-app-t${t.toInt()}',
      );
    }

    // Tap splash at the centre, stepped a few frames so the fluid
    // has spread it: slats near the tap should brighten, swell and
    // be pushed aside, like the panel's 水花.
    final fluid = FluidSim.forSize(size.width, size.height);
    _tapSplash(fluid, 0.5, 0.5, 2.39996, size.height);
    for (var i = 0; i < 6; i++) {
      fluid.step(1 / 30);
    }
    await _save(
      SlatsFrame(time: 6.0, intro: 1.0, fluid: fluid),
      size,
      'slats-app-splash',
    );

    // A finger drag across the middle (move splats with velocity),
    // stepped so the ink trail has advected: a glowing trail.
    // Each splat is one pointermove event: 26 px since the last one,
    // so du = 26 / height (per event, NOT per second).
    final drag = FluidSim.forSize(size.width, size.height);
    final radius =
        math.pow(SlatsPainter.cursorSize / size.height, 2) * 0.35;
    for (var i = 0; i < 12; i++) {
      final u = (60.0 + i * 26) / size.width;
      final v = 1 - 450.0 / size.height;
      drag.splatVelocity(
          u, v, 26 / size.height * FluidSim.splatForce, 0, radius);
      drag.splatInk(u, v, 0.13, radius);
    }
    for (var i = 0; i < 4; i++) {
      drag.step(1 / 30);
    }
    await _save(
      SlatsFrame(time: 6.0, intro: 1.0, fluid: drag),
      size,
      'slats-app-touch',
    );
  });

  test('fluid sim: tap splash spreads and fades', () {
    final fluid = FluidSim.forSize(412, 915);
    // Before any splat the field is all zeros.
    final before = fluid.sample(0.5, 0.5);
    expect(before.$1, 0);
    expect(before.$2, 0);
    expect(before.$3, 0);
    // A tap splash puts ink + velocity at the centre.
    _tapSplash(fluid, 0.5, 0.5, 2.39996, 915);
    final hit = fluid.sample(0.5, 0.5);
    expect(hit.$3, greaterThan(0.1));
    // Stepping spreads the ink outward and fades it.
    var peak = hit.$3;
    for (var i = 0; i < 60; i++) {
      fluid.step(1 / 30);
    }
    final after = fluid.sample(0.5, 0.5);
    expect(after.$3, lessThan(peak));
    // Clearing zeroes the field again.
    fluid.clear();
    final cleared = fluid.sample(0.5, 0.5);
    expect(cleared.$1, 0);
    expect(cleared.$2, 0);
    expect(cleared.$3, 0);
  });
}
