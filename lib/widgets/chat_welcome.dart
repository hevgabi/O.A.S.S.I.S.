import 'package:flutter/material.dart';

import '../services/fox_setting.dart';
import '../theme/app_colors.dart';
import 'fox.dart';

/// Shown in the Student and Visitor chats before the first message.
class ChatWelcome extends StatelessWidget {
  const ChatWelcome({
    super.key,
    required this.title,
    required this.message,
    required this.suggestions,
    required this.onSelected,
    this.note,
  });

  final String title;
  final String message;
  final List<String> suggestions;
  final String? note;

  /// Null turns the suggestions off.
  final ValueChanged<String>? onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ValueListenableBuilder(
              valueListenable: FoxSetting.isOn,
              builder: (context, isOn, _) => isOn
                  ? const Fox(size: 140, mood: FoxMood.wave)
                  : const FoxFace(size: 72),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    message,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: AppColors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        for (final question in suggestions)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: OutlinedButton(
              onPressed: onSelected == null
                  ? null
                  : () => onSelected!(question),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.earthDeep,
                backgroundColor: AppColors.white,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                side: BorderSide.none,
                textStyle: Theme.of(context).textTheme.bodyMedium,
              ),
              child: Text(question),
            ),
          ),
        if (note case final note?)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              note,
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.inkMuted,
              ),
            ),
          ),
      ],
    ),
  );
}
