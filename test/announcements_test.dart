import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/models/announcement.dart';
import 'package:oassis_app/screens/admin/announcements_screen.dart';
import 'package:oassis_app/screens/student_chat_screen.dart';
import 'package:oassis_app/screens/visitor_chat_screen.dart';
import 'package:oassis_app/services/announcement_service.dart';
import 'package:oassis_app/services/auth_service.dart';
import 'package:oassis_app/theme/app_theme.dart';

final _service = AnnouncementService.instance;

Future<Announcement> _add(String title, {int starts = -1, int ends = 1}) async {
  final now = DateTime.now();
  await _service.save(
    title: title,
    message: 'Message of $title',
    startsAt: now.add(Duration(hours: starts)),
    endsAt: now.add(Duration(hours: ends)),
  );
  return (await _service.getAll()).firstWhere((a) => a.title == title);
}

Future<void> _open(WidgetTester tester, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: screen));
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _fill(WidgetTester tester, String title, String message) async {
  await tester.tap(find.text('Add announcement'));
  await tester.pumpAndSettle();
  await tester.enterText(find.widgetWithText(TextFormField, 'Title'), title);
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Message'),
    message,
  );
  await tester.ensureVisible(find.text('Post announcement'));
  await tester.tap(find.text('Post announcement'));
  // The button spins behind the confirmation, so it never settles.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  tearDown(() async {
    for (final a in await _service.getAll()) {
      await _service.delete(a.id);
    }
  });

  testWidgets('an Admin posts an announcement, then ends it', (tester) async {
    await _open(tester, const AnnouncementsScreen());
    await _fill(tester, 'No classes', 'Classes are suspended today.');
    expect(find.text('Post announcement?'), findsOneWidget);
    expect(await _service.getAll(), isEmpty);
    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();

    expect(find.text('Active'), findsOneWidget);
    expect((await _service.getActive()).single.title, 'No classes');

    await tester.tap(find.text('End now'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'End now'));
    await tester.pumpAndSettle();
    expect(find.text('Ended'), findsOneWidget);
    expect(await _service.getActive(), isEmpty);
  });

  testWidgets('a blank title is refused', (tester) async {
    await _open(tester, const AnnouncementsScreen());
    await _fill(tester, '  ', 'Text');
    expect(find.text('Enter a title.'), findsOneWidget);
    expect(await _service.getAll(), isEmpty);
  });

  testWidgets('an end that is not later than the start is refused', (
    tester,
  ) async {
    await _add('Wrong dates', starts: 2, ends: 1);
    await _open(tester, const AnnouncementsScreen());
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('The end must be later than the start.'), findsOneWidget);
  });

  testWidgets('a scheduled announcement is deleted, not ended', (tester) async {
    await _add('Later', starts: 1, ends: 2);
    await _open(tester, const AnnouncementsScreen());
    expect(find.text('Scheduled'), findsOneWidget);
    expect(find.text('End now'), findsNothing);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No announcements yet.'), findsOneWidget);
  });

  for (final (name, chat) in [
    ('Visitor', const VisitorChatScreen()),
    ('Student', const StudentChatScreen()),
  ]) {
    testWidgets('$name chat shows only the active announcement', (
      tester,
    ) async {
      if (name == 'Student') {
        await AuthService.instance.signIn(
          email: 'student@mail.com',
          password: '123',
        );
        addTearDown(AuthService.instance.signOut);
      }
      await _add('Now');
      await _add('Later', starts: 1, ends: 2);
      await _open(tester, chat);
      expect(find.text('Now'), findsOneWidget);
      expect(find.text('Later'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }
}
