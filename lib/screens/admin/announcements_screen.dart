import 'package:flutter/material.dart';

import '../../models/announcement.dart';
import '../../services/admin_service.dart';
import '../../services/announcement_service.dart';
import '../../theme/app_colors.dart';

/// Admin list of announcements: post, edit, end now, and delete.
class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key});

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  final _service = AnnouncementService.instance;
  late Future<List<Announcement>> _announcements = _service.getAll();

  void _reload() {
    if (!mounted) return;
    setState(() {
      _announcements = _service.getAll();
    });
  }

  /// Asks first, then runs [action] and reloads the list.
  Future<void> _confirm({
    required String title,
    required String message,
    required String button,
    required String failure,
    required Future<void> Function() action,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(button),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$failure ${adminErrorHint(error)}')),
      );
    }
    _reload();
  }

  Future<void> _end(Announcement item) => _confirm(
    title: 'End this announcement now?',
    message: '“${item.title}” will stop appearing to Students and Visitors.',
    button: 'End now',
    failure: 'Could not end the announcement.',
    action: () => _service.endNow(item),
  );

  Future<void> _delete(Announcement item) => _confirm(
    title: 'Delete this announcement?',
    message: '“${item.title}” will be removed for good.',
    button: 'Delete',
    failure: 'Could not delete the announcement.',
    action: () => _service.delete(item.id),
  );

  Future<void> _openEditor({Announcement? announcement}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _AnnouncementEditorScreen(announcement: announcement),
      ),
    );
    if (saved == true) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Announcements')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _openEditor(),
      icon: const Icon(Icons.add),
      label: const Text('Add announcement'),
    ),
    body: FutureBuilder<List<Announcement>>(
      future: _announcements,
      builder: (context, snapshot) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
        children: [
          const Text(
            'Share timely campus information with Students and Visitors.',
            style: TextStyle(color: AppColors.inkMuted),
          ),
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
                onPressed: _reload,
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

  Widget _announcementCard(Announcement item) {
    final now = DateTime.now();
    final isActive = item.isActiveAt(now);
    final (label, tint) = isActive
        ? ('Active', AppColors.waterTint)
        : now.isBefore(item.startsAt)
        ? ('Scheduled', AppColors.sandSoft)
        : ('Ended', AppColors.neutralTint);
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
                if (isActive)
                  TextButton.icon(
                    onPressed: () => _end(item),
                    icon: const Icon(Icons.stop_circle_outlined, size: 17),
                    label: const Text('End now'),
                  )
                else
                  TextButton.icon(
                    onPressed: () => _delete(item),
                    icon: const Icon(Icons.delete_outline, size: 17),
                    label: const Text('Delete'),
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
  const _AnnouncementEditorScreen({this.announcement});

  final Announcement? announcement;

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

    try {
      await AnnouncementService.instance.save(
        id: widget.announcement?.id,
        title: _title.text.trim(),
        message: _message.text.trim(),
        startsAt: _startsAt,
        endsAt: _endsAt,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not save. Your text is still here. ${adminErrorHint(error)}',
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
            maxLength: AnnouncementService.maxTitle,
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
            maxLength: AnnouncementService.maxMessage,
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
