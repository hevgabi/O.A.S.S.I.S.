import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Desert-and-water banner used at the top of the main screens. The dunes sit
/// in the lower part, so [child] (title text, actions) stays on a light area.
class OasisHeader extends StatelessWidget {
  const OasisHeader({super.key, required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: CustomPaint(
      painter: const _DunePainter(),
      child: Align(alignment: Alignment.topCenter, child: child),
    ),
  );
}

class _DunePainter extends CustomPainter {
  const _DunePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.background, AppColors.sandSoft],
        ).createShader(Offset.zero & size),
    );

    canvas.drawCircle(
      Offset(w * 0.82, h * 0.5),
      h * 0.14,
      Paint()..color = AppColors.sand.withValues(alpha: 0.5),
    );

    final farDune = Path()
      ..moveTo(0, h * 0.66)
      ..quadraticBezierTo(w * 0.22, h * 0.46, w * 0.5, h * 0.66)
      ..quadraticBezierTo(w * 0.78, h * 0.84, w, h * 0.6)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(farDune, Paint()..color = AppColors.sand);

    final nearDune = Path()
      ..moveTo(0, h * 0.82)
      ..quadraticBezierTo(w * 0.3, h * 0.62, w * 0.62, h * 0.84)
      ..quadraticBezierTo(w * 0.85, h * 0.97, w, h * 0.8)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      nearDune,
      Paint()..color = AppColors.earth.withValues(alpha: 0.88),
    );

    final water = Path()
      ..moveTo(0, h * 0.92)
      ..quadraticBezierTo(w * 0.25, h * 0.84, w * 0.5, h * 0.92)
      ..quadraticBezierTo(w * 0.75, h * 1.0, w, h * 0.9)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(water, Paint()..color = AppColors.water);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Small round OASSIS avatar used beside OASSIS replies.
class OasisAvatar extends StatelessWidget {
  const OasisAvatar({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      color: AppColors.waterTint,
      shape: BoxShape.circle,
    ),
    child: Icon(
      Icons.water_drop_rounded,
      color: AppColors.water,
      size: size * 0.56,
    ),
  );
}
