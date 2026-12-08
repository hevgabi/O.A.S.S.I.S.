import 'package:flutter/material.dart';

import '../models/announcement.dart';
import '../services/announcement_service.dart';
import '../theme/app_colors.dart';
import '../theme/ui_constants.dart';

/// Banner for the Visitor and Student chats. Put it between the header and
/// the messages. It shows the newest active announcement, opens the full text
/// on tap, and can be closed until the chat is opened again.
///
/// If [load] fails, nothing is shown and the chat keeps working.
class AnnouncementBanner extends StatefulWidget {
  const AnnouncementBanner({super.key, this.load, this.now});

  /// Replaces the service in tests. The banner shows only the active ones.
  final Future<List<Announcement>> Function()? load;

  /// Replaces the clock in tests.
  final DateTime Function()? now;

  @override
  State<AnnouncementBanner> createState() => _AnnouncementBannerState();
}

class _AnnouncementBannerState extends State<AnnouncementBanner> {
  late final Future<List<Announcement>> _announcements = _safeLoad();
  final Set<String> _closed = {};

  Future<List<Announcement>> _safeLoad() async {
    try {
      return await (widget.load ?? AnnouncementService.instance.getActive)();
    } catch (_) {
      return const <Announcement>[];
    }
  }

  void _open(List<Announcement> shown) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Announcements'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final announcement in shown)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        announcement.title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(announcement.message),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The keyboard needs the room.
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    return FutureBuilder<List<Announcement>>(
      future: _announcements,
      builder: (context, snapshot) {
        final now = (widget.now ?? DateTime.now)();
        final shown = [
          for (final announcement in activeAnnouncements(
            snapshot.data ?? const <Announcement>[],
            now,
          ))
            if (!_closed.contains(announcement.id)) announcement,
        ];
        if (shown.isEmpty) return const SizedBox.shrink();
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: UiConstants.maxChatWidth,
            ),
            child: _card(shown),
          ),
        );
      },
    );
  }

  Widget _card(List<Announcement> shown) {
    final first = shown.first;
    final more = shown.length - 1;
    return Padding(
      key: const Key('announcement_banner'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Material(
        color: AppColors.waterTint,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _open(shown),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
            child: Row(
              children: [
                const Icon(Icons.campaign_outlined, color: AppColors.waterDeep),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        first.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.waterDeep,
                        ),
                      ),
                      Text(
                        first.message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, height: 1.3),
                      ),
                      if (more > 0)
                        Text(
                          '+$more more',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.inkMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close announcement',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () =>
                      setState(() => _closed.addAll(shown.map((a) => a.id))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
