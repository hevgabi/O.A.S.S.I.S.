import 'package:flutter/material.dart';

import '../screens/campus_map_screen.dart';

/// Opens the campus map. Visitor chat and Student chat both use this.
void openCampusMap(BuildContext context) {
  Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const CampusMapScreen()));
}

/// Labeled "Campus map" button for the chats.
class CampusMapButton extends StatelessWidget {
  const CampusMapButton({super.key});

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: () => openCampusMap(context),
    icon: const Icon(Icons.map_outlined),
    label: const Text('Campus map'),
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(48, 44),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    ),
  );
}
