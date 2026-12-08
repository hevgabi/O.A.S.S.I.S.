import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/app_routes.dart';
import 'package:oassis_app/main.dart';
import 'package:oassis_app/models/conversation.dart';
import 'package:oassis_app/models/response_feedback.dart';
import 'package:oassis_app/services/auth_service.dart';
import 'package:oassis_app/services/chat_service.dart';

class _EmptyChatService implements ChatService {
  final sent = <Invocation>[];

  @override
  Future<Conversation> getOrCreateStudentConversation({
    required String studentId,
  }) => DemoChatService.instance.getOrCreateStudentConversation(
    studentId: studentId,
  );

  @override
  Future<MessagePage> fetchMessages({
    required String conversationId,
    String? beforeCursor,
    int pageSize = 30,
  }) async => const MessagePage(messages: [], nextOlderCursor: null);

  @override
  Future<Map<String, ResponseRating>> fetchRatings(
    List<String> responseIds,
  ) async => {};

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #sendStudentMessage) sent.add(invocation);
    throw StateError('Not available in this test');
  }
}

void main() {
  testWidgets('A new student can start with a suggestion', (tester) async {
    final service = _EmptyChatService();
    StudentChatServices.configure(service);
    addTearDown(() => StudentChatServices.configure(DemoChatService.instance));
    addTearDown(AuthService.instance.signOut);

    await tester.pumpWidget(const MyApp());
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await AuthService.instance.signIn(
      email: 'student@mail.com',
      password: '123',
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushNamedAndRemoveUntil(AppRoutes.studentChat, (_) => false);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Where is the admissions office?'));
    await tester.pumpAndSettle();

    expect(service.sent, hasLength(1));
    expect(
      service.sent.single.namedArguments.values,
      contains('Where is the admissions office?'),
    );
  });
}
