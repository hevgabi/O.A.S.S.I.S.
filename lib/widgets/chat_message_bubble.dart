import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'oasis_header.dart';
import 'response_feedback_controls.dart';

class ChatMessageBubble extends StatelessWidget {
  const ChatMessageBubble({
    super.key,
    required this.text,
    required this.isUser,
    this.feedback,
    this.onFeedbackChanged,
    this.isPending = false,
    this.isFailed = false,
    this.isArchived = false,
    this.onRetry,
    this.onEdit,
    this.onArchive,
  });
  final String text;
  final bool isUser;
  final FeedbackType? feedback;
  final ValueChanged<FeedbackType>? onFeedbackChanged;
  final bool isPending;
  final bool isFailed;
  final bool isArchived;
  final VoidCallback? onRetry;
  final VoidCallback? onEdit;
  final VoidCallback? onArchive;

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
    final maxWidth = MediaQuery.of(context).size.width * 0.74;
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
                  !isArchived &&
                  (onEdit != null || onArchive != null))
                PopupMenuButton<_MessageAction>(
                  tooltip: 'Message options',
                  iconSize: 20,
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.more_horiz, color: AppColors.inkMuted),
                  onSelected: (action) {
                    if (action == _MessageAction.edit) onEdit?.call();
                    if (action == _MessageAction.archive) onArchive?.call();
                  },
                  itemBuilder: (context) => [
                    if (onEdit != null)
                      const PopupMenuItem(
                        value: _MessageAction.edit,
                        child: Text('Edit message'),
                      ),
                    if (onArchive != null)
                      const PopupMenuItem(
                        value: _MessageAction.archive,
                        child: Text('Archive message'),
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
          child: OasisAvatar(),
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
      color: isArchived ? AppColors.neutralTint : AppColors.water,
      borderRadius: _userRadius,
    ),
    child: Text(
      isArchived ? 'This message was archived.' : text,
      style: TextStyle(
        color: isArchived ? AppColors.inkMuted : AppColors.white,
        fontSize: 16,
        height: 1.35,
        fontStyle: isArchived ? FontStyle.italic : FontStyle.normal,
      ),
    ),
  );

  Widget _oassisBubble() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(
      color: AppColors.white,
      borderRadius: _oassisRadius,
      border: Border.all(color: AppColors.line),
    ),
    child: Text(
      text,
      style: const TextStyle(color: AppColors.ink, fontSize: 16, height: 1.35),
    ),
  );
}

enum _MessageAction { edit, archive }
