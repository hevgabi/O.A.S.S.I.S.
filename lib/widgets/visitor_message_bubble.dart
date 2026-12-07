import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/ui_constants.dart';
import 'chat_message_bubble.dart';

/// The Student chat bubble with the time under it, for the Visitor chat.
class VisitorMessageBubble extends StatelessWidget {
  const VisitorMessageBubble({
    super.key,
    required this.text,
    required this.isUser,
    required this.sentAt,
    this.isSample = false,
    this.imageId,
  });

  final String text;
  final bool isUser;
  final DateTime sentAt;
  final bool isSample;
  final String? imageId;

  static String formatTime(DateTime t) {
    final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final minute = t.minute.toString().padLeft(2, '0');
    final period = t.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }

  static String caption(DateTime sentAt, {required bool isSample}) => isSample
      ? 'Sample response  |  ${formatTime(sentAt)}'
      : formatTime(sentAt);

  @override
  Widget build(BuildContext context) {
    final time = formatTime(sentAt);

    final message = Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: isUser
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          ChatMessageBubble(text: text, isUser: isUser, imageId: imageId),
          Padding(
            // Lines up with the OASSIS bubble, past its avatar.
            padding: EdgeInsets.only(top: 4, left: isUser ? 0 : 50, right: 4),
            child: Text(
              caption(sentAt, isSample: isSample),
              style: const TextStyle(
                fontSize: UiConstants.captionSize,
                color: AppColors.inkMuted,
              ),
            ),
          ),
        ],
      ),
    );
    if (!isUser) return message;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: 'You said: $text. Sent at $time.',
      child: message,
    );
  }
}
