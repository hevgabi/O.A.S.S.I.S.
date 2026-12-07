import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/screens/admin/unanswered_inquiries_screen.dart';
import 'package:oassis_app/screens/memory_screen.dart';
import 'package:oassis_app/services/admin_service.dart';
import 'package:oassis_app/services/auth_service.dart';
import 'package:oassis_app/services/knowledge_base_service.dart';
import 'package:oassis_app/services/profile_service.dart';

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('A Student sees, turns off and deletes the memories', (
    tester,
  ) async {
    addTearDown(AuthService.instance.signOut);
    await AuthService.instance.signIn(
      email: 'student@mail.com',
      password: '123',
    );
    await tester.pumpWidget(const MaterialApp(home: MemoryScreen()));
    await tester.pumpAndSettle();
    expect(find.text('2nd year BSIT student'), findsOneWidget);

    await _tap(tester, find.byType(Switch));
    expect((await ProfileService.instance.getMemory()).isOn, isFalse);
    expect(find.text('2nd year BSIT student'), findsOneWidget);

    await _tap(tester, find.byTooltip('Delete "2nd year BSIT student"'));
    expect(find.text('2nd year BSIT student'), findsNothing);
    expect(find.text('Likes short answers'), findsOneWidget);
    // One is left, so there is no "Delete all".
    expect(find.text('Delete all'), findsNothing);
    await _tap(tester, find.byTooltip('Delete "Likes short answers"'));
    expect(find.textContaining('Nothing here yet'), findsOneWidget);
  });

  testWidgets(
    'A topic enters the Knowledge Base only when the Admin writes it',
    (tester) async {
      const title = 'School uniform rules';
      Future<int> entries() async =>
          (await KnowledgeBaseService.instance.getEntries())
              .where((entry) => entry.title == title)
              .length;
      final answerIt = find.descendant(
        of: find.widgetWithText(Card, title),
        matching: find.text('Answer it'),
      );

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: UnansweredInquiriesScreen())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Suggested topics'), findsOneWidget);
      expect(find.text('Asked 2 times'), findsOneWidget);
      expect(await entries(), 0);

      await _tap(tester, answerIt);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(await entries(), 0);

      await _tap(tester, answerIt);
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'PE uniform is allowed on PE days.',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Suggested topics'), findsNothing);
      expect(await AdminService.instance.getTopics(), isEmpty);
      expect(await entries(), 1);
    },
  );
}
