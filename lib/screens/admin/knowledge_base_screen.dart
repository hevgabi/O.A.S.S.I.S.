import 'package:flutter/material.dart';
import '../../theme/app_colors.dart';

import '../../app_routes.dart';
import '../../models/knowledge_entry.dart';
import '../../services/auth_service.dart';
import '../../services/knowledge_base_service.dart';
import 'documents_screen.dart';
import 'interaction_logs_screen.dart';
import 'knowledge_entry_editor.dart';
import 'students_screen.dart';
import 'unanswered_inquiries_screen.dart';

class KnowledgeBaseScreen extends StatefulWidget {
  const KnowledgeBaseScreen({super.key});

  @override
  State<KnowledgeBaseScreen> createState() => _KnowledgeBaseScreenState();
}

class _KnowledgeBaseScreenState extends State<KnowledgeBaseScreen> {
  final KnowledgeBaseService _service = KnowledgeBaseService.instance;
  late Future<List<KnowledgeEntry>> _entriesFuture;
  final TextEditingController _search = TextEditingController();
  KnowledgeEntryStatus? _filter;

  static const Color _ink = AppColors.ink;

  @override
  void initState() {
    super.initState();
    _loadEntries();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _openDocuments() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const DocumentsScreen()),
    );
    if (mounted) setState(_loadEntries);
  }

  void _loadEntries() {
    _entriesFuture = _service.getEntries();
  }

  Future<void> _showEntryForm({KnowledgeEntry? entry}) async {
    final result = await KnowledgeEntryEditor.open(context, entry: entry);

    if (result == null || !mounted) return;

    try {
      if (entry == null) {
        await _service.addEntry(
          title: result.title,
          content: result.content,
          status: result.status,
          category: result.category,
          office: result.office,
          validUntil: result.validUntil,
        );
      } else {
        await _service.updateEntry(
          entry.id,
          title: result.title,
          content: result.content,
          status: result.status,
          category: result.category,
          office: result.office,
          validUntil: result.validUntil,
        );
      }
      if (!mounted) return;
      setState(_loadEntries);
    } catch (error) {
      if (mounted) _showError('Could not save the entry', error);
    }
  }

  Future<void> _deleteEntry(KnowledgeEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete entry?'),
        content: Text(
          '“${entry.title}” will be permanently removed from the knowledge base.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _service.deleteEntry(entry.id);
      if (mounted) setState(_loadEntries);
    } catch (error) {
      if (mounted) _showError('Could not delete the entry', error);
    }
  }

  void _showError(String action, Object error) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$action: $error')));
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.month}/${local.day}/${local.year} · '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  void _navigateTo(int index) {
    final page = switch (index) {
      1 => const UnansweredInquiriesScreen(),
      2 => const InteractionLogsScreen(),
      3 => const StudentsScreen(),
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
        title: const Text('Knowledge Base'),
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
      body: FutureBuilder<List<KnowledgeEntry>>(
        future: _entriesFuture,
        builder: (context, snapshot) {
          final entries = snapshot.data ?? const <KnowledgeEntry>[];
          final query = _search.text.trim().toLowerCase();
          final shown = entries
              .where(
                (e) =>
                    (_filter == null || e.status == _filter) &&
                    (query.isEmpty ||
                        e.title.toLowerCase().contains(query) ||
                        e.content.toLowerCase().contains(query) ||
                        (e.office?.toLowerCase().contains(query) ?? false)),
              )
              .toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            children: [
              const Text(
                'OASSIS answers only from Published entries.',
                style: TextStyle(color: AppColors.inkMuted, fontSize: 14),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: () => _showEntryForm(),
                icon: const Icon(Icons.add),
                label: const Text('Add entry'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _openDocuments,
                icon: const Icon(Icons.upload_file),
                label: const Text('Official files'),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search entries',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _filterChip('All', null, entries.length),
                    for (final status in KnowledgeEntryStatus.values)
                      _filterChip(
                        _statusName(status),
                        status,
                        entries.where((e) => e.status == status).length,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (snapshot.connectionState == ConnectionState.waiting)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (snapshot.hasError)
                _stateMessage(
                  'Could not load knowledge entries.',
                  action: TextButton(
                    onPressed: () => setState(_loadEntries),
                    child: const Text('Retry'),
                  ),
                )
              else if (entries.isEmpty)
                _stateMessage('No entries yet. Add the first one above.')
              else if (shown.isEmpty)
                _stateMessage('No entries match your search or filter.')
              else
                ...shown.map(_buildEntryCard),
            ],
          );
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 0,
        onDestinationSelected: _navigateTo,
        destinations: adminDestinations,
      ),
    );
  }

  Widget _buildEntryCard(KnowledgeEntry entry) {
    final statusColor = switch (entry.status) {
      KnowledgeEntryStatus.published => AppColors.waterTint,
      KnowledgeEntryStatus.pendingApproval => AppColors.sandSoft,
      KnowledgeEntryStatus.draft => AppColors.neutralTint,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: AppColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showEntryForm(entry: entry),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.title,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                entry.content,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.inkMuted, fontSize: 13),
              ),
              if (entry.office != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.place_outlined,
                      size: 15,
                      color: AppColors.earth,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        entry.office!,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Chip(
                    label: Text(entry.statusLabel),
                    backgroundColor: statusColor,
                    visualDensity: VisualDensity.compact,
                  ),
                  Chip(
                    label: Text(entry.category.label),
                    backgroundColor: AppColors.white,
                    side: const BorderSide(color: AppColors.line),
                    visualDensity: VisualDensity.compact,
                  ),
                  if (entry.isExpired)
                    const Chip(
                      label: Text('Expired'),
                      labelStyle: TextStyle(
                        color: AppColors.error,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  Text(
                    'Updated ${_formatDate(entry.updatedAt)}',
                    style: const TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const Divider(height: 18),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: () => _showEntryForm(entry: entry),
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text('Edit'),
                  ),
                  TextButton.icon(
                    onPressed: () => _deleteEntry(entry),
                    icon: const Icon(Icons.delete_outline, size: 17),
                    label: const Text('Delete'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _statusName(KnowledgeEntryStatus status) => switch (status) {
    KnowledgeEntryStatus.draft => 'Draft',
    KnowledgeEntryStatus.pendingApproval => 'Pending approval',
    KnowledgeEntryStatus.published => 'Published',
  };

  Widget _filterChip(String label, KnowledgeEntryStatus? status, int count) =>
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: FilterChip(
          label: Text('$label ($count)'),
          selected: _filter == status,
          showCheckmark: false,
          onSelected: (_) => setState(() => _filter = status),
        ),
      );

  Widget _stateMessage(String message, {Widget? action}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32),
    child: Column(
      children: [
        Text(message, textAlign: TextAlign.center),
        ?action,
      ],
    ),
  );
}
