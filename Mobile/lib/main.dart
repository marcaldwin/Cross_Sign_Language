import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:camera/camera.dart';
import 'keypoint_skeleton_painter.dart';
import 'settings_screen.dart';
import 'result_screen.dart';
import 'sign_label_mapper.dart';
import 'services/keypoint_extractor_channel.dart';
import 'services/asl_recognizer.dart';
import 'services/keypoint_loader.dart';
import 'package:permission_handler/permission_handler.dart';

List<CameraDescription> cameras = [];

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  cameras = await availableCameras();
  runApp(const CrossSignApp());
}

class CrossSignApp extends StatelessWidget {
  const CrossSignApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cross-Sign Translator',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7C6FCD),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF121212),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class _PauseSegment {
  final int start;
  final int end;

  const _PauseSegment(this.start, this.end);

  int get length => end - start;
}

class _PauseSegmentationResult {
  final List<_PauseSegment> segments;
  final double motionThreshold;
  final int minPauseFrames;

  const _PauseSegmentationResult({
    required this.segments,
    required this.motionThreshold,
    required this.minPauseFrames,
  });
}

class _PhrasePrediction {
  final String label;
  final double confidence;
  final _PauseSegment segment;

  const _PhrasePrediction({
    required this.label,
    required this.confidence,
    required this.segment,
  });
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const _recognizerChannel =
      MethodChannel('com.example.cross_sign_translator/recognizer');
  CameraController? _controller;
  int _currentCameraIndex = 0;
  bool _skeletonEnabled = true;
  bool _top3Enabled = false;
  bool _phraseModeEnabled = false;
  bool _demoSequenceEnabled = false;
  int _demoSequenceIndex = 0;
  bool _typedInputEnabled = true;
  bool _cameraReady = false;
  bool _isRecording = false;
  bool _isProcessingBatch = false;
  final List<Uint8List> _rawFrames = [];
  int _rawFrameWidth = 0;
  int _rawFrameHeight = 0;
  int _rawFrameRotation = 0;
  int _recordedFrameCount = 0;
  static const _maxRecordFrames = 96;
  static const _maxPhraseRecordFrames = 180;
  static const _pauseDurationSeconds = 0.6;
  static const _overlayFrameInterval = 4;
  static const Set<String> _knownSigns = {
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
    'YES',
  };
  static const _selectedSequenceFrames = 64;
  static const _minHandDetectionRate = 0.70;
  static const _showDebugSummary = false;
  static const _demoProcessingDelay = Duration(seconds: 3);
  static const _aslDemoSequence = ['GOODMORNING', 'HELLO', 'SCHOOL'];
  static const _fslDemoSequence = ['GOODBYE', 'FRIEND', 'GRANDMOTHER'];
  final bool _showTypedInput = false;
  Color _skeletonColor = const Color(0xFF7C6FCD);
  String _sourceLanguage = 'ASL';
  String _selectedParticipant = 'P01';
  List<String> _availableParticipants = [
    'P01',
    'P02',
    'P03',
    'P04',
    'P05',
    'P06'
  ];

  KeypointResult? _overlayKeypoints;
  bool _isOverlayExtracting = false;
  bool _isImageStreamActive = false;
  int _streamFrameCount = 0;
  String _livePrediction = '';
  double _liveConfidence = 0.0;
  bool _isInferring = false;
  Timer? _liveTimer;
  int _signTestAttempt = 0;
  String _lastSignTestSummary = '';
  int? _captureStartMs;
  int _lastCaptureDurationMs = 0;
  String _deviceModel = 'unknown';
  String _androidVersion = 'unknown';

  final _typedSignController = TextEditingController();
  final _keypointExtractor = KeypointExtractorChannel();
  final _recognizer = SignRecognizer();
  int _liveExportAttempt = 0;

  final _liveExtractTimesMs = <double>[];
  final _liveFrameTimestampsMs = <int>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
    _recognizer.load('ASL').then((_) {
      if (mounted) setState(() {});
    });
    _loadDeviceInfo();
    KeypointLoader.participants().then((list) {
      if (mounted) setState(() => _availableParticipants = list);
    });
    _liveTimer = Timer.periodic(
        const Duration(milliseconds: 800), (_) => _updateLivePrediction());
  }

  Future<void> _updateLivePrediction() async {
    if (_isRecording || _isProcessingBatch) return;
    if (_isInferring || !_recognizer.isReady || _recognizer.bufferLength < 8) {
      return;
    }
    _isInferring = true;
    final endToEndSw = Stopwatch()..start();
    try {
      final result = await _recognizer.recognize();
      endToEndSw.stop();
      if (mounted && result != null) {
        setState(() {
          _livePrediction = result.label;
          _liveConfidence = result.confidence;
        });

        final input = _recognizer.lastPaddedInput;
        final selectedCount = input.length;

        // Use the actual number of frames we have in our rolling buffer, up to sequence length (64)
        final actualFrames =
            _liveExtractTimesMs.length < 64 ? _liveExtractTimesMs.length : 64;

        double keypointTotalMs = 0.0;
        for (var i = _liveExtractTimesMs.length - actualFrames;
            i < _liveExtractTimesMs.length;
            i++) {
          if (i >= 0) keypointTotalMs += _liveExtractTimesMs[i];
        }
        final keypointAvgMs =
            actualFrames > 0 ? keypointTotalMs / actualFrames : 0.0;

        int captureMs = 0;
        if (actualFrames > 1 && _liveFrameTimestampsMs.length >= actualFrames) {
          final startTs = _liveFrameTimestampsMs[
              _liveFrameTimestampsMs.length - actualFrames];
          final endTs = _liveFrameTimestampsMs.last;
          captureMs = endTs - startTs;
        }
        // Avoid division by zero
        if (captureMs <= 0 && actualFrames > 0) captureMs = actualFrames * 33;
        final fps = captureMs > 0 ? (actualFrames * 1000.0 / captureMs) : 0.0;

        debugPrint(
            'PERF_TEST rawFrames=$actualFrames selectedFrames=$selectedCount captureMs=$captureMs fps=${fps.toStringAsFixed(2)}');
        debugPrint(
            'PERF_TEST keypointTotalMs=${keypointTotalMs.toStringAsFixed(2)} keypointAvgMs=${keypointAvgMs.toStringAsFixed(2)}');
        debugPrint(
            'PERF_TEST preprocessMs=${_recognizer.lastPreprocessMs.toStringAsFixed(2)} inferenceMs=${_recognizer.lastInferenceMs.toStringAsFixed(2)} endToEndMs=${(endToEndSw.elapsedMicroseconds / 1000.0).toStringAsFixed(2)}');
        debugPrint(
            'PERF_TEST modelSizeMb=${_recognizer.activeModelSizeMb.toStringAsFixed(2)} device=$_deviceModel android=$_androidVersion');

        await _exportLivePrediction(result);
      }
    } finally {
      _isInferring = false;
    }
  }

  Future<void> _exportLivePrediction(RecognitionResult result) async {
    try {
      final status = await Permission.storage.request();
      if (!status.isGranted) {
        debugPrint('LIVE_EXPORT failed: Storage permission denied');
        return;
      }
      _liveExportAttempt++;
      final expectedSign = _typedSignController.text.trim().toUpperCase();
      final label = expectedSign.isNotEmpty ? expectedSign : result.label;
      final fileName =
          '${label}_attempt_${_liveExportAttempt.toString().padLeft(2, '0')}.json';

      final dir = Directory('/storage/emulated/0/Download/CrossSignDebug');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File('${dir.path}/$fileName');

      final input = _recognizer.lastPaddedInput;
      final payload = {
        'attemptedSign': expectedSign.isNotEmpty ? expectedSign : null,
        'attemptNumber': _liveExportAttempt,
        'selectedFrames': input.length,
        'featuresPerFrame': input.isNotEmpty ? input.first.length : 0,
        'tflitePrediction': result.label,
        'confidence': result.confidence,
        'top3': result.top3
            .map((e) => {'label': e.key, 'confidence': e.value})
            .toList(),
        'input': input,
      };

      await file.writeAsString(jsonEncode(payload));
      debugPrint(
          'LIVE_EXPORT saved=${file.path} shape=[${input.length}, ${input.isNotEmpty ? input.first.length : 0}] pred=${result.label} conf=${(result.confidence * 100).toStringAsFixed(1)}%');
    } catch (e) {
      debugPrint('LIVE_EXPORT failed: $e');
    }
  }

  Future<void> _initCamera() async {
    if (cameras.isEmpty) return;
    _currentCameraIndex = _backCameraIndex();
    _controller = CameraController(
      cameras[_currentCameraIndex],
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.nv21,
    );
    try {
      await _controller!.initialize();
      // Stream NV21 frames to _processFrame so _rawFrames fills while recording.
      // On Android, image streaming and the camera plugin's video recording are
      // mutually exclusive, so on-device extraction replaces the video pipeline.
      await _controller!.startImageStream(_processFrame);
      _isImageStreamActive = true;
      if (mounted) setState(() => _cameraReady = true);
    } catch (e) {
      debugPrint('Camera error: $e');
    }
  }

  Future<void> _pauseImageStream() async {
    final c = _controller;
    if (c == null || !_isImageStreamActive) return;
    try {
      await c.stopImageStream();
      _isImageStreamActive = false;
      debugPrint('Image stream paused for batch processing');
    } catch (e) {
      debugPrint('Failed to pause image stream: $e');
    }
  }

  Future<void> _resumeImageStream() async {
    final c = _controller;
    if (c == null || _isImageStreamActive || !c.value.isInitialized) return;
    try {
      await c.startImageStream(_processFrame);
      _isImageStreamActive = true;
      debugPrint('Image stream resumed after batch processing');
    } catch (e) {
      debugPrint('Failed to resume image stream: $e');
    }
  }

  int _backCameraIndex() {
    final index = cameras.indexWhere(
      (camera) => camera.lensDirection == CameraLensDirection.back,
    );
    return index >= 0 ? index : 0;
  }

  Future<void> _toggleLanguage() async {
    final next = _sourceLanguage == 'ASL' ? 'FSL' : 'ASL';
    setState(() {
      _sourceLanguage = next;
      _demoSequenceIndex = 0;
    });
    _recognizer.clearBuffer();
    _liveExtractTimesMs.clear();
    _liveFrameTimestampsMs.clear();
    await _recognizer.load(next);
    if (mounted) setState(() {});
  }

  String _targetLanguage() => _sourceLanguage == 'ASL' ? 'FSL' : 'ASL';

  String _displayLanguage(String language) {
    return SignLabelMapper.languageLabel(language);
  }

  String _displaySign(String language, String gloss) {
    return SignLabelMapper.signLabel(language, gloss);
  }

  Future<void> _loadDeviceInfo() async {
    try {
      final res = await _recognizerChannel.invokeMethod<Map>('deviceInfo');
      final model = res?['device']?.toString() ?? 'unknown';
      final android = res?['android']?.toString() ?? 'unknown';
      if (mounted) {
        setState(() {
          _deviceModel = model;
          _androidVersion = android;
        });
      } else {
        _deviceModel = model;
        _androidVersion = android;
      }
    } catch (_) {
      // keep unknown defaults
    }
  }

  Future<void> _processFrame(CameraImage image) async {
    if (_isProcessingBatch) return;

    _streamFrameCount++;
    final maxFrames =
        _phraseModeEnabled ? _maxPhraseRecordFrames : _maxRecordFrames;
    final shouldRecord = _isRecording && _rawFrames.length < maxFrames;
    final shouldUpdateOverlay = _skeletonEnabled &&
        !_isOverlayExtracting &&
        (_overlayKeypoints == null ||
            _streamFrameCount % _overlayFrameInterval == 0);
    if (!shouldRecord && !shouldUpdateOverlay) return;

    final nv21 = _cameraImageToNv21(image);
    _rawFrameWidth = image.width;
    _rawFrameHeight = image.height;
    _rawFrameRotation = cameras[_currentCameraIndex].sensorOrientation;

    if (shouldRecord) {
      _rawFrames.add(nv21);
      _recordedFrameCount = _rawFrames.length;
    }

    if (shouldUpdateOverlay) {
      _updateOverlayKeypoints(
          nv21, image.width, image.height, _rawFrameRotation);
    }

    if (mounted && _recordedFrameCount % 8 == 0) {
      setState(() {});
    }
  }

  void _updateOverlayKeypoints(
      Uint8List nv21, int width, int height, int rotation) {
    if (!_skeletonEnabled || _isOverlayExtracting) return;

    _isOverlayExtracting = true;
    final sw = Stopwatch()..start();
    final ts = DateTime.now().millisecondsSinceEpoch;

    unawaited(_keypointExtractor
        .extractAll(
      nv21: Uint8List.fromList(nv21),
      width: width,
      height: height,
      rotation: rotation,
    )
        .then((kp) {
      if (!mounted) return;
      sw.stop();
      if (kp.pose == null && kp.left == null && kp.right == null) return;
      setState(() => _overlayKeypoints = kp);

      // Feed live frames to the recognizer and track metrics
      _recognizer.addFrame(_buildVector(kp));
      _liveExtractTimesMs.add(sw.elapsedMicroseconds / 1000.0);
      _liveFrameTimestampsMs.add(ts);

      // Keep a rolling window slightly larger than max sequence length (e.g. 128)
      if (_liveExtractTimesMs.length > 128) {
        _liveExtractTimesMs.removeAt(0);
        _liveFrameTimestampsMs.removeAt(0);
      }
    }).whenComplete(() => _isOverlayExtracting = false));
  }

  Uint8List _cameraImageToNv21(CameraImage image) {
    final expectedSize = image.width * image.height * 3 ~/ 2;
    if (image.planes.length == 1 &&
        image.planes[0].bytes.length >= expectedSize) {
      return Uint8List.sublistView(image.planes[0].bytes, 0, expectedSize);
    }

    final width = image.width;
    final height = image.height;
    final yPlane = image.planes[0];
    final uPlane = image.planes[1];
    final vPlane = image.planes[2];
    final out = Uint8List(expectedSize);

    var outIndex = 0;
    for (var row = 0; row < height; row++) {
      final yRow = row * yPlane.bytesPerRow;
      out.setRange(
        outIndex,
        outIndex + width,
        yPlane.bytes,
        yRow,
      );
      outIndex += width;
    }

    final uPixelStride = uPlane.bytesPerPixel ?? 1;
    final vPixelStride = vPlane.bytesPerPixel ?? 1;
    for (var row = 0; row < height ~/ 2; row++) {
      final uRow = row * uPlane.bytesPerRow;
      final vRow = row * vPlane.bytesPerRow;
      for (var col = 0; col < width ~/ 2; col++) {
        final uIndex = uRow + col * uPixelStride;
        final vIndex = vRow + col * vPixelStride;
        out[outIndex++] = vPlane.bytes[vIndex];
        out[outIndex++] = uPlane.bytes[uIndex];
      }
    }

    return out;
  }

  // Matches Python extract_keypoints: every captured frame produces 258 values.
  // Missing pose or hand detections are zero-filled instead of dropping the frame.
  List<double> _buildVector(KeypointResult kp) {
    final v = <double>[];
    v.addAll(kp.pose ?? Float64List(132));
    v.addAll(kp.left ?? Float64List(63));
    v.addAll(kp.right ?? Float64List(63));
    return v;
  }

  Future<RecognitionResult?> _recognizeSequence(
      List<List<double>> frames) async {
    _recognizer.clearBuffer();
    for (final frame in frames) {
      _recognizer.addFrame(frame);
    }
    final best = await _recognizer.recognize();
    if (best != null) {
      debugPrint(
          'Recognized: ${best.label} ${(best.confidence * 100).toStringAsFixed(1)}%');
    }
    _recognizer.clearBuffer();
    return best;
  }

  Future<void> _onCaptureTap() async {
    if (!_cameraReady || _isProcessingBatch) return;

    // Second tap: stop capturing and process buffered frames on-device.
    if (_isRecording) {
      final now = DateTime.now().millisecondsSinceEpoch;
      _lastCaptureDurationMs = _captureStartMs == null
          ? 0
          : (now - _captureStartMs!).clamp(0, 1 << 30);
      setState(() {
        _isRecording = false;
        _isProcessingBatch = true;
        _overlayKeypoints = null;
      });
      await _processRecordedFrames();
      return;
    }

    // First tap: arm the recording flag. The image stream callback
    // (_processFrame) will start appending NV21 frames to _rawFrames.
    _rawFrames.clear();
    _recognizer.clearBuffer();
    _liveExtractTimesMs.clear();
    _liveFrameTimestampsMs.clear();
    _captureStartMs = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      _isRecording = true;
      _recordedFrameCount = 0;
      _overlayKeypoints = null;
      _livePrediction = '';
      _liveConfidence = 0;
    });
  }

  Future<void> _processRecordedFrames() async {
    final endToEndSw = Stopwatch()..start();
    try {
      if (_rawFrames.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('No frames captured — try again')));
        }
        return;
      }

      await _pauseImageStream();

      final frames = List<Uint8List>.from(_rawFrames);
      final width = _rawFrameWidth;
      final height = _rawFrameHeight;
      final rotation = _rawFrameRotation;
      final rawCount = _recordedFrameCount;
      _rawFrames.clear();
      final captureMs = _lastCaptureDurationMs;
      final fps = captureMs > 0 ? (rawCount * 1000.0 / captureMs) : 0.0;

      final keypointSw = Stopwatch()..start();
      final batch = await _keypointExtractor.extractBatch(
        frames: frames,
        width: width,
        height: height,
        rotation: rotation,
      );
      keypointSw.stop();
      final keypointTotalMs = keypointSw.elapsedMicroseconds / 1000.0;
      final keypointAvgMs =
          frames.isEmpty ? 0.0 : (keypointTotalMs / frames.length);
      final sequenceFrames = batch.frames;
      final sequenceStats = _statsForKeypointFrames(sequenceFrames);

      debugPrint(
          'Recorded batch: raw=$rawCount size=${width}x$height extracted=${frames.length} sequence=${sequenceFrames.length} stats=$sequenceStats');

      if (sequenceStats.poseRate < 0.5) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'Not enough pose detected — stand in frame and try again')));
        }
        return;
      }

      if (_demoSequenceEnabled) {
        await _processDemoSequence(
          rawCount: rawCount,
          captureMs: captureMs,
          fps: fps,
          keypointTotalMs: keypointTotalMs,
          keypointAvgMs: keypointAvgMs,
          sequenceStats: sequenceStats,
          endToEndSw: endToEndSw,
        );
        return;
      }

      _recognizer.clearBuffer();
      final capturedVectors = <List<double>>[];
      for (final kp in sequenceFrames) {
        capturedVectors.add(_buildVector(kp));
      }

      if (capturedVectors.length < 8) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'Not enough pose detected — stand in frame and try again')));
        }
        return;
      }

      if (_phraseModeEnabled) {
        await _processPhraseSegments(
          capturedVectors: capturedVectors,
          rawCount: rawCount,
          captureMs: captureMs,
          fps: fps,
          keypointTotalMs: keypointTotalMs,
          keypointAvgMs: keypointAvgMs,
          sequenceStats: sequenceStats,
          endToEndSw: endToEndSw,
        );
        return;
      }

      // Gate inference on hand-detection rate. Below the floor, the input is
      // dominated by zero-filled hand vectors and the model collapses to its
      // training-data majority class. Better to ask the user to retry.
      if (sequenceStats.handRate < _minHandDetectionRate) {
        debugPrint(
            'Quality gate: handRate=${(sequenceStats.handRate * 100).toStringAsFixed(1)}% '
            '< ${(100 * _minHandDetectionRate).toStringAsFixed(0)}%');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Please repeat sign clearly.')));
        }
        return;
      }

      final selectedVectors =
          _evenlySampleVectors(capturedVectors, _selectedSequenceFrames);
      debugPrint('Selection: raw=$rawCount selected=${selectedVectors.length} '
          'handRate=${(sequenceStats.handRate * 100).toStringAsFixed(1)}%');

      final result = await _recognizeSequence(selectedVectors);
      if (!mounted || result == null) return;

      _signTestAttempt += 1;
      final expectedLabel = _normalizeTypedSign(_typedSignController.text);
      final expected = expectedLabel.isEmpty ? 'UNKNOWN' : expectedLabel;
      final normalTop3 = _recognizer.lastNormalTop3.isNotEmpty
          ? _recognizer.lastNormalTop3
          : result.top3;
      final swapTop3 = _recognizer.lastSwapTop3;
      final modelName = _recognizer.activeModelName;
      final classesName = _recognizer.activeClassesName;
      final direction = _sourceLanguage == 'ASL' ? 'ASL_TO_FSL' : 'FSL_TO_ASL';
      final handRatePct = (sequenceStats.handRate * 100).toStringAsFixed(1);
      final inputBytes = _recognizer.lastInputBytes > 0
          ? _recognizer.lastInputBytes
          : 64 * 258 * 4;
      final finalInput = _recognizer.lastPaddedInput.isNotEmpty
          ? _recognizer.lastPaddedInput
          : selectedVectors;

      final summaryLines = <String>[
        'SIGN_TEST model=$modelName classes=$classesName direction=$direction '
            'Expected=$expected Attempt=$_signTestAttempt',
        'SIGN_TEST raw=$rawCount selected=${selectedVectors.length} handRate=$handRatePct% '
            'left=${sequenceStats.left}/$rawCount right=${sequenceStats.right}/$rawCount '
            'bytes=$inputBytes padded=64',
        'SIGN_TEST NORMAL top3: ${_formatTop3ForSignTest(normalTop3)}',
        'SIGN_TEST SWAP top3: ${_formatTop3ForSignTest(swapTop3)}',
      ];
      for (final line in summaryLines) {
        debugPrint(line);
      }
      if (mounted) {
        setState(() => _lastSignTestSummary = summaryLines.join('\n'));
      }

      endToEndSw.stop();
      debugPrint(
          'PERF_TEST rawFrames=$rawCount selectedFrames=${selectedVectors.length} '
          'captureMs=$captureMs fps=${fps.toStringAsFixed(2)}');
      debugPrint(
          'PERF_TEST keypointTotalMs=${keypointTotalMs.toStringAsFixed(2)} '
          'keypointAvgMs=${keypointAvgMs.toStringAsFixed(2)}');
      debugPrint(
          'PERF_TEST preprocessMs=${_recognizer.lastPreprocessMs.toStringAsFixed(2)} '
          'inferenceMs=${_recognizer.lastInferenceMs.toStringAsFixed(2)} '
          'endToEndMs=${(endToEndSw.elapsedMicroseconds / 1000.0).toStringAsFixed(2)}');
      debugPrint(
          'PERF_TEST modelSizeMb=${_recognizer.activeModelSizeMb.toStringAsFixed(2)} '
          'device=$_deviceModel android=$_androidVersion');

      await _saveSignTestJson(
        expected: expected,
        attempt: _signTestAttempt,
        predicted: result.label,
        modelName: modelName,
        classesName: classesName,
        direction: direction,
        rawCount: rawCount,
        selectedCount: selectedVectors.length,
        handRatePercent: handRatePct,
        selectedInput: finalInput,
      );
      if (!mounted) return;

      _recognizer.clearBuffer();
      final targetLang = _targetLanguage();
      Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ResultScreen(
              recognizedSign: _displaySign(_sourceLanguage, result.label),
              language: _displayLanguage(_sourceLanguage),
              equivalentSign: _displaySign(targetLang, result.label),
              equivalentLanguage: _displayLanguage(targetLang),
              animationLanguage: targetLang,
              animationSign: result.label,
              animationSigns: [result.label],
              confidence: result.confidence,
              top3: result.top3
                  .map((e) => _displaySign(_sourceLanguage, e.key))
                  .toList(),
              participant: _selectedParticipant,
              skeletonColor: _skeletonColor,
            ),
          ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Recognition error: $e')));
      }
    } finally {
      if (endToEndSw.isRunning) endToEndSw.stop();
      await _resumeImageStream();
      if (mounted) setState(() => _isProcessingBatch = false);
    }
  }

  Future<void> _processDemoSequence({
    required int rawCount,
    required int captureMs,
    required double fps,
    required double keypointTotalMs,
    required double keypointAvgMs,
    required BatchExtractStats sequenceStats,
    required Stopwatch endToEndSw,
  }) async {
    await Future.delayed(_demoProcessingDelay);
    if (!mounted) return;

    final sequence =
        _sourceLanguage == 'ASL' ? _aslDemoSequence : _fslDemoSequence;
    final demoIndex = _demoSequenceIndex % sequence.length;
    final sign = sequence[demoIndex];
    final targetLang = _targetLanguage();
    final recognizedSign = _displaySign(_sourceLanguage, sign);
    final equivalentSign = _displaySign(targetLang, sign);

    if (endToEndSw.isRunning) endToEndSw.stop();
    final summaryLines = <String>[
      'DEMO_SEQUENCE source=$_sourceLanguage target=$targetLang '
          'index=${demoIndex + 1}/${sequence.length} sign=$sign',
      'DEMO_SEQUENCE raw=$rawCount captureMs=$captureMs fps=${fps.toStringAsFixed(2)} '
          'poseRate=${(sequenceStats.poseRate * 100).toStringAsFixed(1)}% '
          'handRate=${(sequenceStats.handRate * 100).toStringAsFixed(1)}%',
      'DEMO_SEQUENCE keypointTotalMs=${keypointTotalMs.toStringAsFixed(2)} '
          'keypointAvgMs=${keypointAvgMs.toStringAsFixed(2)} '
          'endToEndMs=${(endToEndSw.elapsedMicroseconds / 1000.0).toStringAsFixed(2)}',
    ];
    for (final line in summaryLines) {
      debugPrint(line);
    }
    setState(() {
      _lastSignTestSummary = summaryLines.join('\n');
      _demoSequenceIndex = (_demoSequenceIndex + 1) % sequence.length;
    });

    _recognizer.clearBuffer();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ResultScreen(
          recognizedSign: recognizedSign,
          language: _displayLanguage(_sourceLanguage),
          equivalentSign: equivalentSign,
          equivalentLanguage: _displayLanguage(targetLang),
          animationLanguage: targetLang,
          animationSign: sign,
          animationSigns: [sign],
          confidence: 0,
          candidatesTitle: '',
          outputNote: '',
          showConfidence: false,
          top3: const [],
          participant: _selectedParticipant,
          skeletonColor: _skeletonColor,
        ),
      ),
    );
  }

  Future<void> _processPhraseSegments({
    required List<List<double>> capturedVectors,
    required int rawCount,
    required int captureMs,
    required double fps,
    required double keypointTotalMs,
    required double keypointAvgMs,
    required BatchExtractStats sequenceStats,
    required Stopwatch endToEndSw,
  }) async {
    final segmentation = _segmentByPause(capturedVectors, fps);
    final predictions = <_PhrasePrediction>[];

    for (final segment in segmentation.segments.take(6)) {
      final segmentFrames = capturedVectors.sublist(segment.start, segment.end);
      if (segmentFrames.length < 8) continue;

      final selectedVectors =
          _evenlySampleVectors(segmentFrames, _selectedSequenceFrames);
      final result = await _recognizeSequence(selectedVectors);
      if (result == null) continue;

      predictions.add(_PhrasePrediction(
        label: result.label,
        confidence: result.confidence,
        segment: segment,
      ));
    }

    if (!mounted) return;
    if (predictions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No valid phrase segments detected. Try again.')));
      return;
    }

    _signTestAttempt += 1;
    final targetLang = _targetLanguage();
    final recognizedPhrase = predictions
        .map((p) => _displaySign(_sourceLanguage, p.label))
        .join(' / ');
    final equivalentPhrase =
        predictions.map((p) => _displaySign(targetLang, p.label)).join(' / ');
    final averageConfidence = predictions
            .map((p) => p.confidence)
            .fold<double>(0, (sum, value) => sum + value) /
        predictions.length;
    final segmentSummary = predictions
        .map((p) =>
            '${p.segment.start}-${p.segment.end}:${p.label} ${(p.confidence * 100).toStringAsFixed(1)}%')
        .join(', ');

    endToEndSw.stop();
    final summaryLines = <String>[
      'PHRASE_TEST segments=${segmentation.segments.length} recognized=${predictions.length} '
          'threshold=${segmentation.motionThreshold.toStringAsFixed(4)} '
          'pauseFrames=${segmentation.minPauseFrames}',
      'PHRASE_TEST raw=$rawCount captureMs=$captureMs fps=${fps.toStringAsFixed(2)} '
          'handRate=${(sequenceStats.handRate * 100).toStringAsFixed(1)}%',
      'PHRASE_TEST keypointTotalMs=${keypointTotalMs.toStringAsFixed(2)} '
          'keypointAvgMs=${keypointAvgMs.toStringAsFixed(2)} '
          'endToEndMs=${(endToEndSw.elapsedMicroseconds / 1000.0).toStringAsFixed(2)}',
      'PHRASE_TEST results: $segmentSummary',
    ];
    for (final line in summaryLines) {
      debugPrint(line);
    }
    setState(() => _lastSignTestSummary = summaryLines.join('\n'));

    _recognizer.clearBuffer();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ResultScreen(
          recognizedSign: recognizedPhrase,
          language: _displayLanguage(_sourceLanguage),
          equivalentSign: equivalentPhrase,
          equivalentLanguage: _displayLanguage(targetLang),
          animationLanguage: targetLang,
          animationSign: predictions.first.label,
          animationSigns: predictions.map((p) => p.label).toList(),
          confidence: averageConfidence,
          candidatesTitle: 'Recognized segments',
          top3: predictions
              .map((p) =>
                  '${_displaySign(_sourceLanguage, p.label)} ${(p.confidence * 100).toStringAsFixed(0)}%')
              .toList(),
          participant: _selectedParticipant,
          skeletonColor: _skeletonColor,
        ),
      ),
    );
  }

  _PauseSegmentationResult _segmentByPause(
      List<List<double>> frames, double fps) {
    if (frames.length < 16) {
      return _PauseSegmentationResult(
        segments: [_PauseSegment(0, frames.length)],
        motionThreshold: 0,
        minPauseFrames: 0,
      );
    }

    final motions = _smoothMotion(_motionSeries(frames));
    final activeMotions = motions.where((m) => m > 0.001).toList()..sort();
    if (activeMotions.isEmpty) {
      return _PauseSegmentationResult(
        segments: [_PauseSegment(0, frames.length)],
        motionThreshold: 0,
        minPauseFrames: 0,
      );
    }

    final medianMotion = activeMotions[activeMotions.length ~/ 2];
    final threshold = math.max(0.0035, math.min(0.018, medianMotion * 0.65));
    final effectiveFps = fps.isFinite && fps > 1 ? fps : 30.0;
    final minPauseFrames = math.max(
        8, math.min(30, (effectiveFps * _pauseDurationSeconds).round()));
    final minSegmentFrames = math.max(8, (effectiveFps * 0.25).round());

    final segments = <_PauseSegment>[];
    var start = 0;
    int? lowStart;

    for (var i = 1; i < motions.length; i++) {
      if (motions[i] <= threshold) {
        lowStart ??= i;
        continue;
      }

      if (lowStart != null) {
        final pauseLength = i - lowStart;
        final candidateEnd = lowStart;
        if (pauseLength >= minPauseFrames &&
            candidateEnd - start >= minSegmentFrames) {
          final trimmed = _trimPauseEdges(
            start,
            candidateEnd,
            motions,
            threshold,
            minSegmentFrames,
          );
          if (trimmed.length >= 8) segments.add(trimmed);
          start = i;
        }
        lowStart = null;
      }
    }

    if (frames.length - start >= minSegmentFrames) {
      final trimmed = _trimPauseEdges(
        start,
        frames.length,
        motions,
        threshold,
        minSegmentFrames,
      );
      if (trimmed.length >= 8) segments.add(trimmed);
    }

    if (segments.isEmpty) {
      segments.add(_PauseSegment(0, frames.length));
    }

    return _PauseSegmentationResult(
      segments: segments,
      motionThreshold: threshold,
      minPauseFrames: minPauseFrames,
    );
  }

  List<double> _motionSeries(List<List<double>> frames) {
    final motions = List<double>.filled(frames.length, 0);
    for (var i = 1; i < frames.length; i++) {
      final prev = _motionPoint(frames[i - 1]);
      final curr = _motionPoint(frames[i]);
      if (prev == null || curr == null) continue;
      final dx = curr.x - prev.x;
      final dy = curr.y - prev.y;
      motions[i] = math.sqrt(dx * dx + dy * dy);
    }
    return motions;
  }

  List<double> _smoothMotion(List<double> motions) {
    if (motions.length < 3) return motions;
    final smoothed = List<double>.filled(motions.length, 0);
    for (var i = 0; i < motions.length; i++) {
      final start = math.max(0, i - 1);
      final end = math.min(motions.length, i + 2);
      var sum = 0.0;
      for (var j = start; j < end; j++) {
        sum += motions[j];
      }
      smoothed[i] = sum / (end - start);
    }
    return smoothed;
  }

  _PauseSegment _trimPauseEdges(
    int start,
    int end,
    List<double> motions,
    double threshold,
    int minSegmentFrames,
  ) {
    var s = start;
    var e = end;

    while (s + minSegmentFrames < e &&
        s + 1 < motions.length &&
        motions[s + 1] <= threshold) {
      s++;
    }
    while (e - minSegmentFrames > s &&
        e - 1 >= 0 &&
        e - 1 < motions.length &&
        motions[e - 1] <= threshold) {
      e--;
    }

    s = math.max(0, s - 2);
    e = math.min(motions.length, e + 2);
    return _PauseSegment(s, e);
  }

  ({double x, double y})? _motionPoint(List<double> frame) {
    var x = 0.0;
    var y = 0.0;
    var count = 0;

    void addPoint(int xIndex, int yIndex) {
      if (frame.length <= yIndex) return;
      final px = frame[xIndex];
      final py = frame[yIndex];
      if (px == 0.0 && py == 0.0) return;
      x += px;
      y += py;
      count++;
    }

    if (_rangeHasValue(frame, 132, 195)) {
      addPoint(132, 133);
    }
    if (_rangeHasValue(frame, 195, 258)) {
      addPoint(195, 196);
    }

    if (count == 0) {
      addPoint(60, 61); // pose left wrist
      addPoint(64, 65); // pose right wrist
    }

    if (count == 0) return null;
    return (x: x / count, y: y / count);
  }

  bool _rangeHasValue(List<double> frame, int start, int end) {
    if (frame.length < end) return false;
    for (var i = start; i < end; i++) {
      if (frame[i] != 0.0) return true;
    }
    return false;
  }

  List<List<double>> _evenlySampleVectors(
      List<List<double>> vectors, int targetCount) {
    if (vectors.isEmpty) return vectors;
    if (vectors.length < targetCount) {
      final last = vectors.last;
      return [
        ...vectors,
        ...List.generate(targetCount - vectors.length, (_) => last)
      ];
    }
    if (vectors.length == targetCount) return vectors;
    final sampled = <List<double>>[];
    final last = vectors.length - 1;
    for (var i = 0; i < targetCount; i++) {
      final index = (i * last / (targetCount - 1)).round();
      sampled.add(vectors[index]);
    }
    return sampled;
  }

  BatchExtractStats _statsForKeypointFrames(List<KeypointResult> frames) {
    var pose = 0;
    var left = 0;
    var right = 0;
    for (final kp in frames) {
      if (kp.pose != null) pose++;
      if (kp.left != null) left++;
      if (kp.right != null) right++;
    }
    return BatchExtractStats(
      total: frames.length,
      pose: pose,
      left: left,
      right: right,
    );
  }

  String _normalizeTypedSign(String value) {
    return value.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  }

  List<String> _parseTypedSigns(String value) {
    return value
        .trim()
        .toUpperCase()
        .split(RegExp(r'[\s,;/]+'))
        .map(_normalizeTypedSign)
        .where((sign) => sign.isNotEmpty)
        .toList();
  }

  void _submitTypedSign() {
    if (_isRecording || _isProcessingBatch) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Finish the current recording first.')),
      );
      return;
    }

    final signs = _parseTypedSigns(_typedSignController.text);
    if (signs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Type a sign or phrase first.')),
      );
      return;
    }

    final unknownSigns =
        signs.where((sign) => !_knownSigns.contains(sign)).toList();
    if (unknownSigns.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text('${unknownSigns.join(', ')} is not in the sign list.')),
      );
      return;
    }

    final targetLang = _targetLanguage();
    final recognizedPhrase =
        signs.map((sign) => _displaySign(_sourceLanguage, sign)).join(' / ');
    final equivalentPhrase =
        signs.map((sign) => _displaySign(targetLang, sign)).join(' / ');
    final isPhrase = signs.length > 1;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ResultScreen(
          recognizedSign: recognizedPhrase,
          language: _displayLanguage(_sourceLanguage),
          equivalentSign: equivalentPhrase,
          equivalentLanguage: _displayLanguage(targetLang),
          animationLanguage: targetLang,
          animationSign: signs.first,
          animationSigns: signs,
          confidence: 1.0,
          candidatesTitle: isPhrase ? 'Typed phrase signs' : 'Typed sign',
          top3:
              signs.map((sign) => _displaySign(_sourceLanguage, sign)).toList(),
          participant: _selectedParticipant,
          skeletonColor: _skeletonColor,
        ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_controller == null || !_controller!.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      _controller!.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    _typedSignController.dispose();
    _recognizer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121212),
        elevation: 0,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () =>
                  setState(() => _typedInputEnabled = !_typedInputEnabled),
              child: const Text(
                'C',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w600),
              ),
            ),
            const Text(
              'ross-Sign Translator',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w600),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings, color: Colors.white),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(
                    skeletonEnabled: _skeletonEnabled,
                    top3Enabled: _top3Enabled,
                    phraseModeEnabled: _phraseModeEnabled,
                    demoSequenceEnabled: _demoSequenceEnabled,
                    skeletonColor: _skeletonColor,
                    participants: _availableParticipants,
                    selectedParticipant: _selectedParticipant,
                    onSkeletonChanged: (val) => setState(() {
                      _skeletonEnabled = val;
                      if (!val) _overlayKeypoints = null;
                    }),
                    onTop3Changed: (val) => setState(() => _top3Enabled = val),
                    onPhraseModeChanged: (val) =>
                        setState(() => _phraseModeEnabled = val),
                    onDemoSequenceChanged: (val) => setState(() {
                      _demoSequenceEnabled = val;
                      _demoSequenceIndex = 0;
                    }),
                    onColorChanged: (val) =>
                        setState(() => _skeletonColor = val),
                    onParticipantChanged: (val) =>
                        setState(() => _selectedParticipant = val),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          children: [
            const SizedBox(height: 8),
            _buildTopControls(),
            const SizedBox(height: 10),
            Opacity(
              opacity: _showTypedInput ? 1.0 : 0.0,
              child: _buildTypedSignInput(),
            ),
            const SizedBox(height: 12),
            _buildCameraPreview(),
            const SizedBox(height: 16),
            _buildBottomControls(),
            const SizedBox(height: 12),
            Text(
              _isRecording
                  ? _phraseModeEnabled
                      ? 'Phrase mode: pause between signs, tap when done'
                      : 'Signing… tap again when done!'
                  : _isProcessingBatch
                      ? 'Processing…'
                      : _phraseModeEnabled
                          ? 'Phrase mode: record multiple signs with pauses'
                          : 'Tap to start — sign — tap again to stop',
              style: TextStyle(
                color: _isRecording
                    ? Colors.redAccent
                    : _isProcessingBatch
                        ? const Color(0xFF7C6FCD)
                        : Colors.white,
                fontSize: 15,
                fontWeight: _isRecording ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _recognizer.loadFailed
                  ? 'Error: ${_recognizer.loadError}'
                  : !_recognizer.isReady
                      ? 'Loading ${_displayLanguage(_sourceLanguage)} model...'
                      : _isRecording
                          ? 'Captured $_recordedFrameCount raw frames'
                          : _isProcessingBatch
                              ? 'Extracting keypoints and recognizing…'
                              : 'Ready',
              style: TextStyle(
                color: _recognizer.loadFailed
                    ? Colors.redAccent
                    : _isRecording
                        ? Colors.redAccent
                        : const Color(0xFF7C6FCD),
                fontSize: 11,
              ),
            ),
            if (_showDebugSummary && _lastSignTestSummary.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1A1A),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white10),
                ),
                child: Text(
                  _lastSignTestSummary,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 10,
                    fontFamily: 'monospace',
                    height: 1.2,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildTopControls() {
    final targetLang = _targetLanguage();
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        GestureDetector(
          onTap: _toggleLanguage,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF2A2A2A),
              borderRadius: BorderRadius.circular(24),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.swap_horiz, color: Colors.white, size: 18),
                const SizedBox(width: 6),
                Text(
                  '$_sourceLanguage -> $targetLang',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
        const SizedBox.shrink(),
      ],
    );
  }

  Widget _buildTypedSignInput() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      padding: const EdgeInsets.only(left: 12, right: 6),
      child: Row(
        children: [
          const Icon(Icons.keyboard_alt_outlined,
              color: Colors.white54, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              enabled: _typedInputEnabled,
              controller: _typedSignController,
              textInputAction: TextInputAction.done,
              textCapitalization: TextCapitalization.characters,
              cursorColor: _showTypedInput
                  ? const Color(0xFF7C6FCD)
                  : Colors.transparent,
              style: TextStyle(
                color: _showTypedInput ? Colors.white : Colors.transparent,
                fontSize: 15,
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                hintText: 'Type glosses, e.g., HELLO GOODBYE',
                hintStyle: TextStyle(color: Colors.white38),
              ),
              onSubmitted: (_) => _submitTypedSign(),
            ),
          ),
          IconButton(
            tooltip: 'Translate typed sign',
            icon: const Icon(Icons.arrow_forward, color: Color(0xFF7C6FCD)),
            onPressed: _typedInputEnabled ? _submitTypedSign : null,
          ),
        ],
      ),
    );
  }

  Widget _buildCameraPreview() {
    return Expanded(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: double.infinity,
          color: const Color(0xFF1E1E1E),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_cameraReady && _controller != null)
                CameraPreview(_controller!)
              else
                const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: Color(0xFF7C6FCD)),
                      SizedBox(height: 12),
                      Text('Starting camera…',
                          style: TextStyle(color: Colors.white38)),
                    ],
                  ),
                ),
              if (_skeletonEnabled && _overlayKeypoints != null)
                Positioned.fill(
                  child: CustomPaint(
                    painter: KeypointSkeletonPainter(
                      keypoints: _overlayKeypoints!,
                      color: _skeletonColor,
                    ),
                  ),
                ),
              if (_skeletonEnabled)
                const Positioned(
                  top: 12,
                  right: 12,
                  child: Row(
                    children: [
                      Icon(Icons.grid_on, color: Colors.white60, size: 14),
                      SizedBox(width: 4),
                      Text(
                        'Body and hand keypoints',
                        style: TextStyle(color: Colors.white60, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              if (_livePrediction.isNotEmpty)
                Positioned(
                  bottom: 12,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '$_livePrediction  ${(_liveConfidence * 100).toStringAsFixed(0)}%',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomControls() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(width: 48),
        const SizedBox(width: 24),
        _buildCaptureButton(),
        const SizedBox(width: 24),
        const SizedBox(width: 48),
      ],
    );
  }

  Widget _buildCaptureButton() {
    return GestureDetector(
      onTap: _onCaptureTap,
      child: Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF2A2A2A),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF7C6FCD).withValues(alpha: 0.4),
              blurRadius: 20,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Center(
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF7C6FCD), width: 2.5),
            ),
          ),
        ),
      ),
    );
  }

  String _formatTop3ForSignTest(List<MapEntry<String, double>> entries) {
    if (entries.isEmpty) return 'N/A';
    final n = entries.length < 3 ? entries.length : 3;
    final parts = <String>[];
    for (var i = 0; i < n; i++) {
      final e = entries[i];
      parts.add('${e.key}=${(e.value * 100).toStringAsFixed(1)}%');
    }
    return parts.join(' ');
  }

  Future<void> _saveSignTestJson({
    required String expected,
    required int attempt,
    required String predicted,
    required String modelName,
    required String classesName,
    required String direction,
    required int rawCount,
    required int selectedCount,
    required String handRatePercent,
    required List<List<double>> selectedInput,
  }) async {
    try {
      final status = await Permission.storage.request();
      if (!status.isGranted) {
        debugPrint('SIGN_TEST save failed: Storage permission denied');
        return;
      }

      final dir = Directory('/storage/emulated/0/Download/CrossSignDebug');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      String clean(String s) =>
          s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]+'), '_');
      final fileName =
          'SIGN_TEST_${clean(expected)}_${attempt}_${clean(predicted)}.json';
      final file = File('${dir.path}/$fileName');

      final payload = <String, dynamic>{
        'expected_label': expected,
        'predicted_label': predicted,
        'model_name': modelName,
        'class_file': classesName,
        'direction': direction,
        'raw_frame_count': rawCount,
        'selected_frame_count': selectedCount,
        'hand_detection_rate_percent': handRatePercent,
        'selected_keypoints_64x258': selectedInput,
      };

      await file.writeAsString(jsonEncode(payload));
      debugPrint('SIGN_TEST saved=${file.path}');
    } catch (e) {
      debugPrint('SIGN_TEST save failed: $e');
    }
  }
}
