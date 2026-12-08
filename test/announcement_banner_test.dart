import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/models/announcement.dart';
import 'package:oassis_app/theme/app_theme.dart';
import 'package:oassis_app/widgets/announcement_banner.dart';

final DateTime _now = DateTime(2026, 12, 10, 12);

Announcement _announcement(
  String id,
  String message, {
  String title = 'Title',
  Duration starts = const Duration(hours: -1),
  Duration ends = const Duration(hours: 1),
}) => Announcement(
  id: id,
  title: title,
  message: message,
  startsAt: _now.add(starts),
  endsAt: _now.add(ends),
);

Future<void> _pump(
  WidgetTester tester,
  Future<List<Announcement>> Function() load,
) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Column(
          children: [AnnouncementBanner(load: load, now: () => _now)],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('activeAnnouncements', () {
    test('keeps only active ones, newest first', () {
      final older = _announcement(
        'a',
        'Older',
        starts: const Duration(days: -2),
      );
      final newer = _announcement(
        'b',
        'Newer',
        starts: const Duration(hours: -1),
      );
      final ended = _announcement(
        'c',
        'Ended',
        starts: const Duration(days: -3),
        ends: const Duration(days: -1),
      );
      final future = _announcement(
        'd',
        'Future',
        starts: const Duration(days: 1),
        ends: const Duration(days: 2),
      );

      final result = activeAnnouncements([older, ended, future, newer], _now);

      expect(result.map((a) => a.id), ['b', 'a']);
    });

    test('an announcement ends exactly at its end time', () {
      final a = _announcement('a', 'Hi', ends: Duration.zero);
      expect(a.isActiveAt(_now), isFalse);
    });
  });

  group('AnnouncementBanner', () {
    testWidgets('shows nothing when there is no announcement', (tester) async {
      await _pump(tester, () async => []);

      expect(find.byKey(const Key('announcement_banner')), findsNothing);
    });

    testWidgets('shows nothing for an ended or future announcement', (
      tester,
    ) async {
      await _pump(
        tester,
        () async => [
          _announcement('a', 'Ended', ends: const Duration(minutes: -1)),
          _announcement('b', 'Future', starts: const Duration(minutes: 1)),
        ],
      );

      expect(find.byKey(const Key('announcement_banner')), findsNothing);
    });

    testWidgets('a long announcement is cut in the banner, whole when opened', (
      tester,
    ) async {
      final long = List.filled(40, 'Classes are suspended tomorrow.').join(' ');
      await _pump(
        tester,
        () async => [_announcement('a', long, title: 'Notice')],
      );

      expect(find.byKey(const Key('announcement_banner')), findsOneWidget);
      expect(find.text('Notice'), findsOneWidget);

      await tester.tap(find.byKey(const Key('announcement_banner')));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(long),
        ),
        findsOneWidget,
      );
    });

    testWidgets('with several announcements, the newest shows first', (
      tester,
    ) async {
      await _pump(
        tester,
        () async => [
          _announcement('a', 'Older one', starts: const Duration(days: -2)),
          _announcement('b', 'Newer one'),
          _announcement('c', 'Middle one', starts: const Duration(hours: -5)),
        ],
      );

      expect(find.text('Newer one'), findsOneWidget);
      expect(find.text('Older one'), findsNothing);
      expect(find.text('+2 more'), findsOneWidget);

      await tester.tap(find.byKey(const Key('announcement_banner')));
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      for (final text in ['Newer one', 'Middle one', 'Older one']) {
        expect(
          find.descendant(of: dialog, matching: find.text(text)),
          findsOneWidget,
        );
      }
    });

    testWidgets('closing hides the banner until the chat is opened again', (
      tester,
    ) async {
      Future<List<Announcement>> load() async => [_announcement('a', 'Hello')];
      await _pump(tester, load);

      await tester.tap(find.byTooltip('Close announcement'));
      await tester.pump();
      expect(find.byKey(const Key('announcement_banner')), findsNothing);

      // Opening the chat again builds a new banner.
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, load);
      expect(find.byKey(const Key('announcement_banner')), findsOneWidget);
    });

    testWidgets('a failed load shows nothing and does not break the screen', (
      tester,
    ) async {
      await _pump(tester, () async => throw Exception('offline'));

      expect(find.byKey(const Key('announcement_banner')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
