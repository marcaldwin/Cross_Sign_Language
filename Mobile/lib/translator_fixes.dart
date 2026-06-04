import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// ============================================================================
// FIX 1: EXACT PREPROCESSING PIPELINE (Normalize -> Smooth -> Pad/Trim)
// ============================================================================

class PreprocessingPipeline {
  static const int _seqLen = 64;
  static const int _numFeatures = 258;
  static const int _smoothW = 3;

  /// Applies the exact sequence of operations as the Python training script.
  static Float32List processBuffer(List<List<double>> buffer) {
    // Step 1 & 2: Normalize each frame
    final normalized = buffer.map(_normalize).toList();

    // Step 3: Temporal smoothing
    final smoothed = _smooth(normalized);

    // Step 4: Pad or trim to exactly 64 frames
    final padded = _padOrTrim(smoothed, _seqLen);

    // Step 5: Flatten into a single Float32List for TFLite
    final bytes = Float32List(_seqLen * _numFeatures);
    int offset = 0;
    for (final frame in padded) {
      for (final v in frame) {
        bytes[offset++] = v;
      }
    }
    return bytes;
  }

  /// Exact match for Python `normalize_keypoints`
  static List<double> _normalize(List<double> frame) {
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

    // Left hand (132-194): normalize x,y if any hand keypoint is non-zero
    if (frame.sublist(132, 195).any((v) => v != 0.0)) {
      for (int i = 132; i < 195; i += 3) {
        out[i] = (frame[i] - centerX) / sw;
        out[i + 1] = (frame[i + 1] - centerY) / sw;
      }
    }

    // Right hand (195-257): normalize x,y if any hand keypoint is non-zero
    if (frame.sublist(195, 258).any((v) => v != 0.0)) {
      for (int i = 195; i < 258; i += 3) {
        out[i] = (frame[i] - centerX) / sw;
        out[i + 1] = (frame[i + 1] - centerY) / sw;
      }
    }

    return out;
  }

  /// Exact match for Python `smooth_sequence(window=3)`
  static List<List<double>> _smooth(List<List<double>> frames) {
    if (frames.length <= 2) return frames;
    final smoothed = List<List<double>>.from(frames);
    for (int i = 1; i < frames.length - 1; i++) {
      final start = math.max(0, i - _smoothW);
      final end = math.min(frames.length, i + _smoothW);
      final slice = frames.sublist(start, end);

      final avg = List<double>.filled(_numFeatures, 0.0);
      for (final f in slice) {
        for (int j = 0; j < _numFeatures; j++) {
          avg[j] += f[j] / slice.length;
        }
      }
      smoothed[i] = avg;
    }
    return smoothed;
  }

  /// Exact match for Python `pad_or_trim(target_length=64)`
  static List<List<double>> _padOrTrim(List<List<double>> frames, int len) {
    if (frames.length >= len) {
      // Keep only first 64 frames of the movement
      return frames.sublist(0, len);
    }
    // Repeat the last frame if under 64
    final last = frames.last;
    return [...frames, ...List.generate(len - frames.length, (_) => last)];
  }
}

// ============================================================================
// FIX 2: TFLITE INFERENCE
// ============================================================================

class SignRecognizer {
  static const _channel =
      MethodChannel('com.example.cross_sign_translator/recognizer');

  static final List<String> labels = [
    'ALWAYS',
    'BEAUTIFUL',
    'BLUE',
    'BROTHER',
    'DRINK',
    'EAT',
    'FAMILY',
    'FINE',
    'FRIEND',
    'GOODAFTERNOON',
    'GOODBYE',
    'GOODMORNING',
    'GRANDFATHER',
    'GRANDMOTHER',
    'GREEN',
    'HANDSOME',
    'HAPPY',
    'HELLO',
    'HELP',
    'HOUSE',
    'HUNGRY',
    'HURRY',
    'LOVE',
    'NO',
    'PLEASE',
    'SAD',
    'SCHOOL',
    'SISTER',
    'SORRY',
    'THANKYOU',
    'TIRED',
    'UGLY',
    'WHAT',
    'WHERE',
    'YES'
  ];

  Future<String?> recognize(List<List<double>> buffer) async {
    if (buffer.length < 8) return null;

    // Apply strict preprocessing
    final inputTensor = PreprocessingPipeline.processBuffer(buffer);

    try {
      final probs = await _channel.invokeMethod<List>('runInference', {
        'input': inputTensor.buffer.asUint8List(),
        'seqLen': 64,
        'numFeatures': 258,
      });

      if (probs == null || probs.isEmpty) return null;

      // Find highest probability
      int bestIdx = 0;
      double bestProb = (probs[0] as num).toDouble();
      for (int i = 1; i < probs.length && i < labels.length; i++) {
        final p = (probs[i] as num).toDouble();
        if (p > bestProb) {
          bestProb = p;
          bestIdx = i;
        }
      }

      return labels[bestIdx];
    } catch (e) {
      debugPrint("Inference error: \$e");
      return null;
    }
  }
}

// ============================================================================
// FIX 3: FSL ANIMATION AFTER RECOGNITION
// ============================================================================

class FSLAnimationPanel extends StatefulWidget {
  final String recognizedSign;
  const FSLAnimationPanel({super.key, required this.recognizedSign});

  @override
  State<FSLAnimationPanel> createState() => _FSLAnimationPanelState();
}

class _FSLAnimationPanelState extends State<FSLAnimationPanel>
    with SingleTickerProviderStateMixin {
  List<List<double>>? _frames;
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(vsync: this, duration: const Duration(seconds: 2));
    _controller.addListener(() => setState(() {}));
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _controller.repeat();
    });
    _loadFslData();
  }

  @override
  void didUpdateWidget(covariant FSLAnimationPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recognizedSign != widget.recognizedSign) {
      _loadFslData();
    }
  }

  Future<void> _loadFslData() async {
    // Note: the files are named .f32 in your assets/keypoints folder
    final path = 'assets/keypoints/FSL_${widget.recognizedSign}_P01.f32';
    try {
      final data = await rootBundle.load(path);
      final floats = data.buffer.asFloat32List();
      final frames = <List<double>>[];
      for (int i = 0; i < floats.length; i += 258) {
        frames.add(floats.sublist(i, i + 258).toList());
      }
      setState(() => _frames = frames);
      _controller.forward(from: 0);
    } catch (e) {
      debugPrint("Could not load FSL animation: $e");
      setState(() => _frames = []);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_frames == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_frames!.isEmpty) {
      return const Center(child: Text("Animation not found"));
    }

    final frameIndex = (_controller.value * (_frames!.length - 1)).round();
    final currentFrame = _frames![frameIndex];

    return CustomPaint(
      size: Size.infinite,
      painter: FSLSkeletonPainter(keypoints: currentFrame),
    );
  }
}

class FSLSkeletonPainter extends CustomPainter {
  final List<double> keypoints;
  FSLSkeletonPainter({required this.keypoints});

  static const _purple = Color(0xFF7C6FCD);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _purple
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final dotPaint = Paint()
      ..color = _purple
      ..style = PaintingStyle.fill;

    // Body connections (skip face 0-10)
    final poseConns = [
      [11, 12],
      [11, 13],
      [13, 15],
      [12, 14],
      [14, 16],
      [11, 23],
      [12, 24],
      [23, 24],
      [23, 25],
      [24, 26],
      [25, 27],
      [26, 28],
      [27, 29],
      [28, 30],
      [29, 31],
      [30, 32]
    ];

    // We assume the animation keypoints are normalized [0, 1] relative to the video frame
    // We'll scale them to the CustomPaint size
    Offset getPosePt(int i) => Offset(
        keypoints[i * 4] * size.width, keypoints[i * 4 + 1] * size.height);
    Offset getLeftPt(int i) => Offset(keypoints[132 + i * 3] * size.width,
        keypoints[132 + i * 3 + 1] * size.height);
    Offset getRightPt(int i) => Offset(keypoints[195 + i * 3] * size.width,
        keypoints[195 + i * 3 + 1] * size.height);

    for (var c in poseConns) {
      final p1 = getPosePt(c[0]);
      final p2 = getPosePt(c[1]);
      if (p1.dx > 0 && p2.dx > 0) {
        canvas.drawLine(p1, p2, paint);
        canvas.drawCircle(p1, 4, dotPaint);
        canvas.drawCircle(p2, 4, dotPaint);
      }
    }

    // Hands
    final handConns = [
      [0, 1],
      [1, 2],
      [2, 3],
      [3, 4],
      [0, 5],
      [5, 6],
      [6, 7],
      [7, 8],
      [0, 9],
      [9, 10],
      [10, 11],
      [11, 12],
      [0, 13],
      [13, 14],
      [14, 15],
      [15, 16],
      [0, 17],
      [17, 18],
      [18, 19],
      [19, 20],
      [5, 9],
      [9, 13],
      [13, 17]
    ];

    for (var c in handConns) {
      final l1 = getLeftPt(c[0]), l2 = getLeftPt(c[1]);
      if (l1.dx > 0 && l2.dx > 0) {
        canvas.drawLine(l1, l2, paint);
      }
      final r1 = getRightPt(c[0]), r2 = getRightPt(c[1]);
      if (r1.dx > 0 && r2.dx > 0) {
        canvas.drawLine(r1, r2, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// ============================================================================
// FIX 4: COMPLETE INTEGRATION (Example UI Layout)
// ============================================================================

class TranslatorScreen extends StatefulWidget {
  const TranslatorScreen({super.key});
  @override
  State<TranslatorScreen> createState() => _TranslatorScreenState();
}

class _TranslatorScreenState extends State<TranslatorScreen> {
  String _recognizedWord = '';
  final List<String> _sentence = [];

  // ignore: unused_element
  void _onSignRecognized(String word) {
    setState(() {
      _recognizedWord = word;
      _sentence.add(word);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Column(
        children: [
          // 1. Camera Feed with Live Skeleton
          Expanded(
            flex: 2,
            child: Container(
              color: Colors.grey[900],
              // -> Insert your CameraPreview and ASL Live SkeletonPainter here!
              child: const Center(
                  child: Text("Camera Feed + Live ASL Skeleton",
                      style: TextStyle(color: Colors.white))),
            ),
          ),

          // 2. Recognized Word & Stacking
          Container(
            padding: const EdgeInsets.all(16),
            color: Colors.black87,
            child: Column(
              children: [
                Text("Recognized: $_recognizedWord",
                    style: const TextStyle(
                        fontSize: 24, color: Colors.greenAccent)),
                const SizedBox(height: 8),
                Text("Sentence: ${_sentence.join(' ')}",
                    style: const TextStyle(fontSize: 16, color: Colors.white)),
              ],
            ),
          ),

          // 3. Separate Panel for FSL Animation
          Expanded(
            flex: 1,
            child: Container(
              color: Colors.black,
              child: _recognizedWord.isEmpty
                  ? const Center(
                      child: Text("Waiting for sign...",
                          style: TextStyle(color: Colors.white54)))
                  : FSLAnimationPanel(recognizedSign: _recognizedWord),
            ),
          ),
        ],
      ),
    );
  }
}
