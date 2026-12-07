import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/admin_service.dart';
import '../../services/student_list.dart';
import '../../theme/app_colors.dart';

/// Adds many Students from a CSV file: choose the file, check what will happen,
/// create the codes, then download them once.
class StudentImportScreen extends StatefulWidget {
  const StudentImportScreen({super.key});

  @override
  State<StudentImportScreen> createState() => _StudentImportScreenState();
}

class _StudentImportScreenState extends State<StudentImportScreen> {
  static const _batch = 50;

  final _service = AdminService.instance;
  String _fileName = '';
  List<StudentCheck> _checks = const [];
  final List<StudentCheck> _done = [];
  List<StudentCheck> _waiting = const [];
  bool _replaceCodes = false;
  bool _busy = false;
  bool _started = false;
  bool _downloaded = false;
  String? _error;

  List<StudentCheck> _with(Set<String> statuses) => [
    for (final check in _checks)
      if (statuses.contains(check.status)) check,
  ];

  List<StudentCheck> get _codes => [
    for (final student in _done)
      if (student.code != null) student,
  ];

  bool get _canLeave => !_busy && (_codes.isEmpty || _downloaded);

  Future<void> _chooseFile() async {
    setState(() => _error = null);
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
      );
      if (picked.isEmpty || !mounted) return;
      setState(() => _busy = true);
      final bytes = await picked.first.xFile.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        throw const FormatException('The file is over 5 MB.');
      }
      final checks = await _service.checkStudents(readStudentList(bytes));
      if (!mounted) return;
      setState(() {
        _fileName = picked.first.name;
        _checks = checks;
        _replaceCodes = false;
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not check the file. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    setState(() {
      if (!_started) {
        _waiting = _with({
          'new',
          'no_code',
          'update',
          if (_replaceCodes) 'has_code',
        });
      }
      _started = true;
      _busy = true;
      _error = null;
    });
    try {
      while (_waiting.isNotEmpty) {
        final batch = _waiting.take(_batch);
        final results = await _service.importStudents([
          for (final s in batch) (studentId: s.studentId, email: s.email),
        ]);
        if (!mounted) return;
        setState(() {
          _done.addAll(results);
          _waiting = _waiting.sublist(min(_batch, _waiting.length));
          _downloaded = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              '${_waiting.length} students are not done yet. Check your '
              'connection, then continue.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download() async {
    try {
      final today = DateTime.now().toIso8601String().substring(0, 10);
      final saved = await FilePicker.saveFile(
        fileName: 'oassis-activation-codes-$today.csv',
        bytes: writeCodeList(_codes),
        mimeType: 'text/csv',
      );
      // A browser download never returns a location.
      if ((saved != null || kIsWeb) && mounted) {
        setState(() => _downloaded = true);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save the file. Try again.');
      }
    }
  }

  Future<void> _confirmLeave() async {
    if (_busy) return;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave without the codes?'),
        content: const Text(
          'The codes are shown only here. If you leave, you need to make new '
          'ones.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Leave'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Stay'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _canLeave,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _confirmLeave();
    },
    child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Import students')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          children: [
            if (_started)
              ..._progress()
            else if (_checks.isEmpty)
              ..._instructions()
            else
              ..._preview(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: const TextStyle(color: AppColors.error),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  List<Widget> _instructions() => [
    const Text(
      'Choose a CSV file with the columns "Student ID" and "Email". OASSIS '
      'ignores the other columns. You can check the list before anything is '
      'saved.',
      style: TextStyle(height: 1.4),
    ),
    const SizedBox(height: 10),
    const Text(
      'From Excel: set the Student ID column to Text so it keeps the zeros at '
      'the start, then save as CSV.',
      style: TextStyle(color: AppColors.inkMuted, fontSize: 13, height: 1.4),
    ),
    const SizedBox(height: 18),
    ElevatedButton.icon(
      onPressed: _busy ? null : _chooseFile,
      icon: const Icon(Icons.upload_file_outlined),
      label: Text(_busy ? 'Checking...' : 'Choose CSV file'),
    ),
  ];

  List<Widget> _preview() {
    final codes = _with({'new', 'no_code'});
    final updates = _with({'update'});
    final haveCode = _with({'has_code'});
    final problems = _with({'error'});
    final codeCount = codes.length + (_replaceCodes ? haveCode.length : 0);
    return [
      Text(
        _fileName,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
      ),
      const SizedBox(height: 10),
      _count(codes.length, 'will get an activation code'),
      _count(updates.length, 'will only have the student ID saved'),
      _count(haveCode.length, 'already have a code that works'),
      _count(_with({'active'}).length, 'already active, no change'),
      _count(_with({'duplicate'}).length, 'repeated rows, skipped'),
      _count(problems.length, 'with a problem, skipped', isProblem: true),
      if (haveCode.isNotEmpty)
        CheckboxListTile(
          value: _replaceCodes,
          onChanged: _busy
              ? null
              : (value) => setState(() => _replaceCodes = value!),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text('Make new codes for those ${haveCode.length} too'),
          subtitle: const Text('Their old codes will stop working.'),
        ),
      const SizedBox(height: 14),
      ElevatedButton(
        onPressed: _busy || codeCount + updates.length == 0 ? null : _import,
        child: Text(
          codeCount == 0 && updates.isNotEmpty
              ? 'Save ${updates.length} student IDs'
              : 'Create $codeCount codes',
        ),
      ),
      TextButton(
        onPressed: _busy ? null : _chooseFile,
        child: Text(_busy ? 'Checking...' : 'Choose another file'),
      ),
      ..._rows('Problems', problems),
      ..._rows('ID changes', [
        for (final check in _checks)
          if (check.status != 'error' && check.note != null) check,
      ]),
      ..._rows('Check that these look right', codes, limit: 5),
    ];
  }

  Widget _count(int count, String label, {bool isProblem = false}) => count == 0
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            '$count $label',
            style: TextStyle(
              color: isProblem ? AppColors.error : AppColors.ink,
            ),
          ),
        );

  List<Widget> _rows(String title, List<StudentCheck> rows, {int limit = 100}) {
    if (rows.isEmpty) return const [];
    return [
      const SizedBox(height: 16),
      Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      for (final row in rows.take(limit))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Text(
            [
              '${row.studentId.isEmpty ? '(no ID)' : row.studentId} · '
                  '${row.email.isEmpty ? '(no email)' : row.email}',
              ?row.note,
            ].join('\n'),
            style: const TextStyle(fontSize: 14, height: 1.4),
          ),
        ),
      if (rows.length > limit)
        Text(
          'and ${rows.length - limit} more',
          style: const TextStyle(color: AppColors.inkMuted, fontSize: 13),
        ),
    ];
  }

  List<Widget> _progress() {
    final total = _done.length + _waiting.length;
    final codes = _codes.length;
    final skipped = [
      for (final student in _done)
        if (student.status == 'error') student,
    ];
    return [
      Text(
        _waiting.isEmpty ? 'Done' : '${_done.length} of $total students',
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
      ),
      const SizedBox(height: 10),
      if (_busy) ...[
        LinearProgressIndicator(
          value: total == 0 ? null : _done.length / total,
        ),
        const SizedBox(height: 10),
        const Text('Keep this page open.'),
      ] else ...[
        if (_waiting.isNotEmpty)
          ElevatedButton(onPressed: _import, child: const Text('Continue')),
        if (codes > 0) ...[
          const SizedBox(height: 6),
          const Text(
            'Download the codes now. They are shown only once, work once, and '
            'expire in 7 days. Anyone with a code can activate that account, so '
            'give each student only their own, and delete the file afterward.',
            style: TextStyle(height: 1.4),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: _download,
            icon: const Icon(Icons.download_outlined),
            label: Text(
              _downloaded ? 'Download again' : 'Download $codes codes',
            ),
          ),
        ] else if (_waiting.isEmpty)
          const Text('Student IDs saved.'),
        if (_waiting.isEmpty && _canLeave)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Back to students'),
          ),
      ],
      ..._rows('Problems', skipped),
    ];
  }
}
