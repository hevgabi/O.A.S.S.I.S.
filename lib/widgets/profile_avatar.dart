import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Round Student photo, or a person icon when there is none.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.photo, required this.size});

  final Uint8List? photo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      Icons.person_rounded,
      size: size * 0.6,
      color: AppColors.waterDeep,
    );
    final bytes = photo;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        color: AppColors.waterTint,
        shape: BoxShape.circle,
      ),
      child: bytes == null
          ? icon
          : Image.memory(
              bytes,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => icon,
            ),
    );
  }
}
