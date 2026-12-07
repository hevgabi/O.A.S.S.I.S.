import 'package:flutter/material.dart';

import '../services/profile_service.dart';
import '../theme/app_colors.dart';

/// What OASSIS remembers about the signed-in Student.
class MemoryScreen extends StatefulWidget {
  const MemoryScreen({super.key});

  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  final _service = ProfileService.instance;
  StudentMemory? _memory;
  bool _loadFailed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final memory = await _service.getMemory();
      if (mounted) setState(() => _memory = memory);
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  void _retry() {
    setState(() => _loadFailed = false);
    _load();
  }

  Future<void> _change(Future<void> Function() change, String failed) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await change();
      await _load();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _delete(List<MemoryItem> items) => _change(
    () => _service.deleteMemories([for (final item in items) item.id]),
    'Could not delete it. Try again.',
  );

  Future<void> _deleteAll(List<MemoryItem> items) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete everything?'),
        content: const Text(
          'OASSIS will forget everything on this list. You cannot undo this. '
          'Your nickname, About me and messages stay.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete all'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _delete(items);
  }

  @override
  Widget build(BuildContext context) {
    final memory = _memory;
    return Scaffold(
      appBar: AppBar(title: const Text('What OASSIS remembers')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 488),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              children: [
                if (memory != null)
                  ..._content(memory)
                else if (_loadFailed)
                  TextButton(
                    onPressed: _retry,
                    child: const Text('Could not load this list. Retry'),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(StudentMemory memory) => [
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Remember things about me'),
      subtitle: Text(
        memory.isOn
            ? 'OASSIS uses this list and adds to it.'
            : 'OASSIS does not use this list or add to it.',
      ),
      value: memory.isOn,
      onChanged: _saving
          ? null
          : (on) => _change(
              () => _service.setMemoryOn(on),
              'Could not change this. Try again.',
            ),
    ),
    const SizedBox(height: 12),
    if (memory.items.isEmpty)
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Text(
          'Nothing here yet. When you tell OASSIS something like your program '
          'or how you want it to reply, it shows up here.',
          textAlign: TextAlign.center,
        ),
      ),
    for (final item in memory.items)
      Card(
        margin: const EdgeInsets.only(bottom: 8),
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ListTile(
          contentPadding: const EdgeInsets.only(left: 16, right: 4),
          title: Text(item.content),
          trailing: IconButton(
            tooltip: 'Delete "${item.content}"',
            onPressed: _saving ? null : () => _delete([item]),
            icon: const Icon(Icons.delete_outline),
          ),
        ),
      ),
    if (memory.items.length > 1)
      TextButton(
        onPressed: _saving ? null : () => _deleteAll(memory.items),
        child: const Text('Delete all'),
      ),
    const SizedBox(height: 12),
    const Text(
      'This list is only yours. Other students and admins cannot see it. It is '
      'sent to Google Gemini, the AI behind OASSIS, when you chat. Your program '
      'or year level may appear in a campus answer, and admins can see those '
      'answers.\n\n'
      'OASSIS is told not to keep feelings, health, family, money or contact '
      'details. It keeps up to 20 things. If you delete a message, what came '
      'from it is deleted too.',
      style: TextStyle(color: AppColors.inkMuted, fontSize: 13, height: 1.4),
    ),
  ];
}
