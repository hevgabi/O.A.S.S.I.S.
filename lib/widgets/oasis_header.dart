import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Quiet oasis at the bottom of the sign-in and splash screens. The sky is the
/// page color, so the scene has no top edge.
class OasisScene extends StatelessWidget {
  const OasisScene({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: const CustomPaint(painter: _ScenePainter()),
  );
}

class _ScenePainter extends CustomPainter {
  const _ScenePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.clipRect(Offset.zero & size);

    Paint fade(Color top, Color bottom, double from, double to) => Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [top, bottom],
      ).createShader(Rect.fromLTRB(0, h * from, w, h * to));

    Path hill(double left, Offset c1, Offset c2, double right) => Path()
      ..moveTo(0, h * left)
      ..cubicTo(w * c1.dx, h * c1.dy, w * c2.dx, h * c2.dy, w, h * right)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    final sun = Offset(w * 0.3, h * 0.36);
    canvas.drawCircle(
      sun,
      h * 0.17,
      fade(const Color(0xFFF3DDB4), const Color(0xFFF6EBD6), 0.19, 0.53),
    );

    canvas.drawPath(
      hill(0.5, const Offset(0.3, 0.28), const Offset(0.55, 0.72), 0.42),
      fade(const Color(0xFFEBDCC1), const Color(0xFFE2CDA8), 0.36, 0.7),
    );
    // Sized from the height, so the palms keep their shape on wide screens.
    _paintPalm(canvas, Offset(w - h * 0.36, h * 0.64), h * 0.42, -0.12);
    _paintPalm(canvas, Offset(w - h * 0.58, h * 0.69), h * 0.27, -0.2);
    canvas.drawPath(
      hill(0.74, const Offset(0.35, 0.8), const Offset(0.65, 0.52), 0.58),
      fade(AppColors.sand, const Color(0xFFC79F6C), 0.56, 0.86),
    );
    canvas.drawPath(
      hill(0.76, const Offset(0.3, 0.7), const Offset(0.6, 0.94), 0.8),
      fade(AppColors.waterLight, AppColors.water, 0.74, 1),
    );
  }

  @override
  bool shouldRepaint(covariant _ScenePainter oldDelegate) => false;
}

/// Palm with its trunk at [base]. [lean] moves the top sideways, as a share of
/// [height].
void _paintPalm(Canvas canvas, Offset base, double height, double lean) {
  final paint = Paint()..color = AppColors.earthDeep;
  final top = base + Offset(height * lean, -height);
  final half = height * 0.045;
  final bend = Offset(base.dx + height * lean * 0.15, base.dy - height * 0.55);
  canvas.drawPath(
    Path()
      ..moveTo(base.dx - half, base.dy)
      ..quadraticBezierTo(bend.dx - half, bend.dy, top.dx - half * 0.6, top.dy)
      ..lineTo(top.dx + half * 0.6, top.dy)
      ..quadraticBezierTo(bend.dx + half, bend.dy, base.dx + half, base.dy)
      ..close(),
    paint,
  );

  // Tips of the fronds around the crown, in shares of the height.
  for (final tip in const [
    Offset(-0.46, 0.16),
    Offset(-0.4, -0.1),
    Offset(-0.16, -0.28),
    Offset(0.18, -0.28),
    Offset(0.4, -0.08),
    Offset(0.44, 0.18),
  ]) {
    final end = top + tip * height;
    final middle = top + tip * (height * 0.5);
    canvas.drawPath(
      Path()
        ..moveTo(top.dx, top.dy)
        ..quadraticBezierTo(
          middle.dx,
          middle.dy - height * 0.22,
          end.dx,
          end.dy,
        )
        ..quadraticBezierTo(
          middle.dx,
          middle.dy - height * 0.02,
          top.dx,
          top.dy,
        )
        ..close(),
      paint,
    );
  }
}

/// The OASSIS wordmark.
class OasisLogo extends StatelessWidget {
  const OasisLogo({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'OASSIS',
    header: true,
    excludeSemantics: true,
    child: Image.asset(
      'assets/logo/oassis.webp',
      height: height,
      // Keeps its space while the image loads.
      width: height * _aspectRatio,
      filterQuality: FilterQuality.medium,
    ),
  );

  static const _aspectRatio = 900 / 217;
}
