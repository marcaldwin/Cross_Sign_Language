import 'dart:typed_data';
import 'package:flutter/services.dart';

class KeypointResult {
  final Float64List? pose;  // 132 values: 33 landmarks × [x, y, z, visibility]
  final Float64List? left;  // 63 values:  21 landmarks × [x, y, z]
  final Float64List? right; // 63 values:  21 landmarks × [x, y, z]

  const KeypointResult({this.pose, this.left, this.right});
}

class BatchExtractStats {
  final int total;
  final int pose;
  final int left;
  final int right;

  const BatchExtractStats({
    required this.total,
    required this.pose,
    required this.left,
    required this.right,
  });

  double get poseRate => total == 0 ? 0 : pose / total;
  double get leftRate => total == 0 ? 0 : left / total;
  double get rightRate => total == 0 ? 0 : right / total;
  // Average detection rate across both hands. 1.0 == every frame had both hands.
  double get handRate => total == 0 ? 0 : (left + right) / (2 * total);

  @override
  String toString() =>
      'pose=$pose/$total left=$left/$total right=$right/$total';
}

class BatchExtractResult {
  final List<KeypointResult> frames;
  final BatchExtractStats stats;

  const BatchExtractResult({required this.frames, required this.stats});

  static const empty = BatchExtractResult(
    frames: <KeypointResult>[],
    stats: BatchExtractStats(total: 0, pose: 0, left: 0, right: 0),
  );
}

class KeypointExtractorChannel {
  static const _ch =
      MethodChannel('com.example.cross_sign_translator/keypoint_extractor');

  Future<KeypointResult> extractAll({
    required Uint8List nv21,
    required int width,
    required int height,
    required int rotation,
  }) async {
    try {
      final raw = await _ch.invokeMethod<Map>('extractAll', {
        'nv21': nv21,
        'width': width,
        'height': height,
        'rotation': rotation,
      });
      if (raw == null) return const KeypointResult();
      return KeypointResult(
        pose:  raw['pose']  as Float64List?,
        left:  raw['left']  as Float64List?,
        right: raw['right'] as Float64List?,
      );
    } catch (_) {
      return const KeypointResult();
    }
  }

  Future<BatchExtractResult> extractBatch({
    required List<Uint8List> frames,
    required int width,
    required int height,
    required int rotation,
  }) async {
    try {
      final raw = await _ch.invokeMethod<Map>('extractBatch', {
        'frames': frames,
        'width': width,
        'height': height,
        'rotation': rotation,
      });
      if (raw == null) return BatchExtractResult.empty;

      final framesRaw = (raw['frames'] as List?) ?? const [];
      final statsRaw = (raw['stats'] as Map?) ?? const {};

      final parsedFrames = framesRaw.map((item) {
        final m = item as Map;
        return KeypointResult(
          pose:  m['pose']  as Float64List?,
          left:  m['left']  as Float64List?,
          right: m['right'] as Float64List?,
        );
      }).toList();

      return BatchExtractResult(
        frames: parsedFrames,
        stats: BatchExtractStats(
          total: (statsRaw['total'] as int?) ?? parsedFrames.length,
          pose:  (statsRaw['pose']  as int?) ?? 0,
          left:  (statsRaw['left']  as int?) ?? 0,
          right: (statsRaw['right'] as int?) ?? 0,
        ),
      );
    } catch (_) {
      return BatchExtractResult.empty;
    }
  }
}
