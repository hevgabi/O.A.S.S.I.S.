import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_routes.dart';
import 'screens/admin/admin_screen.dart';
import 'screens/activate_account_screen.dart';
import 'screens/entry_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/student_chat_screen.dart';
import 'screens/visitor_chat_screen.dart';
import 'services/admin_service.dart';
import 'services/announcement_service.dart';
import 'services/auth_service.dart';
import 'services/chat_service.dart';
import 'services/fox_setting.dart';
import 'services/knowledge_base_service.dart';
import 'services/profile_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabasePublishableKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  if (supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty) {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabasePublishableKey,
      authOptions: const FlutterAuthClientOptions(
        persistSession: true,
        autoRefreshToken: true,
      ),
    );
    AuthService.instance.configureBackend(
      SupabaseAuthBackend(Supabase.instance.client),
    );
    StudentChatServices.configure(
      SupabaseChatService(Supabase.instance.client),
    );
    KnowledgeBaseService.instance.configure(Supabase.instance.client);
    VisitorReplyService.instance.configure(Supabase.instance.client);
    AdminService.instance.configure(Supabase.instance.client);
    AnnouncementService.instance.configure(Supabase.instance.client);
    ProfileService.instance.configure(Supabase.instance.client);
    await restoreSession();
  }

  await FoxSetting.load();
  runApp(const MyApp());
}

/// Must finish before the first route is chosen: a web reload opens the route in
/// the address directly and skips the splash. A slow connection does not block
/// the app for more than 5 seconds.
Future<void> restoreSession() => AuthService.instance.refreshSession().timeout(
  const Duration(seconds: 5),
  onTimeout: () => false,
);

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OASSIS',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      initialRoute: AppRoutes.splash,
      onGenerateRoute: _onGenerateRoute,
      onGenerateInitialRoutes: _onGenerateInitialRoutes,
    );
  }

  /// The default puts sign-in under every route, even for a signed-in user. Only
  /// the signed-out screens need it there for their Back button. Profile has no
  /// chat to go back to after a reload, so the chat opens instead.
  List<Route<dynamic>> _onGenerateInitialRoutes(String route) {
    final names = switch (route) {
      AppRoutes.profile => [AppRoutes.studentChat],
      AppRoutes.activateAccount ||
      AppRoutes.visitorChat => [AppRoutes.entry, route],
      _ => [route],
    };
    return [
      for (final name in names) _onGenerateRoute(RouteSettings(name: name)),
    ];
  }

  Route<dynamic> _onGenerateRoute(RouteSettings settings) {
    final routeName = settings.name ?? AppRoutes.entry;

    if (_isAdminRoute(routeName) && !AuthService.instance.isAdmin) {
      final fallback = AuthService.instance.isStudent
          ? const StudentChatScreen()
          : const EntryScreen();
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => fallback,
      );
    }

    if (_isStudentRoute(routeName) && !AuthService.instance.isStudent) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => const EntryScreen(),
      );
    }

    final page = switch (routeName) {
      AppRoutes.splash => const SplashScreen(),
      AppRoutes.entry => const EntryScreen(),
      AppRoutes.activateAccount => ActivateAccountScreen(
        initialEmail: settings.arguments as String?,
      ),
      AppRoutes.visitorChat => const VisitorChatScreen(),
      AppRoutes.studentChat => const StudentChatScreen(),
      AppRoutes.profile => const ProfileScreen(),
      AppRoutes.profileSetup => const ProfileScreen(isSetup: true),
      AppRoutes.knowledgeBase => const AdminScreen(),
      AppRoutes.unansweredInquiries => const AdminScreen(initialTab: 1),
      AppRoutes.interactionLogs => const AdminScreen(initialTab: 2),
      _ => const EntryScreen(),
    };

    return MaterialPageRoute<void>(settings: settings, builder: (_) => page);
  }

  bool _isAdminRoute(String routeName) => switch (routeName) {
    AppRoutes.knowledgeBase ||
    AppRoutes.unansweredInquiries ||
    AppRoutes.interactionLogs => true,
    _ => false,
  };
  bool _isStudentRoute(String routeName) => switch (routeName) {
    AppRoutes.studentChat ||
    AppRoutes.profile ||
    AppRoutes.profileSetup => true,
    _ => false,
  };
}
