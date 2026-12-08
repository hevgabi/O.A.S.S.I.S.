import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../widgets/fox.dart';
import '../widgets/oasis_header.dart';

import '../app_routes.dart';
import '../services/auth_service.dart';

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
  FoxMood _foxMood = FoxMood.idle;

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

    // Waves once the fade-in is over, so the whole wave is visible.
    _controller.forward().then((_) {
      if (mounted) setState(() => _foxMood = FoxMood.wave);
    });

    _openInitialScreen();
  }

  /// Supabase restores its session from local storage on app start. Check it
  /// before choosing the first screen, so a reload does not send a signed-in
  /// Student back to the login page.
  Future<void> _openInitialScreen() async {
    await Future<void>.delayed(const Duration(milliseconds: 4000));
    final restored = await AuthService.instance.refreshSession();
    if (!mounted) return;
    final route = restored
        ? AuthService.instance.isAdmin
              ? AppRoutes.knowledgeBase
              : AppRoutes.studentChat
        : AppRoutes.entry;
    Navigator.of(context).pushReplacementNamed(route);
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
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Fox(
                        size: 180,
                        mood: _foxMood,
                        onMoodDone: () =>
                            setState(() => _foxMood = FoxMood.idle),
                      ),
                      const SizedBox(height: 16),
                      const OasisLogo(height: 56),
                      const SizedBox(height: 8),
                      const Text(
                        'Campus Companion',
                        style: TextStyle(
                          fontSize: 16,
                          color: AppColors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const OasisScene(height: 220),
        ],
      ),
    );
  }
}
