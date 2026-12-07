import 'package:flutter/material.dart';

import '../../widgets/app_menu.dart';
import 'documents_screen.dart';
import 'student_import_screen.dart';

/// Flyout menu shared by the admin screens. [onReturn] runs after the Admin
/// comes back from a page opened here, so the screen can reload its list.
class AdminMenu extends StatelessWidget {
  const AdminMenu({super.key, required this.onReturn});

  final VoidCallback onReturn;

  Future<void> _open(BuildContext context, Widget page) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    onReturn();
  }

  @override
  Widget build(BuildContext context) => AppMenu(
    title: 'Admin',
    items: [
      (
        icon: Icons.upload_file_outlined,
        label: 'Official files',
        onTap: () => _open(context, const DocumentsScreen()),
      ),
      (
        icon: Icons.group_add_outlined,
        label: 'Import students (CSV)',
        onTap: () => _open(context, const StudentImportScreen()),
      ),
    ],
  );
}
