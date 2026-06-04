import 'package:flutter/material.dart';
import 'services/keypoint_extractor_channel.dart';

class KeypointSkeletonPainter extends CustomPainter {
  final KeypointResult keypoints;
  final Color color;
  final bool isFrontCamera;

  const KeypointSkeletonPainter({
    required this.keypoints,
    required this.color,
    this.isFrontCamera = false,
  });

  static const _poseBones = <List<int>>[
    [11, 12],
    [11, 13],
    [13, 15],
    [12, 14],
    [14, 16],
    [11, 23],
    [12, 24],
    [23, 24],
    [23, 25],
    [25, 27],
    [24, 26],
    [26, 28],
  ];

  static const _handBones = <List<int>>[
    [0, 1],
    [1, 2],
    [2, 3],
    [3, 4],
    [0, 5],
    [5, 6],
    [6, 7],
    [7, 8],
    [5, 9],
    [9, 10],
    [10, 11],
    [11, 12],
    [9, 13],
    [13, 14],
    [14, 15],
    [15, 16],
    [13, 17],
    [0, 17],
    [17, 18],
    [18, 19],
    [19, 20],
  ];

  static const _fingerColors = <Color>[
    Color(0xFFFF5252),
    Color(0xFFFFEB3B),
    Color(0xFF00E5FF),
    Color(0xFF00E676),
    Color(0xFFE040FB),
  ];

  Paint _stroke(Color c, double width) => Paint()
    ..color = c
    ..strokeWidth = width
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  Paint _fill(Color c) => Paint()
    ..color = c
    ..style = PaintingStyle.fill;

  Offset _point(double x, double y, Size size) {
    final px = isFrontCamera ? (1.0 - x) * size.width : x * size.width;
    return Offset(px, y * size.height);
  }

  Offset _posePoint(int index, Size size) {
    final pose = keypoints.pose!;
    return _point(pose[index * 4], pose[index * 4 + 1], size);
  }

  Offset _handPoint(List<double> hand, int index, Size size) {
    return _point(hand[index * 3], hand[index * 3 + 1], size);
  }

  void _drawPose(Canvas canvas, Size size) {
    if (keypoints.pose == null) return;

    final paint = _stroke(color, 2.4);
    for (final bone in _poseBones) {
      canvas.drawLine(
        _posePoint(bone[0], size),
        _posePoint(bone[1], size),
        paint,
      );
    }

    for (final index in {11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28}) {
      canvas.drawCircle(_posePoint(index, size), 3.2, _fill(color));
    }
  }

  void _drawHand(Canvas canvas, Size size, List<double>? rawHand) {
    if (rawHand == null || rawHand.every((v) => v == 0.0)) return;
    final hand = rawHand;

    for (var i = 0; i < _handBones.length; i++) {
      final bone = _handBones[i];
      final colorIndex = switch (bone[1]) {
        <= 4 => 0,
        <= 8 => 1,
        <= 12 => 2,
        <= 16 => 3,
        _ => 4,
      };
      canvas.drawLine(
        _handPoint(hand, bone[0], size),
        _handPoint(hand, bone[1], size),
        _stroke(_fingerColors[colorIndex], 2.2),
      );
    }

    for (var i = 0; i < 21; i++) {
      final p = _handPoint(hand, i, size);
      canvas.drawCircle(p, i == 0 ? 3.4 : 2.6, _fill(Colors.white));
      canvas.drawCircle(p, i == 0 ? 2.4 : 1.8, _fill(color));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    _drawPose(canvas, size);
    _drawHand(canvas, size, keypoints.left?.toList());
    _drawHand(canvas, size, keypoints.right?.toList());
  }

  @override
  bool shouldRepaint(KeypointSkeletonPainter oldDelegate) {
    return oldDelegate.keypoints != keypoints ||
        oldDelegate.color != color ||
        oldDelegate.isFrontCamera != isFrontCamera;
  }
}
