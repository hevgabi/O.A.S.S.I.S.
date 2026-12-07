import 'package:flutter/material.dart';
import '../../theme/app_colors.dart';

import '../../models/knowledge_entry.dart';
import '../../models/unanswered_inquiry.dart';
import '../../services/admin_service.dart';
import '../../services/knowledge_base_service.dart';
import 'knowledge_entry_editor.dart';

typedef _OpenQuestions = ({
  List<TopicSuggestion> topics,
  List<UnansweredInquiry> inquiries,
});

class UnansweredInquiriesScreen extends StatefulWidget {
  const UnansweredInquiriesScreen({super.key, this.refresh = 0});

  /// The list reloads when this changes.
  final int refresh;

  @override
  State<UnansweredInquiriesScreen> createState() =>
      _UnansweredInquiriesScreenState();
}

class _UnansweredInquiriesScreenState extends State<UnansweredInquiriesScreen> {
  late Future<_OpenQuestions> _questions;

  static const Color _ink = AppColors.ink;
  static const Color _teal = AppColors.water;

  @override
  void initState() {
    super.initState();
    _load();
    _buildNewTopics();
  }

  @override
  void didUpdateWidget(UnansweredInquiriesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refresh != oldWidget.refresh) {
      _load();
      _buildNewTopics();
    }
  }

  void _load() {
    _questions = _fetch();
  }

  Future<_OpenQuestions> _fetch() async {
    final (topics, inquiries) = await (
      AdminService.instance.getTopics(),
      AdminService.instance.getUnansweredInquiries(),
    ).wait;
    final grouped = {
      for (final topic in topics)
        for (final question in topic.questions) question.id,
    };
    return (
      topics: topics,
      inquiries: [
        for (final inquiry in inquiries)
          if (!grouped.contains(inquiry.id)) inquiry,
      ],
    );
  }

  Future<void> _buildNewTopics() async {
    try {
      final built = await AdminService.instance.buildTopics();
      if (built > 0 && mounted) setState(_load);
    } catch (error) {
      // The questions are still listed one by one until the next try.
      debugPrint('build topics failed: $error');
    }
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.month}/${local.day}/${local.year} · '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  /// The Admin writes the answer; [resolve] then closes the question or topic.
  Future<void> _createEntry(
    String title,
    Future<void> Function(String entryId) resolve,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    KnowledgeEntry? entry;
    await KnowledgeEntryEditor.open(
      context,
      initialTitle: title.length > 200 ? title.substring(0, 200) : title,
      onSave: (draft) async {
        entry = await KnowledgeBaseService.instance.addEntry(
          title: draft.title,
          content: draft.content,
          status: draft.status,
          category: draft.category,
          office: draft.office,
          validUntil: draft.validUntil,
          imageId: draft.imageId,
        );
      },
    );
    final saved = entry;
    if (saved == null) return;
    var message = 'Saved to Knowledge Base as ${_label(saved.status)}.';
    try {
      await resolve(saved.id);
    } catch (_) {
      message += ' It is still on this list. Dismiss it.';
    }
    if (mounted) setState(_load);
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _dismiss(
    String title,
    String explanation,
    Future<void> Function() resolve,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(explanation),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Dismiss'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await resolve();
      if (mounted) setState(_load);
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not dismiss it. ${adminErrorHint(error)}'),
        ),
      );
    }
  }

  static String _label(KnowledgeEntryStatus status) => switch (status) {
    KnowledgeEntryStatus.draft => 'a draft',
    KnowledgeEntryStatus.pendingApproval => 'pending approval',
    KnowledgeEntryStatus.published => 'published',
  };

  void _showDetails(UnansweredInquiry inquiry) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Inquiry details'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(inquiry.question, style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 16),
            Text('Source: ${inquiry.sourceLabel}'),
            const SizedBox(height: 6),
            Text('Recorded: ${_formatDate(inquiry.recordedAt)}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        _sampleNotice(),
        const SizedBox(height: 14),
        FutureBuilder<_OpenQuestions>(
          future: _questions,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return _state(
                'Could not load unanswered inquiries.',
                action: TextButton(
                  onPressed: () => setState(_load),
                  child: const Text('Retry'),
                ),
              );
            }
            final (:topics, :inquiries) = snapshot.data!;
            if (topics.isEmpty && inquiries.isEmpty) {
              return _state('No unanswered inquiries.');
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (topics.isNotEmpty) ...[
                  _heading('Suggested topics'),
                  ...topics.map(_buildTopicCard),
                  if (inquiries.isNotEmpty) _heading('Other questions'),
                ],
                ...inquiries.map(_buildInquiryCard),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: const TextStyle(
          color: _ink,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );

  static const _shownQuestions = 3;

  Widget _buildTopicCard(TopicSuggestion topic) => _card(
    title: topic.title,
    details: [
      'Asked ${topic.questions.length} '
          '${topic.questions.length == 1 ? 'time' : 'times'}',
      for (final question in topic.questions.take(_shownQuestions))
        '“${question.question}”',
    ],
    actions: [
      if (topic.questions.length > _shownQuestions)
        TextButton.icon(
          onPressed: () => _showQuestions(topic),
          icon: const Icon(Icons.visibility_outlined, size: 17),
          label: const Text('View all'),
        ),
      TextButton.icon(
        onPressed: () => _dismiss(
          'Dismiss this topic?',
          'Its questions leave this list too, but stay in the logs. Nothing is '
              'added to the Knowledge Base.',
          () => AdminService.instance.resolveTopic(topic.id),
        ),
        icon: const Icon(Icons.close, size: 17),
        label: const Text('Dismiss'),
      ),
      FilledButton.icon(
        onPressed: () => _createEntry(
          topic.title,
          (entryId) =>
              AdminService.instance.resolveTopic(topic.id, entryId: entryId),
        ),
        icon: const Icon(Icons.add, size: 17),
        label: const Text('Answer it'),
      ),
    ],
  );

  void _showQuestions(TopicSuggestion topic) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(topic.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final question in topic.questions)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(question.question),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Widget _buildInquiryCard(UnansweredInquiry inquiry) => _card(
    title: inquiry.question,
    details: ['${inquiry.sourceLabel} · ${_formatDate(inquiry.recordedAt)}'],
    actions: [
      TextButton.icon(
        onPressed: () => _showDetails(inquiry),
        icon: const Icon(Icons.visibility_outlined, size: 17),
        label: const Text('View details'),
      ),
      TextButton.icon(
        onPressed: () => _dismiss(
          'Dismiss this question?',
          'Use this for spam, off-topic or already answered questions. '
              'It leaves this list but stays in the logs.',
          () => AdminService.instance.resolveInquiry(inquiry.id),
        ),
        icon: const Icon(Icons.close, size: 17),
        label: const Text('Dismiss'),
      ),
      FilledButton.icon(
        onPressed: () => _createEntry(
          inquiry.question,
          (entryId) => AdminService.instance.resolveInquiry(
            inquiry.id,
            entryId: entryId,
          ),
        ),
        icon: const Icon(Icons.add, size: 17),
        label: const Text('Answer it'),
      ),
    ],
  );

  Widget _card({
    required String title,
    required List<String> details,
    required List<Widget> actions,
  }) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    elevation: 0,
    color: Colors.white,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: _ink,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          for (final line in details) ...[
            const SizedBox(height: 7),
            Text(
              line,
              style: const TextStyle(color: AppColors.inkMuted, fontSize: 13),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(alignment: WrapAlignment.end, spacing: 8, children: actions),
        ],
      ),
    ),
  );

  Widget _sampleNotice() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
    decoration: BoxDecoration(
      color: AppColors.waterTint,
      borderRadius: BorderRadius.circular(18),
    ),
    child: const Row(
      children: [
        Icon(Icons.info_outline, size: 16, color: _teal),
        SizedBox(width: 7),
        Expanded(
          child: Text(
            'Open questions OASSIS could not answer. AI groups similar ones into suggested topics, but you write the answer with "Answer it". "Dismiss" removes spam or off-topic ones. Shows the 50 most recent.',
            style: TextStyle(color: _ink, fontSize: 12),
          ),
        ),
      ],
    ),
  );

  Widget _state(String message, {Widget? action}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32),
    child: Column(
      children: [
        Text(message, textAlign: TextAlign.center),
        ?action,
      ],
    ),
  );
}
