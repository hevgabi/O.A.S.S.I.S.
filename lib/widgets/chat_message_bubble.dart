import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/ui_constants.dart';
import 'entry_image.dart';
import 'fox.dart';
import 'response_feedback_controls.dart';

class ChatMessageBubble extends StatelessWidget {
  const ChatMessageBubble({
    super.key,
    required this.text,
    required this.isUser,
    this.imageId,
    this.feedback,
    this.onFeedbackChanged,
    this.isPending = false,
    this.isFailed = false,
    this.onRetry,
    this.onEdit,
    this.onDelete,
  });
  final String text;
  final bool isUser;
  final String? imageId;
  final FeedbackType? feedback;
  final ValueChanged<FeedbackType>? onFeedbackChanged;
  final bool isPending;
  final bool isFailed;
  final VoidCallback? onRetry;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  static const _userRadius = BorderRadius.only(
    topLeft: Radius.circular(20),
    topRight: Radius.circular(20),
    bottomLeft: Radius.circular(20),
    bottomRight: Radius.circular(6),
  );
  static const _oassisRadius = BorderRadius.only(
    topLeft: Radius.circular(6),
    topRight: Radius.circular(20),
    bottomLeft: Radius.circular(20),
    bottomRight: Radius.circular(20),
  );

  @override
  Widget build(BuildContext context) {
    final maxWidth =
        math.min(MediaQuery.sizeOf(context).width, UiConstants.maxChatWidth) *
        0.74;
    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _userBubble(),
              if (isPending) ...[
                const SizedBox(height: 4),
                const Text(
                  'Sending...',
                  style: TextStyle(fontSize: 12, color: AppColors.inkMuted),
                ),
              ],
              if (isFailed) ...[
                const SizedBox(height: 4),
                TextButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Retry'),
                ),
              ],
              if (!isPending &&
                  !isFailed &&
                  (onEdit != null || onDelete != null))
                PopupMenuButton<_MessageAction>(
                  tooltip: 'Message options',
                  iconSize: 20,
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.more_horiz, color: AppColors.inkMuted),
                  onSelected: (action) {
                    if (action == _MessageAction.edit) onEdit?.call();
                    if (action == _MessageAction.delete) onDelete?.call();
                  },
                  itemBuilder: (context) => [
                    if (onEdit != null)
                      const PopupMenuItem(
                        value: _MessageAction.edit,
                        child: Text('Edit message'),
                      ),
                    if (onDelete != null)
                      const PopupMenuItem(
                        value: _MessageAction.delete,
                        child: Text('Delete message'),
                      ),
                  ],
                ),
            ],
          ),
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(right: 10, top: 2),
          child: FoxFace(),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'OASSIS',
                style: TextStyle(
                  color: AppColors.waterDeep,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 4),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: _oassisBubble(),
              ),
              if (imageId != null) ...[
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: EntryImage(imageId: imageId!),
                ),
              ],
              if (onFeedbackChanged != null) ...[
                const SizedBox(height: 8),
                ResponseFeedbackControls(
                  value: feedback,
                  onChanged: onFeedbackChanged!,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _userBubble() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(
      color: AppColors.water,
      borderRadius: _userRadius,
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: AppColors.white,
        fontSize: 15,
        height: 1.45,
      ),
    ),
  );

  Widget _oassisBubble() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(
      color: AppColors.white,
      borderRadius: _oassisRadius,
    ),
    child: Text(
      text,
      style: const TextStyle(color: AppColors.ink, fontSize: 15, height: 1.45),
    ),
  );
}

enum _MessageAction { edit, delete }
