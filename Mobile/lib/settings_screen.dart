import 'package:flutter/material.dart';

class SettingsScreen extends StatefulWidget {
  final bool skeletonEnabled;
  final bool top3Enabled;
  final bool phraseModeEnabled;
  final bool demoSequenceEnabled;
  final Color skeletonColor;
  final List<String> participants;
  final String selectedParticipant;
  final ValueChanged<bool> onSkeletonChanged;
  final ValueChanged<bool> onTop3Changed;
  final ValueChanged<bool> onPhraseModeChanged;
  final ValueChanged<bool> onDemoSequenceChanged;
  final ValueChanged<Color> onColorChanged;
  final ValueChanged<String> onParticipantChanged;

  const SettingsScreen({
    super.key,
    required this.skeletonEnabled,
    required this.top3Enabled,
    required this.phraseModeEnabled,
    required this.demoSequenceEnabled,
    required this.skeletonColor,
    required this.participants,
    required this.selectedParticipant,
    required this.onSkeletonChanged,
    required this.onTop3Changed,
    required this.onPhraseModeChanged,
    required this.onDemoSequenceChanged,
    required this.onColorChanged,
    required this.onParticipantChanged,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late bool _skeleton;
  late bool _top3;
  late bool _phraseMode;
  late bool _demoSequence;
  late Color _skeletonColor;
  late String _participant;

  static const _colorOptions = [
    (Color(0xFF7C6FCD), 'Purple'),
    (Color(0xFF00BCD4), 'Cyan'),
    (Color(0xFF4CAF50), 'Green'),
    (Color(0xFFFF9800), 'Orange'),
    (Color(0xFFF44336), 'Red'),
    (Color(0xFFE91E63), 'Pink'),
    (Color(0xFFFFEB3B), 'Yellow'),
    (Color(0xFFFFFFFF), 'White'),
  ];

  @override
  void initState() {
    super.initState();
    _skeleton = widget.skeletonEnabled;
    _top3 = widget.top3Enabled;
    _phraseMode = widget.phraseModeEnabled;
    _demoSequence = widget.demoSequenceEnabled;
    _skeletonColor = widget.skeletonColor;
    _participant = widget.selectedParticipant;
  }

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
          'Settings',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          _sectionHeader('Display Options'),
          _buildToggleTile(
            title: 'Show skeleton overlay',
            subtitle: 'Display keypoint tracking during capture',
            value: _skeleton,
            onChanged: (val) {
              setState(() => _skeleton = val);
              widget.onSkeletonChanged(val);
            },
          ),
          const Divider(color: Colors.white12, height: 1),
          _buildToggleTile(
            title: 'Show Top-3 predictions',
            subtitle: 'Display alternative sign candidates',
            value: _top3,
            onChanged: (val) {
              setState(() => _top3 = val);
              widget.onTop3Changed(val);
            },
          ),
          const Divider(color: Colors.white12, height: 1),
          _buildToggleTile(
            title: 'Phrase mode',
            subtitle: 'Split longer capture by low-motion pauses',
            value: _phraseMode,
            onChanged: (val) {
              setState(() => _phraseMode = val);
              widget.onPhraseModeChanged(val);
            },
          ),
          const SizedBox(height: 24),
          _sectionHeader('Skeleton Color'),
          const SizedBox(height: 12),
          _buildColorPicker(),
          const SizedBox(height: 24),
          _sectionHeader('Reference Presenter'),
          const SizedBox(height: 4),
          const Text(
            'Choose which participant\'s skeleton plays in the result screen.',
            style: TextStyle(color: Colors.white38, fontSize: 12),
          ),
          const SizedBox(height: 12),
          _buildParticipantPicker(),
          const SizedBox(height: 24),
          _sectionHeader('Capture Tips'),
          const SizedBox(height: 8),
          _buildTipsCard(),
          const SizedBox(height: 24),
          _sectionHeader('About'),
          const SizedBox(height: 8),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'App version: 1.0.0 (prototype)',
              style: TextStyle(color: Colors.white70, fontSize: 15),
            ),
          ),
          const Divider(color: Colors.white12, height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Help & Support',
              style: TextStyle(color: Colors.white70, fontSize: 15),
            ),
            trailing: const Icon(Icons.chevron_right, color: Colors.white38),
            onTap: () {},
          ),
          const SizedBox(height: 24),
          _sectionHeader('Prototype Demo'),
          _buildToggleTile(
            title: 'Demo sequence mode',
            subtitle: 'Uses predefined signs after camera capture',
            value: _demoSequence,
            onChanged: (val) {
              setState(() => _demoSequence = val);
              widget.onDemoSequenceChanged(val);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildParticipantPicker() {
    final options = widget.participants.isEmpty
        ? ['P01', 'P02', 'P03', 'P04', 'P05', 'P06']
        : widget.participants;

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: options.map((p) {
        final isSelected = _participant == p;
        return GestureDetector(
          onTap: () {
            setState(() => _participant = p);
            widget.onParticipantChanged(p);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: BoxDecoration(
              color: isSelected
                  ? const Color(0xFF7C6FCD)
                  : const Color(0xFF2A2A2A),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: isSelected ? const Color(0xFF7C6FCD) : Colors.white24,
                width: 1.5,
              ),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: const Color(0xFF7C6FCD).withValues(alpha: 0.4),
                        blurRadius: 8,
                        spreadRadius: 1,
                      )
                    ]
                  : null,
            ),
            child: Text(
              p,
              style: TextStyle(
                color: isSelected ? Colors.white : Colors.white70,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                fontSize: 14,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildColorPicker() {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: _colorOptions.map((option) {
        final color = option.$1;
        final label = option.$2;
        final isSelected = _skeletonColor.toARGB32() == color.toARGB32();
        return GestureDetector(
          onTap: () {
            setState(() => _skeletonColor = color);
            widget.onColorChanged(color);
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected ? Colors.white : Colors.white24,
                    width: isSelected ? 3 : 1.5,
                  ),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                              color: color.withValues(alpha: 0.6),
                              blurRadius: 10,
                              spreadRadius: 2)
                        ]
                      : null,
                ),
                child: isSelected
                    ? const Icon(Icons.check, color: Colors.white, size: 20)
                    : null,
              ),
              const SizedBox(height: 4),
              Text(label,
                  style: const TextStyle(color: Colors.white54, fontSize: 11)),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          color: Color(0xFF7C6FCD),
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
      ),
    );
  }

  Widget _buildToggleTile({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(color: Colors.white, fontSize: 15)),
                const SizedBox(height: 2),
                Text(subtitle,
                    style:
                        const TextStyle(color: Colors.white38, fontSize: 12)),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: const Color(0xFF7C6FCD),
            activeTrackColor: const Color(0xFF7C6FCD).withValues(alpha: 0.5),
          ),
        ],
      ),
    );
  }

  Widget _buildTipsCard() {
    const tips = [
      (Icons.wb_sunny_outlined, 'Good lighting required'),
      (Icons.straighten, '1-2 meters from camera'),
      (Icons.accessibility_new, 'Chest-to-head framing'),
      (Icons.person_outline, 'Single signer only'),
      (Icons.image_outlined, 'Clear background recommended'),
    ];

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: tips.map((tip) {
          return ListTile(
            dense: true,
            leading: Icon(tip.$1, color: Colors.white70, size: 22),
            title: Text(
              tip.$2,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
          );
        }).toList(),
      ),
    );
  }
}
