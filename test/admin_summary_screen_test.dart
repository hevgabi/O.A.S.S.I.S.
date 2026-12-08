import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/screens/admin/summary_screen.dart';

void main() {
  testWidgets('summary shows campus totals, topics, and feedback', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AdminSummaryScreen(
          loadSummary: (range) async {
            expect(range, SummaryRange.last7Days);
            return const AdminSummaryData(
              campusQuestions: 24,
              unansweredQuestions: 3,
              helpfulRatings: 17,
              notHelpfulRatings: 2,
              topics: [AdminSummaryTopic(title: 'Enrollment', count: 11)],
              notHelpfulAnswers: [
                AdminSummaryFeedback(
                  question: 'When can I request Form 137?',
                  answer: 'Ask the Registrar for the current process.',
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Campus questions'), findsOneWidget);
    expect(find.text('24'), findsOneWidget);
    expect(find.text('Unanswered'), findsOneWidget);
    expect(find.text('Enrollment'), findsOneWidget);
    expect(find.text('17'), findsOneWidget);
    expect(find.text('When can I request Form 137?'), findsOneWidget);
    expect(
      find.text('Ask the Registrar for the current process.'),
      findsOneWidget,
    );
  });

  testWidgets('summary displays an empty state when there is no data', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AdminSummaryScreen(
          loadSummary: (_) async => const AdminSummaryData(
            campusQuestions: 0,
            unansweredQuestions: 0,
            helpfulRatings: 0,
            notHelpfulRatings: 0,
            topics: [],
            notHelpfulAnswers: [],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No data yet'), findsOneWidget);
  });
}
