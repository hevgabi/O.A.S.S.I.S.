import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../widgets/oasis_header.dart';

import '../app_routes.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );

    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeIn);

    _scale = Tween<double>(
      begin: 0.85,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

    _controller.forward();

    Future.delayed(const Duration(milliseconds: 4000), () {
      if (!mounted) return;

      Navigator.of(context).pushReplacementNamed(AppRoutes.entry);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: FadeTransition(
                opacity: _fade,
                child: ScaleTransition(
                  scale: _scale,
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'OASSIS',
                        style: TextStyle(
                          fontSize: 56,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2,
                          color: AppColors.waterDeep,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Campus Companion',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 1.5,
                          color: AppColors.earth,
                        ),
                      ),
                      SizedBox(height: 30),
                      CircularProgressIndicator(
                        color: AppColors.water,
                        strokeWidth: 2.5,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const OasisHeader(height: 200, child: SizedBox.shrink()),
        ],
      ),
    );
  }
}
