import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/app_routes.dart';
import 'package:oassis_app/main.dart';
import 'package:oassis_app/services/auth_service.dart';

Future<void> _open(WidgetTester tester, String email, String route) async {
  addTearDown(AuthService.instance.signOut);
  await tester.pumpWidget(const MyApp());
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
  await AuthService.instance.signIn(email: email, password: '123');
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .pushNamedAndRemoveUntil(route, (_) => false);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Deleting a message also removes the reply', (tester) async {
    await _open(tester, 'student@mail.com', AppRoutes.studentChat);
    const question = 'Where is the admissions office, please?';
    await tester.enterText(find.byType(TextField), question);
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.text(question), findsOneWidget);
    final bubbles = find.byTooltip('Message options');
    final before = tester.widgetList(bubbles).length;

    await tester.ensureVisible(bubbles.last);
    await tester.pumpAndSettle();
    await tester.tap(bubbles.last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete message'));
    await tester.pumpAndSettle();
    expect(find.text('Delete message?'), findsOneWidget);
    expect(find.textContaining('admin logs'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text(question), findsNothing);
    expect(find.textContaining('archived'), findsNothing);
    // No reply is missing, so the chat does not offer to ask again.
    expect(find.text('Ask OASSIS again'), findsNothing);
    expect(before, greaterThan(0));
  });

  testWidgets('Admin finds a log and reads its conversation', (tester) async {
    await _open(tester, 'admin@mail.com', AppRoutes.interactionLogs);
    expect(find.text('Enrollment requirements'), findsOneWidget);
    expect(find.text('Visitor · anonymous'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '02000123456');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Enrollment requirements'), findsOneWidget);
    expect(find.text('Visitor · anonymous'), findsNothing);

    await tester.tap(find.text('Enrollment requirements'));
    await tester.pumpAndSettle();
    expect(find.text('What documents do I need to enroll?'), findsOneWidget);
    expect(find.text('OASSIS · No answer yet'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilterChip, 'Visitors'));
    await tester.pumpAndSettle();
    expect(find.text('No log matches this search.'), findsOneWidget);

    // A tab keeps its state, so coming back does not start over.
    await tester.tap(find.text('Knowledge'));
    await tester.pump();
    expect(find.text('Add entry'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Logs'));
    await tester.pump();
    expect(find.text('02000123456'), findsOneWidget);
    await tester.pumpAndSettle();
  });
}
