import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../models/chat_message.dart';
import '../theme/app_colors.dart';

enum FoxMood {
  idle,
  wave,
  think,
  talk,
  cheer,
  sorry,
  concerned,
  eyesClosed;

  static FoxMood forReply(ReplyMood mood) => switch (mood) {
    ReplyMood.happy => cheer,
    ReplyMood.concerned => concerned,
    ReplyMood.neutral => talk,
  };
}

typedef _Frame = (String name, int milliseconds);

const _waveLoop = <_Frame>[
  ('wave_04', 120),
  ('wave_05', 90),
  ('wave_06', 120),
  ('wave_05', 90),
];

/// Frames of each mood. A mood with a [loopFrom] repeats from that frame, and
/// the others play once. [still] is the pose for reduced motion.
final _moods = <FoxMood, ({List<_Frame> frames, int? loopFrom, String still})>{
  FoxMood.idle: (
    frames: [('base', 2200), ('blink', 120)],
    loopFrom: 0,
    still: 'base',
  ),
  FoxMood.wave: (
    frames: [
      ('wave_02', 80),
      ('wave_03', 80),
      ..._waveLoop,
      ..._waveLoop,
      ('wave_03', 80),
      ('wave_02', 80),
    ],
    loopFrom: null,
    still: 'base',
  ),
  FoxMood.think: (
    frames: [
      ('think_02', 100),
      ('think_03', 100),
      ('think_05', 1000),
      ('think_06', 900),
    ],
    loopFrom: 2,
    still: 'think_05',
  ),
  FoxMood.talk: (
    frames: [
      for (var i = 0; i < 8; i++) ...[('talk', 130), ('base', 110)],
    ],
    loopFrom: null,
    still: 'base',
  ),
  FoxMood.cheer: (
    frames: [
      for (var i = 0; i < 3; i++) ...[('talk', 130), ('base', 110)],
      ('wave_02', 80),
      ('wave_03', 80),
      ..._waveLoop,
      ..._waveLoop,
      ..._waveLoop,
      ('wave_03', 80),
      ('wave_02', 80),
    ],
    loopFrom: null,
    still: 'base',
  ),
  // Ears stay down until the next message, with a small nod now and then.
  FoxMood.concerned: (
    frames: [
      ('sorry_02', 100),
      ('sorry_03', 100),
      ('sorry_04', 100),
      ('sorry_05', 140),
      ('sorry_06', 3200),
      ('sorry_05', 320),
    ],
    loopFrom: 4,
    still: 'sorry_06',
  ),
  FoxMood.sorry: (
    frames: [
      ('sorry_02', 80),
      ('sorry_03', 80),
      ('sorry_04', 80),
      ('sorry_05', 100),
      ('sorry_06', 2600),
      ('sorry_05', 100),
      ('sorry_04', 80),
      ('sorry_03', 80),
      ('sorry_02', 80),
    ],
    loopFrom: null,
    still: 'sorry_06',
  ),
  FoxMood.eyesClosed: (frames: [('blink', 1000)], loopFrom: 0, still: 'blink'),
};

/// The OASSIS fox, animated frame by frame. Every mood starts and ends at the
/// base pose. It waves when tapped.
class Fox extends StatefulWidget {
  const Fox({
    super.key,
    required this.size,
    this.mood = FoxMood.idle,
    this.onMoodDone,
  });

  final double size;
  final FoxMood mood;

  /// Called after a mood that plays once, so the parent can go back to idle.
  final VoidCallback? onMoodDone;

  @override
  State<Fox> createState() => _FoxState();
}

class _FoxState extends State<Fox> {
  static final _random = Random();

  late FoxMood _playing = widget.mood;
  late String _frame = _moods[_playing]!.still;
  Timer? _timer;
  bool? _canMove;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final canMove =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (canMove == _canMove) return;
    if (_canMove == null) {
      for (final mood in _moods.values) {
        for (final (name, _) in mood.frames) {
          precacheImage(_image(name), context);
        }
      }
    }
    _canMove = canMove;
    _play(widget.mood);
  }

  @override
  void didUpdateWidget(Fox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mood != widget.mood) _play(widget.mood);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static AssetImage _image(String name) =>
      AssetImage('assets/mascot/$name.webp');

  void _play(FoxMood mood) {
    _timer?.cancel();
    _playing = mood;
    if (_canMove ?? false) {
      _show(0);
    } else {
      _frame = _moods[mood]!.still;
    }
  }

  void _show(int index) {
    final (:frames, :loopFrom, still: _) = _moods[_playing]!;
    if (index == frames.length) {
      if (loopFrom == null) {
        _play(FoxMood.idle);
        widget.onMoodDone?.call();
        return;
      }
      index = loopFrom;
    }
    final (name, milliseconds) = frames[index];
    _frame = name;
    // Uneven pauses keep the blinking natural.
    final pause = _playing == FoxMood.idle && name == 'base'
        ? _random.nextInt(2800)
        : 0;
    _timer = Timer(
      Duration(milliseconds: milliseconds + pause),
      () => setState(() => _show(index + 1)),
    );
  }

  void _wave() {
    if (_moods[_playing]!.loopFrom != null && _playing != FoxMood.idle) return;
    setState(() => _play(FoxMood.wave));
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: GestureDetector(
      onTap: _wave,
      child: Image(
        image: _image(_frame),
        width: widget.size,
        height: widget.size,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
      ),
    ),
  );
}

/// Small round picture of the fox's face, beside OASSIS replies.
class FoxFace extends StatelessWidget {
  const FoxFace({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: AppColors.sandSoft,
        shape: BoxShape.circle,
      ),
      child: Image.asset(
        'assets/mascot/face.webp',
        filterQuality: FilterQuality.medium,
      ),
    ),
  );
}
