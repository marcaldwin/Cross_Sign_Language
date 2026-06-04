import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class RecognitionResult {
  final String label;
  final double confidence;
  final List<MapEntry<String, double>> top3;

  const RecognitionResult({
    required this.label,
    required this.confidence,
    required this.top3,
  });
}

class SignRecognizer {
  static const _channel =
      MethodChannel('com.example.cross_sign_translator/recognizer');
  static const _seqLen = 64; // matches training SEQUENCE_LENGTH=64
  static const _numFeatures = 258;
  static const _smoothW = 3; // matches training smooth_sequence window=3

  List<String> _classes = [];
  final _buffer = <List<double>>[];
  int? _modelOutputClasses;
  String _activeModelAsset = '';
  String _activeClassesAsset = '';
  List<MapEntry<String, double>> _lastNormalTop3 = const [];
  List<MapEntry<String, double>> _lastSwapTop3 = const [];
  List<List<double>> _lastPaddedInput = const [];
  double _lastPreprocessMs = 0.0;
  double _lastInferenceMs = 0.0;
  int _lastInputBytes = 0;
  double _activeModelSizeMb = 0.0;
  bool _ready = false;
  bool _loading = false;
  bool _failed = false;
  String _loadError = '';

  bool get isReady => _ready;
  bool get isLoading => _loading;
  bool get loadFailed => _failed;
  String get loadError => _loadError;
  int get bufferLength => _buffer.length;
  List<MapEntry<String, double>> get lastNormalTop3 => _lastNormalTop3;
  List<MapEntry<String, double>> get lastSwapTop3 => _lastSwapTop3;
  List<List<double>> get lastPaddedInput => _lastPaddedInput;
  String get activeModelName => _activeModelAsset.split('/').last;
  String get activeClassesName => _activeClassesAsset.split('/').last;
  double get lastPreprocessMs => _lastPreprocessMs;
  double get lastInferenceMs => _lastInferenceMs;
  int get lastInputBytes => _lastInputBytes;
  double get activeModelSizeMb => _activeModelSizeMb;

  Future<void> load(String language) async {
    _buffer.clear();
    _ready = false;
    _failed = false;
    _loadError = '';
    _loading = true;

    final modelAsset = language == 'ASL'
        ? 'assets/models/asl_model.tflite'
        : 'assets/models/fsl_model.tflite';
    final classesAsset = language == 'ASL'
        ? 'assets/models/asl_classes.txt'
        : 'assets/models/fsl_classes.txt';

    _activeModelAsset = modelAsset;
    _activeClassesAsset = classesAsset;
    _modelOutputClasses = null;

    try {
      final res =
          await _channel.invokeMethod<Map>('loadModel', {'asset': modelAsset});
      if (res?['success'] == true) {
        final n = res?['numClasses'];
        if (n is int) {
          _modelOutputClasses = n;
        } else if (n is num) {
          _modelOutputClasses = n.toInt();
        }

        final txt = await rootBundle.loadString(classesAsset);
        _classes = txt
            .trim()
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        final modelBin = await rootBundle.load(modelAsset);
        _activeModelSizeMb = modelBin.lengthInBytes / (1024.0 * 1024.0);

        _ready = _classes.isNotEmpty;
      } else {
        _loadError = res?['error']?.toString() ?? 'Unknown error';
        _failed = true;
      }
    } catch (e) {
      _loadError = e.toString();
      _failed = true;
    } finally {
      _loading = false;
    }
  }

  void addFrame(List<double> features) {
    _buffer.add(features);
    // Keep rolling window of 2x seqLen so we always have enough context.
    if (_buffer.length > _seqLen * 2) _buffer.removeAt(0);
  }

  void clearBuffer() => _buffer.clear();

  Future<RecognitionResult?> recognize() async {
    if (!_ready || _buffer.length < 8) return null;
    _lastNormalTop3 = const [];
    _lastSwapTop3 = const [];
    _lastPaddedInput = const [];
    _lastPreprocessMs = 0.0;
    _lastInferenceMs = 0.0;
    _lastInputBytes = 0;

    // Pipeline order must match training:
    // 1) normalize per frame, 2) smooth sequence, 3) pad/trim to 64.
    final preprocessSw = Stopwatch()..start();
    final normalized = _buffer.map(_normalize).toList();
    final smoothed = _smooth(normalized);
    final padded = _padOrTrim(smoothed, _seqLen);
    _lastPaddedInput = padded.map((f) => List<double>.from(f)).toList();
    final bytes = _framesToBytes(padded);
    preprocessSw.stop();
    _lastPreprocessMs = preprocessSw.elapsedMicroseconds / 1000.0;
    _lastInputBytes = bytes.lengthInBytes;

    const expectedBytes = _seqLen * _numFeatures * 4;
    final firstFeatureLen = padded.isNotEmpty ? padded.first.length : 0;
    if (bytes.lengthInBytes != expectedBytes ||
        firstFeatureLen != _numFeatures) {
      debugPrint(
          'Recognizer input mismatch: bytes=${bytes.lengthInBytes}/$expectedBytes '
          'features=$firstFeatureLen/$_numFeatures modelOut=${_modelOutputClasses ?? -1}');
    }

    final inferenceSw = Stopwatch()..start();
    final probs = await _runInference(bytes);
    inferenceSw.stop();
    _lastInferenceMs = inferenceSw.elapsedMicroseconds / 1000.0;
    if (probs == null || probs.isEmpty) return null;

    final entries = _toSortedEntries(probs);
    if (entries.isEmpty) return null;

    _lastNormalTop3 = entries.take(3).toList();

    // Temporary experiment: compare with left/right hand vectors swapped.
    // This does not affect the returned prediction.
    final swappedRaw = _buffer.map(_swapHands).toList();
    final swappedNormalized = swappedRaw.map(_normalize).toList();
    final swappedSmoothed = _smooth(swappedNormalized);
    final swappedPadded = _padOrTrim(swappedSmoothed, _seqLen);
    final swappedBytes = _framesToBytes(swappedPadded);
    final swappedProbs = await _runInference(swappedBytes);
    if (swappedProbs != null && swappedProbs.isNotEmpty) {
      final swappedEntries = _toSortedEntries(swappedProbs);
      if (swappedEntries.isNotEmpty) {
        _lastSwapTop3 = swappedEntries.take(3).toList();
      }
    }

    return RecognitionResult(
      label: entries[0].key,
      confidence: entries[0].value,
      top3: entries.take(3).toList(),
    );
  }

  ByteData _framesToBytes(List<List<double>> frames) {
    final bytes = ByteData(_seqLen * _numFeatures * 4);
    int offset = 0;
    for (final frame in frames) {
      for (final v in frame) {
        bytes.setFloat32(offset, v, Endian.little);
        offset += 4;
      }
    }
    return bytes;
  }

  Future<List<dynamic>?> _runInference(ByteData bytes) async {
    try {
      return await _channel.invokeMethod<List>('runInference', {
        'input': bytes.buffer.asUint8List(),
        'seqLen': _seqLen,
        'numFeatures': _numFeatures,
      });
    } catch (_) {
      return null;
    }
  }

  List<MapEntry<String, double>> _toSortedEntries(List<dynamic> probs) {
    final entries = List.generate(
      probs.length.clamp(0, _classes.length),
      (i) => MapEntry(_classes[i], (probs[i] as num).toDouble()),
    )..sort((a, b) => b.value.compareTo(a.value));
    return entries;
  }

  // Matches training smooth_sequence(sequence, window=3)
  List<List<double>> _smooth(List<List<double>> frames) {
    if (frames.length <= 2) return frames;
    final smoothed = List<List<double>>.from(frames);
    for (int i = 1; i < frames.length - 1; i++) {
      final start = math.max(0, i - _smoothW);
      final end = math.min(frames.length, i + _smoothW);
      final slice = frames.sublist(start, end);

      final avg = List<double>.filled(_numFeatures, 0.0);
      for (final f in slice) {
        for (int j = 0; j < _numFeatures && j < f.length; j++) {
          avg[j] += f[j] / slice.length;
        }
      }
      smoothed[i] = avg;
    }
    return smoothed;
  }

  // Matches training pad_or_trim(target_length=64)
  List<List<double>> _padOrTrim(List<List<double>> frames, int len) {
    if (frames.length >= len) {
      // Keep only first 64 frames of the movement.
      return frames.sublist(0, len);
    }
    // Repeat the last frame if under 64.
    final last = frames.last;
    return [...frames, ...List.generate(len - frames.length, (_) => last)];
  }

  // Matches training normalize_keypoints exactly.
  List<double> _normalize(List<double> frame) {
    if (frame.length < 258) return frame;

    // Left shoulder = index 11 (x=44, y=45)
    // Right shoulder = index 12 (x=48, y=49)
    final lsx = frame[44], lsy = frame[45];
    final rsx = frame[48], rsy = frame[49];

    final centerX = (lsx + rsx) / 2;
    final centerY = (lsy + rsy) / 2;

    // shoulder_width = sqrt((right_x - left_x)^2 + (right_y - left_y)^2)
    var sw = math.sqrt(math.pow(rsx - lsx, 2) + math.pow(rsy - lsy, 2));
    if (sw < 0.01) sw = 0.01;

    final out = List<double>.from(frame);

    // Pose (0-131): normalize x,y only. z and visibility unchanged.
    for (int i = 0; i < 132; i += 4) {
      out[i] = (frame[i] - centerX) / sw;
      out[i + 1] = (frame[i + 1] - centerY) / sw;
    }

    // Left hand (132-194): normalize x,y if any hand keypoint is non-zero.
    if (frame.sublist(132, 195).any((v) => v != 0.0)) {
      for (int i = 132; i < 195; i += 3) {
        out[i] = (frame[i] - centerX) / sw;
        out[i + 1] = (frame[i + 1] - centerY) / sw;
      }
    }

    // Right hand (195-257): normalize x,y if any hand keypoint is non-zero.
    if (frame.sublist(195, 258).any((v) => v != 0.0)) {
      for (int i = 195; i < 258; i += 3) {
        out[i] = (frame[i] - centerX) / sw;
        out[i + 1] = (frame[i + 1] - centerY) / sw;
      }
    }

    return out;
  }

  List<double> _swapHands(List<double> frame) {
    if (frame.length < _numFeatures) return frame;
    final out = List<double>.from(frame);
    for (int i = 0; i < 63; i++) {
      out[132 + i] = frame[195 + i];
      out[195 + i] = frame[132 + i];
    }
    return out;
  }

  void dispose() {}
}
