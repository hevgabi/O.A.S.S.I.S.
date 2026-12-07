import 'package:flutter/material.dart';

import '../../models/interaction_log.dart';
import '../../models/unanswered_inquiry.dart';
import '../../services/admin_service.dart';
import '../../theme/app_colors.dart';

/// For example "Dec 8, 2026 · 2:05 PM to 2:20 PM".
String formatLogTime(BuildContext context, InteractionLog log) {
  final start = log.startedAt.toLocal();
  final end = log.endedAt.toLocal();
  final words = MaterialLocalizations.of(context);
  String time(DateTime date) => TimeOfDay.fromDateTime(date).format(context);
  final first = '${words.formatShortDate(start)} · ${time(start)}';
  if (!DateUtils.isSameDay(start, end)) {
    return '$first to ${words.formatShortDate(end)} · ${time(end)}';
  }
  return time(start) == time(end) ? first : '$first to ${time(end)}';
}

/// What one log is about, and the conversation inside it.
class LogDetailsScreen extends StatefulWidget {
  const LogDetailsScreen({super.key, required this.log});

  final InteractionLog log;

  @override
  State<LogDetailsScreen> createState() => _LogDetailsScreenState();
}

class _LogDetailsScreenState extends State<LogDetailsScreen> {
  late Future<List<LogItem>> _items = _load();

  Future<List<LogItem>> _load() =>
      AdminService.instance.getLogItems(widget.log.id);

  static const _muted = TextStyle(color: AppColors.inkMuted, fontSize: 13);

  @override
  Widget build(BuildContext context) {
    final log = widget.log;
    return Scaffold(
      appBar: AppBar(title: const Text('Log details')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Text(
            log.title,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 8),
          Text(log.who, style: _muted),
          const SizedBox(height: 2),
          Text(formatLogTime(context, log), style: _muted),
          if (log.summary.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              log.summary,
              style: const TextStyle(fontSize: 15, height: 1.45),
            ),
          ],
          if (log.keywords.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final keyword in log.keywords)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.sandSoft,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      keyword,
                      style: const TextStyle(
                        color: AppColors.earthDeep,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 26),
          const Text(
            'Conversation',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<LogItem>>(
            future: _items,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.error case final error?) {
                return Column(
                  children: [
                    Text(
                      'Could not load the conversation. '
                      '${adminErrorHint(error)}',
                      textAlign: TextAlign.center,
                    ),
                    TextButton(
                      onPressed: () => setState(() => _items = _load()),
                      child: const Text('Retry'),
                    ),
                  ],
                );
              }
              return Column(
                children: [for (final item in snapshot.data!) _item(item)],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _item(LogItem item) {
    final isVisitor = widget.log.sourceType == InquirySourceType.visitor;
    final time = TimeOfDay.fromDateTime(
      item.recordedAt.toLocal(),
    ).format(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${isVisitor ? 'Visitor' : 'Student'} · $time', style: _muted),
          const SizedBox(height: 4),
          SelectableText(
            item.question,
            style: const TextStyle(
              fontSize: 15,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            item.answered == false ? 'OASSIS · No answer yet' : 'OASSIS',
            style: _muted.copyWith(
              color: item.answered == false ? AppColors.earth : null,
              fontWeight: item.answered == false ? FontWeight.w600 : null,
            ),
          ),
          const SizedBox(height: 4),
          if (item.answer case final answer?)
            SelectableText(
              answer,
              style: const TextStyle(fontSize: 15, height: 1.45),
            )
          else
            const Text('The reply is not kept in the logs.', style: _muted),
        ],
      ),
    );
  }
}
