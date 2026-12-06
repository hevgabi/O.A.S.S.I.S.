import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app_routes.dart';
import '../../services/admin_service.dart';
import '../../services/auth_service.dart';
import '../../theme/app_colors.dart';
import 'interaction_logs_screen.dart';
import 'knowledge_base_screen.dart';
import 'unanswered_inquiries_screen.dart';

/// Admin view for giving Students access: enter a school email, get a one-time
/// activation code, and see who has activated.
class StudentsScreen extends StatefulWidget {
  const StudentsScreen({super.key});

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  final _email = TextEditingController();
  late Future<List<StudentAccount>> _studentsFuture;
  bool _issuing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _load() {
    _studentsFuture = AdminService.instance.getStudents();
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.month}/${local.day}/${local.year}';
  }

  Future<void> _issue(String email) async {
    if (email.trim().isEmpty) {
      setState(() => _error = 'Enter the student email.');
      return;
    }
    setState(() {
      _issuing = true;
      _error = null;
    });
    try {
      final code = await AdminService.instance.issueActivationCode(email);
      if (!mounted) return;
      _email.clear();
      setState(() {
        _issuing = false;
        _load();
      });
      await _showCode(code);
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

  Future<void> _showCode(ActivationCode code) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Activation code'),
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
              borderRadius: BorderRadius.circular(12),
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
            'Give this code to the student. They enter it on "Activate '
            'account" with their email and choose their own password. '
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

  void _navigateTo(int index) {
    final page = switch (index) {
      0 => const KnowledgeBaseScreen(),
      1 => const UnansweredInquiriesScreen(),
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
        title: const Text('Students'),
        titleTextStyle: const TextStyle(
          color: AppColors.ink,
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
            style: TextButton.styleFrom(foregroundColor: AppColors.ink),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        children: [
          _issueCard(),
          const SizedBox(height: 22),
          const Text(
            'Student accounts',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<StudentAccount>>(
            future: _studentsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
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
              if (students.isEmpty) return _state('No students yet.');
              return Column(children: students.map(_studentCard).toList());
            },
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 3,
        onDestinationSelected: _navigateTo,
        destinations: adminDestinations,
      ),
    );
  }

  Widget _issueCard() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.white,
      border: Border.all(color: AppColors.line),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Give a student access',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        const SizedBox(height: 6),
        const Text(
          'Enter the student\'s email to get a one-time activation code.',
          style: TextStyle(color: AppColors.inkMuted, fontSize: 13),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          textInputAction: TextInputAction.done,
          onSubmitted: _issuing ? null : _issue,
          decoration: InputDecoration(
            hintText: 'student@email.com',
            errorText: _error,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _issuing ? null : () => _issue(_email.text),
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
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: AppColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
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

/// Bottom navigation shared by the admin screens.
const adminDestinations = [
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
  NavigationDestination(
    icon: Icon(Icons.badge_outlined),
    selectedIcon: Icon(Icons.badge),
    label: 'Students',
  ),
];
