import 'package:flutter/material.dart';

import '../../models/knowledge_entry.dart';
import '../../theme/app_colors.dart';

typedef EntryDraft = ({
  String title,
  String content,
  KnowledgeEntryStatus status,
  KnowledgeCategory category,
  String? office,
  DateTime? validUntil,
});

/// Full-screen form for adding or editing a knowledge entry. Pops with an
/// [EntryDraft], or null when the admin leaves without saving.
class KnowledgeEntryEditor extends StatefulWidget {
  const KnowledgeEntryEditor({super.key, this.entry, this.initialTitle});

  final KnowledgeEntry? entry;

  /// Prefills the title, e.g. from an unanswered question.
  final String? initialTitle;

  static Future<EntryDraft?> open(
    BuildContext context, {
    KnowledgeEntry? entry,
    String? initialTitle,
  }) => Navigator.of(context).push<EntryDraft>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) =>
          KnowledgeEntryEditor(entry: entry, initialTitle: initialTitle),
    ),
  );

  @override
  State<KnowledgeEntryEditor> createState() => _KnowledgeEntryEditorState();
}

class _KnowledgeEntryEditorState extends State<KnowledgeEntryEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _content;
  late final TextEditingController _office;
  late KnowledgeEntryStatus _status;
  late KnowledgeCategory _category;
  DateTime? _validUntil;
  late final String _startTitle;
  late final String _startContent;
  late final KnowledgeEntryStatus _startStatus;

  static const _statusHelp = {
    KnowledgeEntryStatus.draft: 'Only admins see it. OASSIS does not use it.',
    KnowledgeEntryStatus.pendingApproval:
        'Ready for another admin to check. OASSIS does not use it yet.',
    KnowledgeEntryStatus.published:
        'OASSIS uses it to answer students and visitors right away.',
  };

  @override
  void initState() {
    super.initState();
    _startTitle = widget.entry?.title ?? widget.initialTitle ?? '';
    _startContent = widget.entry?.content ?? '';
    _startStatus = widget.entry?.status ?? KnowledgeEntryStatus.draft;
    _title = TextEditingController(text: _startTitle);
    _content = TextEditingController(text: _startContent);
    _status = _startStatus;
    _office = TextEditingController(text: widget.entry?.office ?? '');
    _category = widget.entry?.category ?? KnowledgeCategory.general;
    _validUntil = widget.entry?.validUntil;
  }

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    _office.dispose();
    super.dispose();
  }

  bool get _changed =>
      _title.text != _startTitle ||
      _content.text != _startContent ||
      _status != _startStatus ||
      _office.text != (widget.entry?.office ?? '') ||
      _category != (widget.entry?.category ?? KnowledgeCategory.general) ||
      _validUntil != widget.entry?.validUntil;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final publishing =
        _status == KnowledgeEntryStatus.published &&
        _startStatus != KnowledgeEntryStatus.published;
    if (publishing &&
        !await _confirm(
          'Publish this entry?',
          'OASSIS will start using it in answers right away. '
              'Check the facts first.',
          'Publish',
        )) {
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop<EntryDraft>((
      title: _title.text.trim(),
      content: _content.text.trim(),
      status: _status,
      category: _category,
      office: _office.text.trim().isEmpty ? null : _office.text.trim(),
      validUntil: _validUntil,
    ));
  }

  Future<void> _pickValidUntil() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _validUntil ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
      helpText: 'Last day OASSIS can use this',
    );
    if (picked != null) setState(() => _validUntil = picked);
  }

  static String _formatDate(DateTime d) => '${d.month}/${d.day}/${d.year}';

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _leave() async {
    if (_changed &&
        !await _confirm(
          'Discard changes?',
          'Your changes to this entry will be lost.',
          'Discard',
        )) {
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.entry == null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close),
            onPressed: _leave,
          ),
          title: Text(isNew ? 'New entry' : 'Edit entry'),
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              _label('Question or topic'),
              TextFormField(
                controller: _title,
                autofocus: isNew && _startTitle.isEmpty,
                maxLength: 200,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  hintText: 'e.g. Where is the Registrar?',
                  helperText: 'Write it the way students would ask it.',
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Enter a title.' : null,
              ),
              const SizedBox(height: 12),
              _label('Official answer'),
              TextFormField(
                controller: _content,
                minLines: 8,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText:
                      'The exact facts OASSIS can share: where, when, who, '
                      'what to bring, and the steps.',
                  alignLabelWithHint: true,
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Enter the entry content.'
                    : null,
              ),
              const SizedBox(height: 10),
              const _ExampleTip(),
              const SizedBox(height: 22),
              _label('Category'),
              DropdownButtonFormField<KnowledgeCategory>(
                initialValue: _category,
                items: [
                  for (final c in KnowledgeCategory.values)
                    DropdownMenuItem(value: c, child: Text(c.label)),
                ],
                onChanged: (c) {
                  if (c != null) setState(() => _category = c);
                },
              ),
              const SizedBox(height: 16),
              _label('Office or location (optional)'),
              TextFormField(
                controller: _office,
                maxLength: 120,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  hintText: 'e.g. Registrar, ground floor',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 4),
              _label('Valid until (optional)'),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickValidUntil,
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                        _validUntil == null
                            ? 'No end date'
                            : _formatDate(_validUntil!),
                      ),
                    ),
                  ),
                  if (_validUntil != null)
                    IconButton(
                      tooltip: 'Remove end date',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _validUntil = null),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Set this for info that changes, like a schedule or a deadline. '
                'OASSIS stops using the entry after this day.',
                style: TextStyle(color: AppColors.inkMuted, fontSize: 13),
              ),
              const SizedBox(height: 22),
              _label('Status'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in KnowledgeEntryStatus.values)
                    ChoiceChip(
                      label: Text(_statusName(s)),
                      selected: _status == s,
                      onSelected: (_) => setState(() => _status = s),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _statusHelp[_status]!,
                style: const TextStyle(color: AppColors.inkMuted, fontSize: 13),
              ),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: ElevatedButton(onPressed: _save, child: const Text('Save')),
          ),
        ),
      ),
    );
  }

  static String _statusName(KnowledgeEntryStatus s) => switch (s) {
    KnowledgeEntryStatus.draft => 'Draft',
    KnowledgeEntryStatus.pendingApproval => 'Pending approval',
    KnowledgeEntryStatus.published => 'Published',
  };

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
    ),
  );
}

class _ExampleTip extends StatelessWidget {
  const _ExampleTip();

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.sandSoft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: const ExpansionTile(
      shape: Border(),
      collapsedShape: Border(),
      leading: Icon(Icons.lightbulb_outline, color: AppColors.earth),
      title: Text(
        'How to write a good entry',
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 14),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'One topic per entry. Use exact rooms, office hours, fees and '
          'requirements. Number the steps. Leave out anything you are not '
          'sure about; OASSIS repeats what you write here.',
          style: TextStyle(fontSize: 13, height: 1.4),
        ),
        SizedBox(height: 8),
        Text(
          'Format sample (not real campus info):\n'
          'Question: Where is the [office]?\n'
          'Answer: The [office] is on the [floor], [wing]. Open [days], '
          '[hours]. Bring [requirements].',
          style: TextStyle(fontSize: 12, color: AppColors.inkMuted),
        ),
      ],
    ),
  );
}
