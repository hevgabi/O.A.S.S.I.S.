import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';

enum AdminAnnouncementStatus { scheduled, active, ended }

/// UI-level announcement data. Naval's backend field names are intentionally
/// kept outside this screen until the shared service contract is confirmed.
class AdminAnnouncement {
  const AdminAnnouncement({
    required this.title,
    required this.message,
    required this.startsAt,
    required this.endsAt,
  });

  final String title;
  final String message;
  final DateTime startsAt;
  final DateTime endsAt;

  AdminAnnouncement copyWith({DateTime? endsAt}) => AdminAnnouncement(
    title: title,
    message: message,
    startsAt: startsAt,
    endsAt: endsAt ?? this.endsAt,
  );

  AdminAnnouncementStatus statusAt(DateTime now) {
    if (now.isBefore(startsAt)) return AdminAnnouncementStatus.scheduled;
    if (now.isBefore(endsAt)) return AdminAnnouncementStatus.active;
    return AdminAnnouncementStatus.ended;
  }
}

typedef LoadAdminAnnouncements = Future<List<AdminAnnouncement>> Function();
typedef SaveAdminAnnouncement =
    Future<void> Function(
      AdminAnnouncement? existing,
      AdminAnnouncement updated,
    );
typedef EndAdminAnnouncement =
    Future<void> Function(AdminAnnouncement announcement, DateTime endedAt);

/// Admin announcement UI. Until Naval's API is ready, the default version is
/// an in-memory preview and clearly says that changes are temporary.
class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({
    super.key,
    this.loadAnnouncements,
    this.saveAnnouncement,
    this.endAnnouncement,
  });

  final LoadAdminAnnouncements? loadAnnouncements;
  final SaveAdminAnnouncement? saveAnnouncement;
  final EndAdminAnnouncement? endAnnouncement;

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  final List<AdminAnnouncement> _previewItems = [];
  late Future<List<AdminAnnouncement>> _announcements;

  bool get _isPreview =>
      widget.loadAnnouncements == null ||
      widget.saveAnnouncement == null ||
      widget.endAnnouncement == null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _announcements =
        widget.loadAnnouncements?.call() ??
        Future<List<AdminAnnouncement>>.value(List.of(_previewItems));
  }

  Future<void> _save(
    AdminAnnouncement? existing,
    AdminAnnouncement updated,
  ) async {
    await widget.saveAnnouncement?.call(existing, updated);
    if (widget.loadAnnouncements == null) {
      setState(() {
        if (existing == null) {
          _previewItems.add(updated);
        } else {
          final index = _previewItems.indexOf(existing);
          if (index >= 0) _previewItems[index] = updated;
        }
        _load();
      });
    } else {
      setState(_load);
    }
  }

  Future<void> _end(AdminAnnouncement item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('End this announcement now?'),
        content: Text(
          '“${item.title}” will stop appearing to Students and Visitors.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('End now'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final now = DateTime.now();
    try {
      await widget.endAnnouncement?.call(item, now);
      if (widget.loadAnnouncements == null) {
        setState(() {
          final index = _previewItems.indexOf(item);
          if (index >= 0) _previewItems[index] = item.copyWith(endsAt: now);
          _load();
        });
      } else {
        setState(_load);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not end the announcement. Try again.'),
        ),
      );
    }
  }

  Future<void> _openEditor({AdminAnnouncement? announcement}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _AnnouncementEditorScreen(
          announcement: announcement,
          onSave: (updated) => _save(announcement, updated),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Announcements')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _openEditor(),
      icon: const Icon(Icons.add),
      label: const Text('Add announcement'),
    ),
    body: FutureBuilder<List<AdminAnnouncement>>(
      future: _announcements,
      builder: (context, snapshot) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
        children: [
          const Text(
            'Share timely campus information with Students and Visitors.',
            style: TextStyle(color: AppColors.inkMuted),
          ),
          if (_isPreview) ...[
            const SizedBox(height: 12),
            const _PreviewNotice(),
          ],
          const SizedBox(height: 16),
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (snapshot.hasError)
            _AnnouncementsState(
              message: 'Could not load announcements.',
              action: TextButton.icon(
                onPressed: () => setState(_load),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            )
          else if ((snapshot.data ?? const []).isEmpty)
            const _AnnouncementsState(message: 'No announcements yet.')
          else
            ...snapshot.data!.map(_announcementCard),
        ],
      ),
    ),
  );

  Widget _announcementCard(AdminAnnouncement item) {
    final status = item.statusAt(DateTime.now());
    final (label, tint) = switch (status) {
      AdminAnnouncementStatus.scheduled => ('Scheduled', AppColors.sandSoft),
      AdminAnnouncementStatus.active => ('Active', AppColors.waterTint),
      AdminAnnouncementStatus.ended => ('Ended', AppColors.neutralTint),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: AppColors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    item.title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Chip(
                  label: Text(label),
                  backgroundColor: tint,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            Text(
              item.message,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.inkMuted),
            ),
            const SizedBox(height: 10),
            Text(
              '${_formatDateTime(item.startsAt)}  →  ${_formatDateTime(item.endsAt)}',
              style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
            ),
            const Divider(height: 20),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () => _openEditor(announcement: item),
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: const Text('Edit'),
                ),
                if (status != AdminAnnouncementStatus.ended)
                  TextButton.icon(
                    onPressed: () => _end(item),
                    icon: const Icon(Icons.stop_circle_outlined, size: 17),
                    label: const Text('End now'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AnnouncementEditorScreen extends StatefulWidget {
  const _AnnouncementEditorScreen({required this.onSave, this.announcement});

  final AdminAnnouncement? announcement;
  final Future<void> Function(AdminAnnouncement updated) onSave;

  @override
  State<_AnnouncementEditorScreen> createState() =>
      _AnnouncementEditorScreenState();
}

class _AnnouncementEditorScreenState extends State<_AnnouncementEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _message;
  late DateTime _startsAt;
  late DateTime _endsAt;
  bool _saving = false;
  String? _periodError;

  @override
  void initState() {
    super.initState();
    final item = widget.announcement;
    final now = DateTime.now();
    _title = TextEditingController(text: item?.title ?? '');
    _message = TextEditingController(text: item?.message ?? '');
    _startsAt = item?.startsAt ?? now;
    _endsAt = item?.endsAt ?? now.add(const Duration(days: 1));
  }

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<DateTime?> _pickDateTime(DateTime initial) async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateUtils.dateOnly(initial),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_endsAt.isAfter(_startsAt)) {
      setState(() => _periodError = 'The end must be later than the start.');
      return;
    }
    setState(() {
      _periodError = null;
      _saving = true;
    });

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          widget.announcement == null ? 'Post announcement?' : 'Save changes?',
        ),
        content: const Text(
          'All Students and Visitors can see this announcement while it is active.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(widget.announcement == null ? 'Post' : 'Save changes'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true) {
      setState(() => _saving = false);
      return;
    }

    final updated = AdminAnnouncement(
      title: _title.text.trim(),
      message: _message.text.trim(),
      startsAt: _startsAt,
      endsAt: _endsAt,
    );
    try {
      await widget.onSave(updated);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not save. Your text is still here; please try again.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.announcement == null ? 'New announcement' : 'Edit announcement',
      ),
      leading: IconButton(
        tooltip: 'Close',
        onPressed: _saving ? null : () => Navigator.of(context).pop(),
        icon: const Icon(Icons.close),
      ),
    ),
    body: Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          TextFormField(
            controller: _title,
            enabled: !_saving,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Title',
              hintText: 'Short announcement title',
            ),
            validator: (value) =>
                value == null || value.trim().isEmpty ? 'Enter a title.' : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _message,
            enabled: !_saving,
            minLines: 4,
            maxLines: 8,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Message',
              hintText: 'Write the information students and visitors need.',
              alignLabelWithHint: true,
            ),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Enter a message.'
                : null,
          ),
          const SizedBox(height: 20),
          const Text(
            'Schedule',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          _DateTimeRow(
            label: 'Starts',
            value: _formatDateTime(_startsAt),
            onTap: _saving
                ? null
                : () async {
                    final picked = await _pickDateTime(_startsAt);
                    if (picked != null && mounted) {
                      setState(() {
                        _startsAt = picked;
                        _periodError = null;
                      });
                    }
                  },
          ),
          _DateTimeRow(
            label: 'Ends',
            value: _formatDateTime(_endsAt),
            onTap: _saving
                ? null
                : () async {
                    final picked = await _pickDateTime(_endsAt);
                    if (picked != null && mounted) {
                      setState(() {
                        _endsAt = picked;
                        _periodError = null;
                      });
                    }
                  },
          ),
          if (_periodError != null) ...[
            const SizedBox(height: 4),
            Text(
              _periodError!,
              style: const TextStyle(color: AppColors.error, fontSize: 12),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _saving ? null : _submit,
            icon: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.campaign_outlined),
            label: Text(
              widget.announcement == null
                  ? 'Post announcement'
                  : 'Save changes',
            ),
          ),
        ],
      ),
    ),
  );
}

class _DateTimeRow extends StatelessWidget {
  const _DateTimeRow({required this.label, required this.value, this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(value),
    trailing: const Icon(Icons.edit_calendar_outlined),
    onTap: onTap,
  );
}

class _PreviewNotice extends StatelessWidget {
  const _PreviewNotice();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.neutralTint,
      borderRadius: BorderRadius.circular(14),
    ),
    child: const Row(
      children: [
        Icon(Icons.info_outline, size: 18, color: AppColors.earthDeep),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            'Admin UI preview. Without Naval’s backend contract, changes stay temporary on this screen.',
            style: TextStyle(color: AppColors.inkMuted, fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

class _AnnouncementsState extends StatelessWidget {
  const _AnnouncementsState({required this.message, this.action});

  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36),
    child: Column(
      children: [
        Text(message, textAlign: TextAlign.center),
        if (action != null) ...[const SizedBox(height: 8), action!],
      ],
    ),
  );
}

String _formatDateTime(DateTime value) {
  final local = value.toLocal();
  final month = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][local.month - 1];
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour < 12 ? 'AM' : 'PM';
  return '$month ${local.day}, ${local.year} · $hour:$minute $period';
}
