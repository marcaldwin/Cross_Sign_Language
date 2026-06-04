import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'services/keypoint_loader.dart';
import 'replay_skeleton_painter.dart';

class ResultScreen extends StatelessWidget {
  final String recognizedSign;
  final String language;
  final String equivalentSign;
  final String equivalentLanguage;
  final String animationLanguage;
  final String animationSign;
  final List<String> animationSigns;
  final double confidence;
  final List<String> top3;
  final String candidatesTitle;
  final String outputNote;
  final bool showConfidence;
  final String participant;
  final Color skeletonColor;

  const ResultScreen({
    super.key,
    this.recognizedSign = 'HELLO',
    this.language = 'ASL',
    this.equivalentSign = 'HELLO',
    this.equivalentLanguage = 'Tagalog',
    this.animationLanguage = 'FSL',
    this.animationSign = 'HELLO',
    this.animationSigns = const [],
    this.confidence = 0.93,
    this.top3 = const ['HELLO', 'GOOD-MORNING', 'SORRY'],
    this.candidatesTitle = 'Top-3 candidates',
    this.outputNote = '',
    this.showConfidence = true,
    this.participant = 'P01',
    this.skeletonColor = const Color(0xFF7C6FCD),
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121212),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Result',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildResultCard(),
            const SizedBox(height: 16),
            if (candidatesTitle.isNotEmpty || top3.isNotEmpty) ...[
              _buildTop3Section(),
              const SizedBox(height: 16),
            ],
            Expanded(
              child: _buildAnimationCard(context),
            ),
            const SizedBox(height: 16),
            _buildBottomButtons(context),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard() {
    final resultFontSize =
        recognizedSign.contains(' / ') || equivalentSign.contains(' / ')
            ? 22.0
            : 28.0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recognized ($language)',
            style: const TextStyle(color: Colors.white54, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            recognizedSign,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)
                .copyWith(
              fontSize: resultFontSize,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Equivalent ($equivalentLanguage)',
            style: const TextStyle(color: Colors.white54, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            equivalentSign,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)
                .copyWith(
              fontSize: resultFontSize,
            ),
          ),
          if (showConfidence) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.verified, color: Color(0xFF7C6FCD), size: 18),
                const SizedBox(width: 6),
                Text(
                  'Confidence: ${(confidence * 100).toStringAsFixed(1)}%',
                  style:
                      const TextStyle(color: Color(0xFF7C6FCD), fontSize: 13),
                ),
              ],
            ),
          ],
          if (outputNote.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.info_outline,
                    color: Color(0xFF7C6FCD), size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    outputNote,
                    style:
                        const TextStyle(color: Color(0xFF7C6FCD), fontSize: 13),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTop3Section() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          candidatesTitle,
          style: const TextStyle(color: Colors.white54, fontSize: 13),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: top3.map((label) {
            final isFirst = label == top3.first;
            return OutlinedButton(
              onPressed: () {},
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(
                    color: isFirst ? Colors.white54 : Colors.white24),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              child: Text(label, style: const TextStyle(fontSize: 13)),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildAnimationCard(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.hardEdge,
      child: Stack(
        children: [
          KeypointAnimationView(
            language: animationLanguage,
            signs: animationSigns.isEmpty ? [animationSign] : animationSigns,
            participant: participant,
            color: skeletonColor,
          ),
          Positioned(
            top: 10,
            left: 12,
            right: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '$equivalentLanguage - $equivalentSign - $participant',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomButtons(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () => Navigator.pop(context),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white24),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(30)),
            ),
            child: const Text('New Capture', style: TextStyle(fontSize: 15)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton(
            onPressed: () {
              Clipboard.setData(
                  ClipboardData(text: '$recognizedSign -> $equivalentSign'));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Copied to clipboard')),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD4CEFF),
              foregroundColor: const Color(0xFF1E1E1E),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(30)),
            ),
            child: const Text('Copy Text',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Animated skeleton replay widget
// ---------------------------------------------------------------------------

class KeypointAnimationView extends StatefulWidget {
  final String language;
  final List<String> signs;
  final String participant;
  final Color color;

  const KeypointAnimationView({
    super.key,
    required this.language,
    required this.signs,
    required this.participant,
    this.color = const Color(0xFF7C6FCD),
  });

  @override
  State<KeypointAnimationView> createState() => _KeypointAnimationViewState();
}

class _KeypointAnimationViewState extends State<KeypointAnimationView> {
  KeypointData? _data;
  bool _loading = true;
  int _signIndex = 0;
  int _frameIndex = 0;
  Timer? _timer;

  String get _activeSign {
    final signs = widget.signs.isEmpty ? const ['HELLO'] : widget.signs;
    return signs[_signIndex % signs.length];
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(KeypointAnimationView old) {
    super.didUpdateWidget(old);
    if (old.signs.join('|') != widget.signs.join('|') ||
        old.language != widget.language ||
        old.participant != widget.participant) {
      _timer?.cancel();
      setState(() {
        _data = null;
        _loading = true;
        _signIndex = 0;
        _frameIndex = 0;
      });
      _load();
    }
  }

  Future<void> _load() async {
    final data = await KeypointLoader.load(
        widget.language, _activeSign, widget.participant);
    if (!mounted) return;
    setState(() {
      _data = data;
      _loading = false;
    });
    if (data != null) _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (!mounted || _data == null) return;
      final nextFrame = _frameIndex + 1;
      if (nextFrame >= _data!.numFrames && widget.signs.length > 1) {
        setState(() {
          _signIndex = (_signIndex + 1) % widget.signs.length;
          _frameIndex = 0;
          _data = null;
          _loading = true;
        });
        unawaited(_load());
        return;
      }
      setState(() {
        _frameIndex = nextFrame % _data!.numFrames;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF7C6FCD)),
      );
    }
    if (_data == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.accessibility, color: Colors.white24, size: 48),
            SizedBox(height: 8),
            Text('No keypoint data for this sign',
                style: TextStyle(color: Colors.white38, fontSize: 13)),
          ],
        ),
      );
    }
    return SizedBox.expand(
      child: CustomPaint(
        painter: ReplaySkeletonPainter(
          frame: _data!.frames[_frameIndex],
          color: widget.color,
        ),
      ),
    );
  }
}
