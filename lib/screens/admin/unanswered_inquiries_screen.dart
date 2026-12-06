import 'package:flutter/material.dart';
import '../../theme/app_colors.dart';

import '../../app_routes.dart';
import '../../models/knowledge_entry.dart';
import '../../models/unanswered_inquiry.dart';
import '../../services/admin_service.dart';
import '../../services/auth_service.dart';
import '../../services/knowledge_base_service.dart';
import 'interaction_logs_screen.dart';
import 'knowledge_base_screen.dart';
import 'knowledge_entry_editor.dart';

class UnansweredInquiriesScreen extends StatefulWidget {
  const UnansweredInquiriesScreen({super.key});

  @override
  State<UnansweredInquiriesScreen> createState() =>
      _UnansweredInquiriesScreenState();
}

class _UnansweredInquiriesScreenState extends State<UnansweredInquiriesScreen> {
  late Future<List<UnansweredInquiry>> _inquiriesFuture;

  static const Color _ink = AppColors.ink;
  static const Color _teal = AppColors.water;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _inquiriesFuture = AdminService.instance.getUnansweredInquiries();
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.month}/${local.day}/${local.year} · '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _createEntry(UnansweredInquiry inquiry) async {
    final result = await KnowledgeEntryEditor.open(
      context,
      initialTitle: inquiry.question.length > 200
          ? inquiry.question.substring(0, 200)
          : inquiry.question,
    );
    if (result == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final entry = await KnowledgeBaseService.instance.addEntry(
        title: result.title,
        content: result.content,
        status: result.status,
        category: result.category,
        office: result.office,
        validUntil: result.validUntil,
      );
      await AdminService.instance.resolveInquiry(inquiry.id, entryId: entry.id);
      if (mounted) setState(_load);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Saved to Knowledge Base as ${_label(result.status)}.'),
        ),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save the entry: $error')),
      );
    }
  }

  Future<void> _dismiss(UnansweredInquiry inquiry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Dismiss this question?'),
        content: const Text(
          'Use this for spam, off-topic or already answered questions. '
          'It leaves this list but stays in the logs.',
        ),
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
      await AdminService.instance.resolveInquiry(inquiry.id);
      if (mounted) setState(_load);
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not dismiss the question: $error')),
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

  void _navigateTo(int index) {
    final page = switch (index) {
      0 => const KnowledgeBaseScreen(),
      2 => const InteractionLogsScreen(),
      _ => null,
    };
    if (page != null) {
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute<void>(builder: (_) => page));
    }
  }

  void _logOut() {
    AuthService.instance.signOut();
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(AppRoutes.entry, (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Unanswered Inquiries'),
        titleTextStyle: const TextStyle(
          color: _ink,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        backgroundColor: AppColors.background,
        elevation: 0,
        actions: [
          TextButton.icon(
            onPressed: _logOut,
            icon: const Icon(Icons.logout_outlined, size: 18),
            label: const Text('Log out'),
            style: TextButton.styleFrom(foregroundColor: _ink),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        children: [
          _sampleNotice(),
          const SizedBox(height: 14),
          FutureBuilder<List<UnansweredInquiry>>(
            future: _inquiriesFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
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
              final inquiries = snapshot.data ?? const <UnansweredInquiry>[];
              if (inquiries.isEmpty) return _state('No unanswered inquiries.');
              return Column(
                children: inquiries.map(_buildInquiryCard).toList(),
              );
            },
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 1,
        onDestinationSelected: _navigateTo,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: 'Knowledge Base',
          ),
          NavigationDestination(
            icon: Icon(Icons.help_outline),
            selectedIcon: Icon(Icons.help),
            label: 'Unanswered',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Logs',
          ),
        ],
      ),
    );
  }

  Widget _buildInquiryCard(UnansweredInquiry inquiry) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    elevation: 0,
    color: Colors.white,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: AppColors.line),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            inquiry.question,
            style: const TextStyle(
              color: _ink,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            '${inquiry.sourceLabel} · ${_formatDate(inquiry.recordedAt)}',
            style: const TextStyle(color: AppColors.inkMuted, fontSize: 13),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: () => _showDetails(inquiry),
                icon: const Icon(Icons.visibility_outlined, size: 17),
                label: const Text('View details'),
              ),
              TextButton.icon(
                onPressed: () => _dismiss(inquiry),
                icon: const Icon(Icons.close, size: 17),
                label: const Text('Dismiss'),
              ),
              FilledButton.icon(
                onPressed: () => _createEntry(inquiry),
                icon: const Icon(Icons.add, size: 17),
                label: const Text('Answer it'),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _sampleNotice() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
    decoration: BoxDecoration(
      color: AppColors.waterTint,
      borderRadius: BorderRadius.circular(8),
    ),
    child: const Row(
      children: [
        Icon(Icons.info_outline, size: 16, color: _teal),
        SizedBox(width: 7),
        Expanded(
          child: Text(
            'Open questions OASSIS could not answer. "Answer it" turns one into a knowledge entry; "Dismiss" removes spam or off-topic ones. Shows the 50 most recent.',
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
