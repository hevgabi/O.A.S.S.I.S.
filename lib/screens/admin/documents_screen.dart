import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../services/knowledge_base_service.dart';
import '../../theme/app_colors.dart';
import 'document_entries_screen.dart';

/// Admin uploads official files. OASSIS reads each file once and turns it into
/// draft knowledge entries for the Admin to review and publish.
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  static const _maxBytes = 20 * 1024 * 1024;
  static const _extensions = ['pdf', 'docx', 'csv', 'txt', 'md'];

  final _service = KnowledgeBaseService.instance;
  List<KnowledgeDocument>? _documents;
  bool _loadFailed = false;
  bool _uploading = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final documents = await _service.getDocuments();
      if (!mounted) return;
      setState(() {
        _documents = documents;
        _loadFailed = false;
      });
      _poll?.cancel();
      if (documents.any((d) => d.status == 'processing')) {
        _poll = Timer(const Duration(seconds: 4), _load);
      }
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<void> _upload() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: _extensions,
    );
    if (picked.isEmpty || !mounted) return;
    final file = picked.first;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _uploading = true);
    try {
      final bytes = await file.xFile.readAsBytes();
      if (bytes.length > _maxBytes) {
        messenger.showSnackBar(
          const SnackBar(content: Text('The file is over 20 MB.')),
        );
        return;
      }
      await _service.uploadDocument(file.name, bytes);
      messenger.showSnackBar(
        SnackBar(content: Text('Uploaded ${file.name}. OASSIS is reading it.')),
      );
      await _load();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not upload the file. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _retry(KnowledgeDocument document) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _service.retryDocument(document.id);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not retry the file. Try again.')),
      );
    }
    await _load();
  }

  Future<void> _delete(KnowledgeDocument document) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this file?'),
        content: Text(
          'This also deletes the ${document.entryCount} entries made from '
          '${document.fileName}, including published ones. OASSIS stops using '
          'them right away. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _service.deleteDocument(document.id);
      await _load();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete the file.')),
      );
    }
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.month}/${local.day}/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final documents = _documents;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Official files'),
        backgroundColor: AppColors.background,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          children: [
            const Text(
              'Upload an official campus file (PDF, Word, CSV, or text, up to 20 MB). '
              'OASSIS reads it once and makes draft entries. Check each draft '
              'in the Knowledge Base, then publish it. OASSIS answers only '
              'from published entries. Tap a file to see, edit, or turn off '
              'its entries.',
              style: TextStyle(color: AppColors.inkMuted, fontSize: 14),
            ),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: _uploading ? null : _upload,
              icon: _uploading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.upload_file),
              label: Text(_uploading ? 'Uploading…' : 'Upload a file'),
            ),
            const SizedBox(height: 20),
            if (_loadFailed)
              Center(
                child: TextButton(
                  onPressed: _load,
                  child: const Text('Could not load files. Retry'),
                ),
              )
            else if (documents == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (documents.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Text('No files yet.', textAlign: TextAlign.center),
              )
            else
              ...documents.map(_documentCard),
          ],
        ),
      ),
    );
  }

  Widget _documentCard(KnowledgeDocument document) {
    final (status, color) = switch (document.status) {
      'processing' => (
        document.totalParts == null
            ? 'Reading…'
            : 'Reading part ${document.partsDone + 1} of ${document.totalParts}'
                  ' · ${document.entryCount} entries so far',
        AppColors.earth,
      ),
      'failed' => (
        document.error ?? 'Could not read this file.',
        AppColors.error,
      ),
      _ => (
        document.entryCount == 0
            ? 'No entries found in this file'
            : '${document.entryCount} draft entries made',
        AppColors.water,
      ),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: AppColors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ListTile(
        onTap: document.status == 'processing'
            ? null
            : () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => DocumentEntriesScreen(document: document),
                  ),
                );
                _load();
              },
        leading: Icon(
          document.status == 'processing'
              ? Icons.hourglass_top
              : Icons.description_outlined,
          color: color,
        ),
        title: Text(
          document.fileName,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '$status · ${_formatDate(document.uploadedAt)}',
          style: TextStyle(color: color, fontSize: 13),
        ),
        trailing: document.status == 'processing'
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (document.status == 'failed')
                    IconButton(
                      tooltip: 'Retry',
                      icon: const Icon(Icons.refresh),
                      onPressed: () => _retry(document),
                    ),
                  IconButton(
                    tooltip: 'Delete file',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(document),
                  ),
                ],
              ),
      ),
    );
  }
}
