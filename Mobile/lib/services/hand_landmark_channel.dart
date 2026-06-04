import 'dart:typed_data';
import 'package:flutter/services.dart';

class HandLandmarkResult {
  final Float64List? left;
  final Float64List? right;
  const HandLandmarkResult({this.left, this.right});
}

class HandLandmarkChannel {
  static const _ch =
      MethodChannel('com.example.cross_sign_translator/hand_landmarker');

  Future<HandLandmarkResult> detectHands({
    required Uint8List nv21,
    required int width,
    required int height,
    required int rotation,
  }) async {
    try {
      final raw = await _ch.invokeMethod<Map>('detectHands', {
        'nv21': nv21,
        'width': width,
        'height': height,
        'rotation': rotation,
      });
      if (raw == null) return const HandLandmarkResult();
      return HandLandmarkResult(
        left: raw['left'] as Float64List?,
        right: raw['right'] as Float64List?,
      );
    } catch (_) {
      return const HandLandmarkResult();
    }
  }
}
