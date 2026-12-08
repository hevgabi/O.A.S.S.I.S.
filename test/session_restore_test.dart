import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/app_routes.dart';
import 'package:oassis_app/main.dart';
import 'package:oassis_app/models/app_user.dart';
import 'package:oassis_app/screens/admin/admin_screen.dart';
import 'package:oassis_app/screens/entry_screen.dart';
import 'package:oassis_app/screens/student_chat_screen.dart';
import 'package:oassis_app/services/auth_service.dart';

class _SavedSession extends DemoAuthBackend {
  _SavedSession(this.role);

  final AppUserRole? role;

  @override
  Future<AppUser?> refreshSession() async => role == null
      ? null
      : AppUser(
          id: 'demo-user',
          email: 'user@mail.com',
          role: role!,
          status: AccountStatus.active,
        );
}

void main() {
  // On the web, a reload starts at the route in the address, not at the splash.
  Future<void> reloadAt(
    WidgetTester tester,
    String route,
    AppUserRole? role,
  ) async {
    tester.platformDispatcher.defaultRouteNameTestValue = route;
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    addTearDown(() => AuthService.instance.configureBackend(DemoAuthBackend()));
    AuthService.instance.configureBackend(_SavedSession(role));
    await restoreSession();
    await tester.pumpWidget(const MyApp());
    // Long enough for the splash to move on.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  for (final (route, role, screen) in [
    (AppRoutes.studentChat, AppUserRole.student, StudentChatScreen),
    (AppRoutes.profile, AppUserRole.student, StudentChatScreen),
    (AppRoutes.knowledgeBase, AppUserRole.admin, AdminScreen),
    ('/', AppUserRole.student, StudentChatScreen),
    ('/', AppUserRole.admin, AdminScreen),
    (AppRoutes.studentChat, null, EntryScreen),
    ('/', null, EntryScreen),
  ]) {
    testWidgets('reload at $route as ${role?.name} opens $screen', (
      tester,
    ) async {
      await reloadAt(tester, route, role);
      expect(find.byType(screen), findsOneWidget);
      // Back must not lead a signed-in user to the sign-in screen.
      expect(
        tester.state<NavigatorState>(find.byType(Navigator).first).canPop(),
        isFalse,
      );
      await close(tester);
    });
  }

  testWidgets('Back after a reload at activation opens sign-in', (
    tester,
  ) async {
    await reloadAt(tester, AppRoutes.activateAccount, null);
    expect(find.byType(EntryScreen), findsNothing);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(EntryScreen), findsOneWidget);
    await close(tester);
  });
}
