import 'package:flutter/material.dart';

import '../../models/knowledge_entry.dart';
import '../../services/knowledge_base_service.dart';
import '../../theme/app_colors.dart';
import 'knowledge_entry_editor.dart';

/// The entries OASSIS made from one official file. The Admin edits them and
/// turns each one, or the whole file, on or off.
class DocumentEntriesScreen extends StatefulWidget {
  const DocumentEntriesScreen({super.key, required this.document});

  final KnowledgeDocument document;

  @override
  State<DocumentEntriesScreen> createState() => _DocumentEntriesScreenState();
}

class _DocumentEntriesScreenState extends State<DocumentEntriesScreen> {
  final _service = KnowledgeBaseService.instance;
  List<KnowledgeEntry>? _entries;
  bool _loadFailed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await _service.getEntries();
      if (!mounted) return;
      setState(() {
        _entries = all
            .where((e) => e.sourceDocumentId == widget.document.id)
            .toList();
        _loadFailed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<void> _run(Future<void> Function() action, String failure) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(failure)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(KnowledgeEntry entry) async {
    final saved = await KnowledgeEntryEditor.open(
      context,
      entry: entry,
      onSave: (draft) => _service.updateEntry(
        entry.id,
        title: draft.title,
        content: draft.content,
        status: draft.status,
        category: draft.category,
        office: draft.office,
        validUntil: draft.validUntil,
        imageId: draft.imageId,
      ),
    );
    if (saved && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    final onCount = entries?.where((e) => e.enabled).length ?? 0;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(widget.document.fileName, overflow: TextOverflow.ellipsis),
        backgroundColor: AppColors.background,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          children: [
            const Text(
              'Entries OASSIS made from this file. Turn an entry off to stop '
              'OASSIS from using it without deleting it. OASSIS uses an entry '
              'only when it is on and Published.',
              style: TextStyle(color: AppColors.inkMuted, fontSize: 14),
            ),
            if (entries != null && entries.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                '$onCount of ${entries.length} entries on',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy || onCount == entries.length
                        ? null
                        : () => _run(
                            () => _service.setDocumentEnabled(
                              widget.document.id,
                              true,
                            ),
                            'Could not turn the entries on.',
                          ),
                    icon: const Icon(Icons.toggle_on_outlined),
                    label: const Text('Turn all on'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy || onCount == 0
                        ? null
                        : () => _run(
                            () => _service.setDocumentEnabled(
                              widget.document.id,
                              false,
                            ),
                            'Could not turn the entries off.',
                          ),
                    icon: const Icon(Icons.toggle_off_outlined),
                    label: const Text('Turn all off'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            if (_loadFailed)
              Center(
                child: TextButton(
                  onPressed: _load,
                  child: const Text('Could not load entries. Retry'),
                ),
              )
            else if (entries == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Text(
                  'No entries from this file.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              ...entries.map(_entryCard),
          ],
        ),
      ),
    );
  }

  Widget _entryCard(KnowledgeEntry entry) => Card(
    margin: const EdgeInsets.only(bottom: 10),
    elevation: 0,
    color: entry.enabled ? AppColors.white : AppColors.neutralTint,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: _busy ? null : () => _edit(entry),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(15, 12, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: entry.enabled ? AppColors.ink : AppColors.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    entry.content,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${entry.statusLabel} · ${entry.enabled ? 'On' : 'Off'}'
                    '${entry.isExpired ? ' · Expired' : ''}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
            Switch(
              value: entry.enabled,
              onChanged: _busy
                  ? null
                  : (on) => _run(
                      () => _service.setEnabled(entry.id, on),
                      'Could not change the entry.',
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}
