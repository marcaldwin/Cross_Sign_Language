import 'dart:math';
import 'package:flutter/material.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

class SkeletonPainter extends CustomPainter {
  final List<Pose> poses;
  final List<Face> faces;
  final Size imageSize;
  final bool isFrontCamera;

  const SkeletonPainter({
    required this.poses,
    required this.faces,
    required this.imageSize,
    this.isFrontCamera = false,
  });

  // Per-region colors
  static const _coreColor   = Color(0xFF7C6FCD); // purple  — torso
  static const _leftColor   = Color(0xFF00BCD4); // cyan    — left arm/leg
  static const _rightColor  = Color(0xFFFF7043); // orange  — right arm/leg
  static const _thumbColor  = Color(0xFFFF5252); // red     — thumb
  static const _indexColor  = Color(0xFF00E5FF); // bright cyan — index
  static const _pinkyColor  = Color(0xFFAB47BC); // violet  — pinky
  static const _faceColor   = Color(0xFFEF5350); // red     — face

  Paint _stroke(Color c, {double w = 2.8}) => Paint()
    ..color = c
    ..strokeWidth = w
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  Paint _fill(Color c) => Paint()
    ..color = c
    ..style = PaintingStyle.fill;

  // Core: shoulders ↔ hips
  static const _coreBones = [
    [PoseLandmarkType.leftShoulder,  PoseLandmarkType.rightShoulder],
    [PoseLandmarkType.leftShoulder,  PoseLandmarkType.leftHip],
    [PoseLandmarkType.rightShoulder, PoseLandmarkType.rightHip],
    [PoseLandmarkType.leftHip,       PoseLandmarkType.rightHip],
  ];

  // Left arm + leg
  static const _leftBones = [
    [PoseLandmarkType.leftShoulder, PoseLandmarkType.leftElbow],
    [PoseLandmarkType.leftElbow,    PoseLandmarkType.leftWrist],
    [PoseLandmarkType.leftHip,      PoseLandmarkType.leftKnee],
    [PoseLandmarkType.leftKnee,     PoseLandmarkType.leftAnkle],
    [PoseLandmarkType.leftAnkle,    PoseLandmarkType.leftHeel],
    [PoseLandmarkType.leftHeel,     PoseLandmarkType.leftFootIndex],
    [PoseLandmarkType.leftAnkle,    PoseLandmarkType.leftFootIndex],
  ];

  // Right arm + leg
  static const _rightBones = [
    [PoseLandmarkType.rightShoulder, PoseLandmarkType.rightElbow],
    [PoseLandmarkType.rightElbow,    PoseLandmarkType.rightWrist],
    [PoseLandmarkType.rightHip,      PoseLandmarkType.rightKnee],
    [PoseLandmarkType.rightKnee,     PoseLandmarkType.rightAnkle],
    [PoseLandmarkType.rightAnkle,    PoseLandmarkType.rightHeel],
    [PoseLandmarkType.rightHeel,     PoseLandmarkType.rightFootIndex],
    [PoseLandmarkType.rightAnkle,    PoseLandmarkType.rightFootIndex],
  ];

  // Per-finger hand groups — [wrist/base, tip landmark]
  // ML Kit pose gives us: wrist, thumb, index, pinky (no middle/ring)
  static const _leftThumb  = [[PoseLandmarkType.leftWrist,  PoseLandmarkType.leftThumb]];
  static const _leftIndex  = [[PoseLandmarkType.leftWrist,  PoseLandmarkType.leftIndex]];
  static const _leftPinky  = [[PoseLandmarkType.leftWrist,  PoseLandmarkType.leftPinky],
                               [PoseLandmarkType.leftIndex,  PoseLandmarkType.leftPinky]];
  static const _rightThumb = [[PoseLandmarkType.rightWrist, PoseLandmarkType.rightThumb]];
  static const _rightIndex = [[PoseLandmarkType.rightWrist, PoseLandmarkType.rightIndex]];
  static const _rightPinky = [[PoseLandmarkType.rightWrist, PoseLandmarkType.rightPinky],
                               [PoseLandmarkType.rightIndex, PoseLandmarkType.rightPinky]];

  static const _majorJoints = {
    PoseLandmarkType.leftShoulder,  PoseLandmarkType.rightShoulder,
    PoseLandmarkType.leftElbow,     PoseLandmarkType.rightElbow,
    PoseLandmarkType.leftWrist,     PoseLandmarkType.rightWrist,
    PoseLandmarkType.leftHip,       PoseLandmarkType.rightHip,
    PoseLandmarkType.leftKnee,      PoseLandmarkType.rightKnee,
    PoseLandmarkType.leftAnkle,     PoseLandmarkType.rightAnkle,
  };

  static const _facePoseLandmarks = {
    PoseLandmarkType.nose,
    PoseLandmarkType.leftEye,  PoseLandmarkType.leftEyeInner,  PoseLandmarkType.leftEyeOuter,
    PoseLandmarkType.rightEye, PoseLandmarkType.rightEyeInner, PoseLandmarkType.rightEyeOuter,
    PoseLandmarkType.leftEar,  PoseLandmarkType.rightEar,
    PoseLandmarkType.leftMouth, PoseLandmarkType.rightMouth,
  };

  Offset _poseToOffset(PoseLandmark lm, Size size) {
    final sx = size.width / imageSize.width;
    final sy = size.height / imageSize.height;
    final x = isFrontCamera ? size.width - lm.x * sx : lm.x * sx;
    return Offset(x, lm.y * sy);
  }

  Offset _facePointToOffset(Point<int> point, Size size) {
    final sx = size.width / imageSize.width;
    final sy = size.height / imageSize.height;
    final x = isFrontCamera ? size.width - point.x * sx : point.x * sx;
    return Offset(x, point.y * sy);
  }

  void _drawBones(Canvas canvas, Size size, Map<PoseLandmarkType, PoseLandmark> lms,
      List<List<PoseLandmarkType>> bones, Paint paint) {
    for (final bone in bones) {
      final a = lms[bone[0]];
      final b = lms[bone[1]];
      if (a != null && b != null && a.likelihood > 0.1 && b.likelihood > 0.1) {
        canvas.drawLine(_poseToOffset(a, size), _poseToOffset(b, size), paint);
      }
    }
  }

  void _drawContour(Canvas canvas, Size size, List<Point<int>> points, {bool close = false}) {
    if (points.length < 2) return;
    final offsets = points.map((p) => _facePointToOffset(p, size)).toList();
    final path = Path()..moveTo(offsets[0].dx, offsets[0].dy);
    for (int i = 1; i < offsets.length; i++) {
      path.lineTo(offsets[i].dx, offsets[i].dy);
    }
    if (close) path.close();
    canvas.drawPath(path, _stroke(_faceColor, w: 1.6));
    for (final pt in offsets) {
      canvas.drawCircle(pt, 2.0, _fill(_faceColor));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Face contours
    for (final face in faces) {
      final contourTypes = [
        FaceContourType.face,
        FaceContourType.leftEye,
        FaceContourType.rightEye,
        FaceContourType.leftEyebrowTop,
        FaceContourType.leftEyebrowBottom,
        FaceContourType.rightEyebrowTop,
        FaceContourType.rightEyebrowBottom,
        FaceContourType.noseBridge,
        FaceContourType.noseBottom,
        FaceContourType.upperLipTop,
        FaceContourType.upperLipBottom,
        FaceContourType.lowerLipTop,
        FaceContourType.lowerLipBottom,
      ];
      for (final type in contourTypes) {
        final contour = face.contours[type];
        if (contour == null || contour.points.isEmpty) continue;
        final closed = type == FaceContourType.face ||
            type == FaceContourType.leftEye ||
            type == FaceContourType.rightEye;
        _drawContour(canvas, size, contour.points, close: closed);
      }
    }

    for (final pose in poses) {
      final lms = pose.landmarks;

      // Torso
      _drawBones(canvas, size, lms, _coreBones,  _stroke(_coreColor));
      // Left arm + leg
      _drawBones(canvas, size, lms, _leftBones,  _stroke(_leftColor));
      // Right arm + leg
      _drawBones(canvas, size, lms, _rightBones, _stroke(_rightColor));
      // Hand finger segments — per-finger colors
      _drawBones(canvas, size, lms, _leftThumb,  _stroke(_thumbColor, w: 2.5));
      _drawBones(canvas, size, lms, _leftIndex,  _stroke(_indexColor, w: 2.5));
      _drawBones(canvas, size, lms, _leftPinky,  _stroke(_pinkyColor, w: 2.5));
      _drawBones(canvas, size, lms, _rightThumb, _stroke(_thumbColor, w: 2.5));
      _drawBones(canvas, size, lms, _rightIndex, _stroke(_indexColor, w: 2.5));
      _drawBones(canvas, size, lms, _rightPinky, _stroke(_pinkyColor, w: 2.5));

      // Joints
      for (final entry in lms.entries) {
        final lm = entry.value;
        if (lm.likelihood <= 0.1) continue;
        if (faces.isNotEmpty && _facePoseLandmarks.contains(entry.key)) continue;

        final Color jc;
        if (_majorJoints.contains(entry.key)) {
          jc = _isLeft(entry.key) ? _leftColor : _rightColor;
        } else if (_isThumb(entry.key)) {
          jc = _thumbColor;
        } else if (_isIndex(entry.key)) {
          jc = _indexColor;
        } else if (_isPinky(entry.key)) {
          jc = _pinkyColor;
        } else {
          jc = _coreColor;
        }

        final r = _majorJoints.contains(entry.key) ? 5.5 : 3.5;
        canvas.drawCircle(_poseToOffset(lm, size), r, _fill(jc));
        // Thin outline so joints pop on any background
        canvas.drawCircle(_poseToOffset(lm, size), r, _stroke(Colors.black26, w: 1.0));
      }
    }
  }

  static bool _isLeft(PoseLandmarkType t) => const {
    PoseLandmarkType.leftShoulder, PoseLandmarkType.leftElbow,
    PoseLandmarkType.leftWrist,    PoseLandmarkType.leftHip,
    PoseLandmarkType.leftKnee,     PoseLandmarkType.leftAnkle,
    PoseLandmarkType.leftHeel,     PoseLandmarkType.leftFootIndex,
    PoseLandmarkType.leftEye,      PoseLandmarkType.leftEar,
    PoseLandmarkType.leftMouth,
  }.contains(t);

  static bool _isThumb(PoseLandmarkType t) =>
      t == PoseLandmarkType.leftThumb || t == PoseLandmarkType.rightThumb;

  static bool _isIndex(PoseLandmarkType t) =>
      t == PoseLandmarkType.leftIndex || t == PoseLandmarkType.rightIndex;

  static bool _isPinky(PoseLandmarkType t) =>
      t == PoseLandmarkType.leftPinky || t == PoseLandmarkType.rightPinky;

  @override
  bool shouldRepaint(SkeletonPainter old) =>
      old.poses != poses || old.faces != faces;
}
