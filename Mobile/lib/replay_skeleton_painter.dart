import 'package:flutter/material.dart';

class ReplaySkeletonPainter extends CustomPainter {
  final List<double> frame;
  final Color color;

  const ReplaySkeletonPainter({
    required this.frame,
    this.color = const Color(0xFF7C6FCD),
  });

  // Pose landmark indices matching MediaPipe / ML Kit ordering.
  // Each landmark occupies 4 values: [x, y, z, visibility].
  static const _bodyBones = [
    [11, 12], // shoulders
    [11, 23], [12, 24], [23, 24], // torso
    [11, 13], [13, 15], // left arm
    [15, 21], [15, 19], [15, 17], [19, 17], // left hand tips
    [12, 14], [14, 16], // right arm
    [16, 22], [16, 20], [16, 18], [20, 18], // right hand tips
    [23, 25], [25, 27], [27, 29], [29, 31], [27, 31], // left leg/foot
    [24, 26], [26, 28], [28, 30], [30, 32], [28, 32], // right leg/foot
  ];

  static const _majorJoints = {11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28};

  // Hand connections (MediaPipe 21-landmark topology).
  static const _handBones = [
    [0, 1], [1, 2], [2, 3], [3, 4], // thumb
    [0, 5], [5, 6], [6, 7], [7, 8], // index
    [0, 9], [9, 10], [10, 11], [11, 12], // middle
    [0, 13], [13, 14], [14, 15], [15, 16], // ring
    [0, 17], [17, 18], [18, 19], [19, 20], // pinky
    [5, 9], [9, 13], [13, 17], // knuckle bar
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (frame.length < 132) return;

    final bonePaint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final jointPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    // Body skeleton
    for (final bone in _bodyBones) {
      final ai = bone[0] * 4;
      final bi = bone[1] * 4;
      if (ai + 3 >= 132 || bi + 3 >= 132) continue;
      if (frame[ai + 3] < 0.3 || frame[bi + 3] < 0.3) continue;
      canvas.drawLine(
        Offset(frame[ai] * size.width, frame[ai + 1] * size.height),
        Offset(frame[bi] * size.width, frame[bi + 1] * size.height),
        bonePaint,
      );
    }
    for (int i = 0; i < 33; i++) {
      final off = i * 4;
      if (frame[off + 3] < 0.3) continue;
      final r = _majorJoints.contains(i) ? 5.0 : 3.0;
      canvas.drawCircle(
          Offset(frame[off] * size.width, frame[off + 1] * size.height),
          r,
          jointPaint);
    }

    // Hands (left = offset 132, right = offset 195)
    if (frame.length >= 195) _drawHand(canvas, size, 132, bonePaint, jointPaint);
    if (frame.length >= 258) _drawHand(canvas, size, 195, bonePaint, jointPaint);
  }

  void _drawHand(Canvas canvas, Size size, int offset, Paint bone, Paint joint) {
    // Skip if hand is all zeros
    double sum = 0;
    final end = (offset + 63).clamp(0, frame.length);
    for (int i = offset; i < end; i++) {
      sum += frame[i].abs();
    }
    if (sum < 0.01) return;

    for (final b in _handBones) {
      final ai = offset + b[0] * 3;
      final bi = offset + b[1] * 3;
      if (ai + 1 >= frame.length || bi + 1 >= frame.length) continue;
      canvas.drawLine(
        Offset(frame[ai] * size.width, frame[ai + 1] * size.height),
        Offset(frame[bi] * size.width, frame[bi + 1] * size.height),
        bone,
      );
    }
    for (int j = 0; j < 21; j++) {
      final i = offset + j * 3;
      if (i + 1 >= frame.length) break;
      canvas.drawCircle(
          Offset(frame[i] * size.width, frame[i + 1] * size.height),
          3.0,
          joint);
    }
  }

  @override
  bool shouldRepaint(ReplaySkeletonPainter old) =>
      old.frame != frame || old.color != color;
}
