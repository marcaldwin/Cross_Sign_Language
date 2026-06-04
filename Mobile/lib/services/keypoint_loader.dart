import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/services.dart';

class KeypointData {
  final int numFrames;
  final int numFeatures;
  final List<List<double>> frames;
  const KeypointData({
    required this.numFrames,
    required this.numFeatures,
    required this.frames,
  });
}

class KeypointLoader {
  static Future<List<String>> participants() async {
    try {
      final raw =
          await rootBundle.loadString('assets/keypoints/participants.json');
      final data = jsonDecode(raw) as Map;
      return (data['participants'] as List).cast<String>();
    } catch (_) {
      return ['P01', 'P02', 'P03', 'P04', 'P05', 'P06'];
    }
  }

  static Future<KeypointData?> load(
      String lang, String sign, String participant) async {
    final path =
        'assets/keypoints/${lang.toUpperCase()}_${sign.toUpperCase()}_$participant.f32';
    try {
      final raw = await rootBundle.load(path);
      final bd = raw.buffer.asByteData();
      final nFrames = bd.getInt32(0, Endian.little);
      final nFeats = bd.getInt32(4, Endian.little);

      final floats = Float32List.view(raw.buffer, 8);
      final frames = List.generate(
        nFrames,
        (f) => List.generate(
          nFeats,
          (j) => floats[f * nFeats + j].toDouble(),
        ),
      );
      return KeypointData(
          numFrames: nFrames, numFeatures: nFeats, frames: frames);
    } catch (_) {
      return null;
    }
  }
}
