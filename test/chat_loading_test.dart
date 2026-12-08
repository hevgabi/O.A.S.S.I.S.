import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/models/conversation.dart';
import 'package:oassis_app/models/response_feedback.dart';
import 'package:oassis_app/screens/student_chat_screen.dart';
import 'package:oassis_app/services/auth_service.dart';
import 'package:oassis_app/services/chat_service.dart';

/// Counts the requests the chat makes.
class _CountingChat implements ChatService {
  final _demo = DemoChatService.instance;
  int pages = 0;
  int ratingCalls = 0;

  @override
  Future<Conversation> getOrCreateStudentConversation({
    required String studentId,
  }) => _demo.getOrCreateStudentConversation(studentId: studentId);

  @override
  Future<MessagePage> fetchMessages({
    required String conversationId,
    String? beforeCursor,
    int pageSize = 30,
  }) {
    pages++;
    return _demo.fetchMessages(
      conversationId: conversationId,
      beforeCursor: beforeCursor,
      pageSize: pageSize,
    );
  }

  @override
  Future<Map<String, ResponseRating>> fetchRatings(List<String> responseIds) {
    ratingCalls++;
    return _demo.fetchRatings(responseIds);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'a long chat loads only the latest page until the user scrolls up',
    (tester) async {
      await AuthService.instance.signIn(
        email: 'student@mail.com',
        password: '123',
      );
      final chat = _CountingChat();
      StudentChatServices.configure(chat);
      addTearDown(
        () => StudentChatServices.configure(DemoChatService.instance),
      );
      await tester.pumpWidget(const MaterialApp(home: StudentChatScreen()));

      for (var i = 0; i < 400; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(chat.pages, 1);
      expect(chat.ratingCalls, 1);

      await tester.drag(find.byType(ListView), const Offset(0, 5000));
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(chat.pages, 2);
      expect(chat.ratingCalls, 2);
    },
  );
}
