import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/models/chat_message.dart';
import 'package:oassis_app/screens/entry_screen.dart';
import 'package:oassis_app/screens/student_chat_screen.dart';
import 'package:oassis_app/screens/visitor_chat_screen.dart';
import 'package:oassis_app/services/auth_service.dart';
import 'package:oassis_app/services/fox_setting.dart';
import 'package:oassis_app/theme/app_theme.dart';
import 'package:oassis_app/widgets/fox.dart';
import 'package:oassis_app/widgets/fox_stage.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _frame(WidgetTester tester) {
  final image = tester.widget<Image>(
    find.descendant(of: find.byType(Fox), matching: find.byType(Image)),
  );
  return (image.image as AssetImage).assetName.split('/').last;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FoxSetting.isOn.value = true;
  });

  testWidgets('The fox plays a mood once, then goes back to base', (
    tester,
  ) async {
    var done = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Fox(size: 100, mood: FoxMood.wave, onMoodDone: () => done++),
      ),
    );
    expect(_frame(tester), 'wave_02.webp');
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done, 1);
    expect(_frame(tester), 'base.webp');
  });

  testWidgets('The fox keeps its ears down for a sad message', (tester) async {
    expect(ReplyMood.parse('concerned'), ReplyMood.concerned);
    expect(ReplyMood.parse(null), ReplyMood.neutral);
    await tester.pumpWidget(
      MaterialApp(
        home: Fox(size: 100, mood: FoxMood.forReply(ReplyMood.concerned)),
      ),
    );
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_frame(tester), startsWith('sorry_0'));

    // It does not wave at someone who is sad.
    await tester.tap(find.byType(Fox));
    await tester.pump();
    expect(_frame(tester), startsWith('sorry_0'));
  });

  testWidgets('The fox waves for good news, then rests', (tester) async {
    var isDone = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Fox(
          size: 100,
          mood: FoxMood.forReply(ReplyMood.happy),
          onMoodDone: () => isDone = true,
        ),
      ),
    );
    final seen = <String>{};
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      seen.add(_frame(tester));
    }
    expect(seen.any((frame) => frame.startsWith('talk')), isTrue);
    expect(seen.any((frame) => frame.startsWith('wave_0')), isTrue);
    expect(isDone, isTrue);
  });

  testWidgets('The fox stays still with reduced motion', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Fox(size: 100, mood: FoxMood.think),
        ),
      ),
    );
    expect(_frame(tester), 'think_05.webp');
    await tester.pump(const Duration(seconds: 5));
    expect(_frame(tester), 'think_05.webp');
  });

  testWidgets('The fox closes its eyes at the password field', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const EntryScreen()),
    );
    await tester.tap(find.byType(TextField).last);
    await tester.pump();
    expect(tester.widget<Fox>(find.byType(Fox)).mood, FoxMood.eyesClosed);
  });

  testWidgets('The chat fox can be turned off and the choice is saved', (
    tester,
  ) async {
    // A narrow phone, to catch a header that does not fit.
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const VisitorChatScreen()),
    );
    await tester.tap(find.text('Where is the admissions office?'));
    await tester.pump();
    expect(tester.widget<FoxStage>(find.byType(FoxStage)).isThinking, isTrue);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.byType(FoxStage), findsOneWidget);
    expect(find.text('I can help you find it.'), findsOneWidget);

    await tester.tap(find.text('On'));
    await tester.pumpAndSettle();
    expect(find.byType(Fox), findsNothing);
    expect(find.text('I can help you find it.'), findsOneWidget);

    FoxSetting.isOn.value = true;
    await FoxSetting.load();
    expect(FoxSetting.isOn.value, isFalse);
  });

  testWidgets('A long Student chat opens with the whole fox in view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(AuthService.instance.signOut);
    await AuthService.instance.signIn(
      email: 'student@mail.com',
      password: '123',
    );
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const StudentChatScreen()),
    );
    await tester.pumpAndSettle();
    void expectWholeFox() => expect(
      tester.getBottomLeft(find.byType(Fox)).dy,
      lessThanOrEqualTo(tester.getBottomLeft(find.byType(ListView)).dy),
    );
    expectWholeFox();

    // The keyboard opens.
    tester.view.viewInsets = const FakeViewPadding(bottom: 330);
    await tester.pumpAndSettle();
    expectWholeFox();

    await tester.tap(
      find.descendant(
        of: find.byType(FoxStage),
        matching: find.byIcon(Icons.thumb_up_alt_outlined),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<Fox>(find.byType(Fox)).mood, FoxMood.wave);

    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(find.byType(Fox), findsOneWidget);
    expectWholeFox();
  });
}
