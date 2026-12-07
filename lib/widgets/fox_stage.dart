import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'entry_image.dart';
import 'fox.dart';

/// The fox at the end of a chat. It thinks in a cloud while OASSIS works on a
/// reply, then says the reply in a comic speech bubble.
class FoxStage extends StatelessWidget {
  const FoxStage({
    super.key,
    required this.mood,
    required this.onMoodDone,
    this.isThinking = false,
    this.text,
    this.imageId,
    this.action,
    this.beside,
  });

  final FoxMood mood;
  final VoidCallback onMoodDone;
  final bool isThinking;
  final String? text;
  final String? imageId;

  /// Shown in the bubble, under the text.
  final Widget? action;

  /// Shown to the right of the fox.
  final Widget? beside;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isThinking)
          const _ThoughtCloud()
        else if (text case final text?)
          _speechBubble(text),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Fox(size: 144, mood: mood, onMoodDone: onMoodDone),
            const SizedBox(width: 8),
            Expanded(child: beside ?? const SizedBox.shrink()),
          ],
        ),
      ],
    ),
  );

  Widget _speechBubble(String text) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        constraints: const BoxConstraints(minWidth: 130),
        margin: const EdgeInsets.only(right: 20),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text,
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: 15,
                height: 1.45,
              ),
            ),
            if (imageId case final imageId?) ...[
              const SizedBox(height: 10),
              EntryImage(imageId: imageId),
            ],
            if (action case final action?) ...[
              const SizedBox(height: 10),
              action,
            ],
          ],
        ),
      ),
      const Padding(
        padding: EdgeInsets.only(left: 68),
        child: CustomPaint(size: Size(24, 15), painter: _TailPainter()),
      ),
    ],
  );
}

class _TailPainter extends CustomPainter {
  const _TailPainter();

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    // Starts 1 px inside the bubble, so no line shows between them.
    Path()
      ..moveTo(0, -1)
      ..lineTo(size.width, -1)
      ..lineTo(size.width * 0.15, size.height)
      ..close(),
    Paint()..color = AppColors.white,
  );

  @override
  bool shouldRepaint(covariant _TailPainter oldDelegate) => false;
}

class _ThoughtCloud extends StatefulWidget {
  const _ThoughtCloud();

  @override
  State<_ThoughtCloud> createState() => _ThoughtCloudState();
}

class _ThoughtCloudState extends State<_ThoughtCloud> {
  Timer? _timer;
  int _active = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _timer?.cancel();
    if (MediaQuery.disableAnimationsOf(context)) return;
    _timer = Timer.periodic(
      const Duration(milliseconds: 300),
      (_) => setState(() => _active = (_active + 1) % 3),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: 'OASSIS is typing',
    child: Padding(
      padding: const EdgeInsets.only(left: 60),
      child: CustomPaint(
        size: const Size(140, 100),
        painter: _CloudPainter(_active),
      ),
    ),
  );
}

class _CloudPainter extends CustomPainter {
  const _CloudPainter(this.active);

  final int active;

  @override
  void paint(Canvas canvas, Size size) {
    final white = Paint()..color = AppColors.white;
    canvas.drawRRect(
      RRect.fromLTRBR(12, 18, 136, 74, const Radius.circular(28)),
      white,
    );
    for (final (x, y, radius) in const [
      (50.0, 26.0, 22.0),
      (88.0, 24.0, 24.0),
      (26.0, 80.0, 8.0),
      (14.0, 94.0, 4.5),
    ]) {
      canvas.drawCircle(Offset(x, y), radius, white);
    }
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(
        Offset(58 + i * 16, 46),
        i == active ? 5 : 4,
        Paint()..color = i == active ? AppColors.water : AppColors.waterLight,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CloudPainter oldDelegate) =>
      oldDelegate.active != active;
}

/// Waiting for a reply while the fox is off.
class TypingRow extends StatelessWidget {
  const TypingRow({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: 'OASSIS is typing',
    excludeSemantics: true,
    child: const Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          FoxFace(),
          SizedBox(width: 10),
          Text(
            'OASSIS is typing...',
            style: TextStyle(
              fontSize: 15,
              fontStyle: FontStyle.italic,
              color: AppColors.inkMuted,
            ),
          ),
        ],
      ),
    ),
  );
}
