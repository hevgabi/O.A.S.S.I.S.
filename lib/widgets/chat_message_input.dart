import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/ui_constants.dart';

class ChatMessageInput extends StatelessWidget {
  const ChatMessageInput({
    super.key,
    required this.controller,
    required this.onSend,
    this.isSending = false,
  });
  final TextEditingController controller;
  final VoidCallback onSend;
  final bool isSending;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Center(
      heightFactor: 1,
      child: Container(
        constraints: const BoxConstraints(maxWidth: UiConstants.maxChatWidth),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                textInputAction: TextInputAction.send,
                // A text keyboard keeps Enter as Send while long messages wrap.
                keyboardType: TextInputType.text,
                textCapitalization: TextCapitalization.sentences,
                minLines: 1,
                maxLines: 5,
                // Keeps the keyboard open after sending.
                onEditingComplete: () {},
                onSubmitted: (_) => onSend(),
                style: const TextStyle(color: AppColors.ink, fontSize: 16),
                decoration: InputDecoration(
                  hintText: 'Type a message',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 16,
                  ),
                  border: _pill(),
                  enabledBorder: _pill(),
                  focusedBorder: _pill(AppColors.water),
                ),
              ),
            ),
            const SizedBox(width: 10),
            IconButton.filled(
              tooltip: 'Send',
              onPressed: isSending ? null : onSend,
              style: IconButton.styleFrom(
                fixedSize: const Size.square(56),
                disabledBackgroundColor: AppColors.waterTint,
              ),
              icon: const Icon(Icons.arrow_upward_rounded),
            ),
          ],
        ),
      ),
    ),
  );

  static OutlineInputBorder _pill([Color? color]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(28),
    borderSide: color == null
        ? BorderSide.none
        : BorderSide(color: color, width: 1.6),
  );
}
