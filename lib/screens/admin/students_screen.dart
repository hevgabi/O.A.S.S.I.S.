import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/admin_service.dart';
import '../../theme/app_colors.dart';

/// Admin view for giving Students access: enter a student ID and school email, or
/// import a list, get one-time activation codes, and see who has activated.
class StudentsScreen extends StatefulWidget {
  const StudentsScreen({super.key, this.refresh = 0});

  /// The list reloads when this changes.
  final int refresh;

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  final _studentId = TextEditingController();
  final _email = TextEditingController();
  final _search = TextEditingController();
  late Future<List<StudentAccount>> _studentsFuture;
  bool _issuing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(StudentsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refresh != oldWidget.refresh) {
      _load();
    }
  }

  @override
  void dispose() {
    _studentId.dispose();
    _email.dispose();
    _search.dispose();
    super.dispose();
  }

  void _load() {
    _studentsFuture = AdminService.instance.getStudents(search: _search.text);
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.month}/${local.day}/${local.year}';
  }

  Future<void> _resetPassword(String email) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Make a reset code?'),
        content: Text(
          'Anyone with this code can set a new password for $email. Give it '
          'only to that student, after checking who they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Make code'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _issue(email, reset: true);
  }

  Future<void> _issue(String email, {bool reset = false}) => _run(() async {
    final code = await AdminService.instance.issueActivationCode(
      email,
      reset: reset,
    );
    if (!mounted) return;
    _finish();
    await _showCode(code, reset);
  });

  Future<void> _add() async {
    if (_studentId.text.trim().isEmpty || _email.text.trim().isEmpty) {
      setState(() => _error = 'Enter the student ID and email.');
      return;
    }
    await _run(() async {
      final results = await AdminService.instance.importStudents([
        (studentId: _studentId.text, email: _email.text),
      ]);
      if (!mounted) return;
      final student = results.single;
      if (student.status == 'error' || student.status == 'active') {
        setState(() {
          _issuing = false;
          _error = student.status == 'active'
              ? 'This student already has an active account.'
              : '${student.note}.';
        });
        return;
      }
      _studentId.clear();
      _email.clear();
      _finish();
      final code = student.code;
      if (code == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Student ID saved.')));
        return;
      }
      await _showCode((
        email: student.email,
        code: code,
        expiresAt: student.expiresAt!,
      ), false);
    });
  }

  void _finish() => setState(() {
    _issuing = false;
    _load();
  });

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _issuing = true;
      _error = null;
    });
    try {
      await action();
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() {
        _issuing = false;
        _error = error.code == '22023'
            ? _capitalize(error.message.replaceFirst('invalid_input: ', ''))
            : 'Could not create a code. Please try again.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _issuing = false;
        _error = 'Could not create a code. Check your connection.';
      });
    }
  }

  static String _capitalize(String text) =>
      text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}.';

  Future<void> _showCode(ActivationCode code, bool reset) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      title: Text(reset ? 'Reset code' : 'Activation code'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('For ${code.email}'),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              color: AppColors.waterTint,
              borderRadius: BorderRadius.circular(18),
            ),
            child: SelectableText(
              code.code,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                letterSpacing: 3,
                color: AppColors.waterDeep,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Give this code to the student. They open '
            '"${reset ? 'Forgot password' : 'Activate account'}" on the sign-in '
            'page, enter it with their email, and choose their own password. '
            'It works once and expires on ${_formatDate(code.expiresAt)}.',
            style: const TextStyle(fontSize: 14, height: 1.4),
          ),
          const SizedBox(height: 8),
          const Text(
            'This code is shown only once. If it gets lost, make a new one.',
            style: TextStyle(color: AppColors.inkMuted, fontSize: 13),
          ),
        ],
      ),
      actions: [
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: code.code));
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('Code copied.')));
          },
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('Copy'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Done'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        _issueCard(),
        const SizedBox(height: 22),
        const Text(
          'Student accounts',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          autocorrect: false,
          onSubmitted: (_) => setState(_load),
          decoration: InputDecoration(
            hintText: 'Search email or student ID',
            suffixIcon: IconButton(
              tooltip: 'Search',
              onPressed: () => setState(_load),
              icon: const Icon(Icons.search),
            ),
          ),
        ),
        const SizedBox(height: 10),
        FutureBuilder<List<StudentAccount>>(
          future: _studentsFuture,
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
                'Could not load students.',
                action: TextButton(
                  onPressed: () => setState(_load),
                  child: const Text('Retry'),
                ),
              );
            }
            final students = snapshot.data ?? const <StudentAccount>[];
            if (students.isEmpty) {
              return _state(
                _search.text.trim().isEmpty
                    ? 'No students yet.'
                    : 'No student matches this search.',
              );
            }
            return Column(
              children: [
                ...students.map(_studentCard),
                if (students.length == AdminService.studentListLimit)
                  _state(
                    'Only the first ${students.length} are shown. Search to '
                    'find others.',
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _issueCard() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Give a student access',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        const SizedBox(height: 6),
        const Text(
          'Enter the student\'s ID and email to get a one-time activation code.',
          style: TextStyle(color: AppColors.inkMuted, fontSize: 13),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _studentId,
          autocorrect: false,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Student ID'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          textInputAction: TextInputAction.done,
          onSubmitted: _issuing ? null : (_) => _add(),
          decoration: InputDecoration(
            labelText: 'School email',
            errorText: _error,
            errorMaxLines: 3,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _issuing ? null : _add,
            icon: _issuing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.key_outlined),
            label: const Text('Generate code'),
          ),
        ),
      ],
    ),
  );

  Widget _studentCard(StudentAccount student) {
    final (label, color) = switch (student.status) {
      'active' => ('Active', AppColors.water),
      'disabled' => ('Disabled', AppColors.error),
      _ => ('Not activated', AppColors.earth),
    };
    final codeExpires = student.codeExpiresAt;
    final detail = switch (student.status) {
      'active' when student.activatedAt != null =>
        'Activated ${_formatDate(student.activatedAt!)}',
      'provisioned' when codeExpires == null => 'No code yet',
      'provisioned' when codeExpires!.isBefore(DateTime.now()) =>
        'Code expired',
      'provisioned' => 'Code expires ${_formatDate(codeExpires!)}',
      _ => null,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: AppColors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(15, 12, 8, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    student.email,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  if (student.studentId case final id?)
                    Text(
                      id,
                      style: const TextStyle(
                        color: AppColors.inkMuted,
                        fontSize: 13,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    detail == null ? label : '$label · $detail',
                    style: TextStyle(color: color, fontSize: 13),
                  ),
                ],
              ),
            ),
            if (student.status == 'provisioned')
              TextButton(
                onPressed: _issuing ? null : () => _issue(student.email),
                child: Text(codeExpires == null ? 'Make code' : 'New code'),
              ),
            if (student.status == 'active')
              TextButton(
                onPressed: _issuing
                    ? null
                    : () => _resetPassword(student.email),
                child: const Text('Reset password'),
              ),
          ],
        ),
      ),
    );
  }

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
