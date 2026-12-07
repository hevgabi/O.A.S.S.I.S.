import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../app_routes.dart';
import '../services/auth_service.dart';
import '../theme/app_colors.dart';
import 'profile_avatar.dart';

typedef AppMenuItem = ({IconData icon, String label, VoidCallback onTap});

/// Flyout menu for signed-in users: who is signed in, [items], and Log out.
/// Use it as a Scaffold drawer so it stays hidden until opened.
class AppMenu extends StatelessWidget {
  const AppMenu({
    super.key,
    required this.title,
    required this.items,
    this.photo,
  });

  final String title;
  final List<AppMenuItem> items;
  final Uint8List? photo;

  void _logOut(BuildContext context) {
    AuthService.instance.signOut();
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(AppRoutes.entry, (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    const detailStyle = TextStyle(color: AppColors.inkMuted, fontSize: 14);
    return Drawer(
      backgroundColor: AppColors.white,
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ProfileAvatar(photo: photo, size: 64),
                        const SizedBox(height: 12),
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(user?.email ?? '', style: detailStyle),
                        if (user?.studentId case final id?)
                          Text('Student ID $id', style: detailStyle),
                      ],
                    ),
                  ),
                  const Divider(),
                  const SizedBox(height: 8),
                  for (final item in items)
                    ListTile(
                      leading: Icon(item.icon),
                      title: Text(item.label),
                      onTap: () {
                        Scaffold.of(context).closeDrawer();
                        item.onTap();
                      },
                    ),
                ],
              ),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout_outlined),
              title: const Text('Log out'),
              onTap: () => _logOut(context),
            ),
          ],
        ),
      ),
    );
  }
}
