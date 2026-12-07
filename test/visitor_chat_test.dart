import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/screens/visitor_chat_screen.dart';
import 'package:oassis_app/theme/app_theme.dart';

void main() {
  testWidgets('A visitor can tap a suggestion, then type a question', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const VisitorChatScreen()),
    );

    await tester.tap(find.text('Where is the admissions office?'));
    await tester.pump();
    expect(find.bySemanticsLabel('OASSIS is typing'), findsOneWidget);

    // Sending waits for the reply and keeps what the visitor typed.
    await tester.enterText(find.byType(TextField), 'Open ba kayo bukas?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Open ba kayo bukas?',
    );

    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('I can help you find it.'), findsOneWidget);
    expect(find.textContaining('Sample response'), findsOneWidget);

    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('Open ba kayo bukas?'), findsOneWidget);
    expect(find.text('I can help you find it.'), findsNWidgets(2));
  });
}
