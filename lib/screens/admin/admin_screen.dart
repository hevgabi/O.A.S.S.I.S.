import 'package:flutter/material.dart';

import 'admin_menu.dart';
import 'interaction_logs_screen.dart';
import 'knowledge_base_screen.dart';
import 'students_screen.dart';
import 'unanswered_inquiries_screen.dart';

/// The Admin tabs. A tab stays open after its first visit, so switching back is
/// instant; its list is then refreshed in place.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  static const _titles = [
    'Knowledge Base',
    'Unanswered Inquiries',
    'Interaction Logs',
    'Students',
  ];

  late int _tab = widget.initialTab;

  // 0 means never opened. A tab reloads when its number goes up.
  late final List<int> _visits = [
    for (var i = 0; i < _titles.length; i++) i == _tab ? 1 : 0,
  ];

  void _show(int tab) {
    FocusScope.of(context).unfocus();
    setState(() {
      _tab = tab;
      _visits[tab]++;
    });
  }

  Widget _page(int tab) => switch (tab) {
    0 => KnowledgeBaseScreen(refresh: _visits[tab]),
    1 => UnansweredInquiriesScreen(refresh: _visits[tab]),
    2 => InteractionLogsScreen(refresh: _visits[tab]),
    _ => StudentsScreen(refresh: _visits[tab]),
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_titles[_tab])),
    drawer: AdminMenu(
      onReturn: () {
        if (mounted) _show(_tab);
      },
    ),
    body: IndexedStack(
      index: _tab,
      children: [
        for (var i = 0; i < _titles.length; i++)
          _visits[i] == 0 ? const SizedBox.shrink() : _page(i),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (tab) {
        if (tab != _tab) _show(tab);
      },
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.menu_book_outlined),
          selectedIcon: Icon(Icons.menu_book),
          label: 'Knowledge',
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
      ],
    ),
  );
}
