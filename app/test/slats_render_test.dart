import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mouse_panel/widgets/slats_background.dart';

/// Renders the SlatsPainter directly (no widget framework, no ticker)
/// and saves PNGs, so the result can be inspected visually and
/// compared with the web panel's MicroSlats background.
void main() {
  test('render slats painter to PNG', () async {
    const size = Size(412, 915);
    // A few moments after the intro, plus a later moment (wave moves).
    for (final t in [3.0, 9.0]) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, size.width, size.height),
      );
      final frame = ValueNotifier<SlatsFrame>(
        SlatsFrame(time: t, intro: 1.0, trail: const []),
      );
      SlatsPainter(frame).paint(canvas, size);
      final picture = recorder.endRecording();
      final image = await picture.toImage(
        size.width.toInt(),
        size.height.toInt(),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/tmp/slats-app-t${t.toInt()}.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      frame.dispose();
    }
    // One frame with a finger drag trail across the middle, to check
    // the ink glow near the pointer.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, size.width, size.height),
    );
    final trail = <TrailSample>[
      for (var i = 0; i < 12; i++)
        TrailSample(
          Offset(60.0 + i * 26, 450.0 + (i % 2 == 0 ? 6.0 : -6.0)),
          const Offset(900, 0),
          0.13,
          (11 - i) * 0.016,
        ),
    ];
    final frame = ValueNotifier<SlatsFrame>(
      SlatsFrame(time: 6.0, intro: 1.0, trail: trail),
    );
    SlatsPainter(frame).paint(canvas, size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      size.width.toInt(),
      size.height.toInt(),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('/tmp/slats-app-touch.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    frame.dispose();
  });
}
