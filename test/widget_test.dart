import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:oassis_app/app_routes.dart';
import 'package:oassis_app/main.dart';
import 'package:oassis_app/models/app_user.dart';
import 'package:oassis_app/models/response_feedback.dart';
import 'package:oassis_app/services/admin_service.dart';
import 'package:oassis_app/services/auth_service.dart';
import 'package:oassis_app/services/chat_service.dart';

class _FakeAuthBackend implements AuthBackend {
  const _FakeAuthBackend(this.result);

  final AuthResult result;

  @override
  Future<AppUser?> refreshSession() async => null;

  @override
  Future<void> signOut() async {}

  @override
  Future<AuthFailure?> changePassword({
    required String email,
    required String currentPassword,
    required String newPassword,
  }) async => null;

  @override
  Future<AuthResult> activateStudent({
    required String email,
    required String activationCode,
    required String password,
  }) async => result;

  @override
  Future<AuthResult> signIn({
    required String email,
    required String password,
  }) async => result;
}

Future<void> _pumpPastSplash(WidgetTester tester) async {
  await tester.pumpWidget(const MyApp());
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Open navigation menu'));
  await tester.pumpAndSettle();
}

void main() {
  test(
    'demo Student activation and persistent chat flow works locally',
    () async {
      AuthService.instance.signOut();

      final provisioned = await AuthService.instance.signIn(
        email: 'provisioned@mail.com',
        password: 'anything',
      );
      expect(provisioned.failure, AuthFailure.accountNotActivated);

      final activated = await AuthService.instance.activateStudent(
        email: 'provisioned@mail.com',
        activationCode: 'OASSIS-123',
        password: 'new-password',
      );
      expect(activated.isSuccess, isTrue);
      expect(AuthService.instance.isStudent, isTrue);

      final chat = DemoChatService.instance;
      final conversation = await chat.getOrCreateStudentConversation(
        studentId: activated.user!.id,
      );
      final newestPage = await chat.fetchMessages(
        conversationId: conversation.id,
        pageSize: 30,
      );
      expect(newestPage.messages, hasLength(30));
      expect(newestPage.hasOlderMessages, isTrue);

      final olderPage = await chat.fetchMessages(
        conversationId: conversation.id,
        beforeCursor: newestPage.nextOlderCursor,
      );
      expect(
        olderPage.messages
            .map((message) => message.id)
            .toSet()
            .intersection(
              newestPage.messages.map((message) => message.id).toSet(),
            ),
        isEmpty,
      );

      final sent = await chat.sendStudentMessage(
        conversationId: conversation.id,
        content: 'Where is the admissions office?',
      );
      expect(sent, hasLength(2));
      expect(sent.last.isOassisResponse, isTrue);

      final edited = await chat.editStudentMessage(
        messageId: sent.first.id,
        content: 'Where is the admissions office today?',
      );
      expect(edited.editedAt, isNotNull);

      final feedback = await chat.upsertResponseFeedback(
        responseMessageId: sent.last.id,
        rating: ResponseRating.up,
      );
      expect(feedback.rating, ResponseRating.up);
      expect(
        (await chat.fetchResponseFeedback(
          responseMessageId: sent.last.id,
        ))?.rating,
        ResponseRating.up,
      );

      await chat.archiveStudentMessage(messageId: edited.id);
      final afterDelete = await chat.fetchMessages(
        conversationId: conversation.id,
      );
      expect(
        afterDelete.messages.map((message) => message.id),
        isNot(anyOf(contains(sent.first.id), contains(sent.last.id))),
      );
      AuthService.instance.signOut();
    },
  );

  test('a demo Admin code activates a new Student once', () async {
    AuthService.instance.signOut();
    final issued = await AdminService.instance.issueActivationCode(
      ' Code@Mail.com ',
    );
    expect(issued.email, 'code@mail.com');
    expect(issued.code, matches(RegExp(r'^[A-Z2-9]{4}-[A-Z2-9]{4}$')));

    final wrong = await AuthService.instance.activateStudent(
      email: 'code@mail.com',
      activationCode: 'AAAA-AAAA',
      password: 'new-password',
    );
    expect(wrong.failure, AuthFailure.invalidActivationCode);

    final activated = await AuthService.instance.activateStudent(
      email: 'code@mail.com',
      activationCode: issued.code.toLowerCase(),
      password: 'new-password',
    );
    expect(activated.isSuccess, isTrue);

    final reused = await AuthService.instance.activateStudent(
      email: 'code@mail.com',
      activationCode: issued.code,
      password: 'other-password',
    );
    expect(reused.failure, AuthFailure.invalidActivationCode);
    AuthService.instance.signOut();
  });

  test(
    'provisioned Students are directed to activation before sign-in',
    () async {
      final service = AuthService(
        backend: _FakeAuthBackend(
          const AuthResult.success(
            AppUser(
              id: 'student-1',
              email: 'student@example.com',
              role: AppUserRole.student,
              status: AccountStatus.provisioned,
            ),
          ),
        ),
      );

      final result = await service.signIn(
        email: 'student@example.com',
        password: 'password',
      );

      expect(result.failure, AuthFailure.accountNotActivated);
      expect(service.isSignedIn, isFalse);
    },
  );

  testWidgets('Signed-out users cannot open Student Chat', (
    WidgetTester tester,
  ) async {
    AuthService.instance.signOut();
    await tester.pumpWidget(const MyApp());
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.studentChat);
    await tester.pumpAndSettle();

    expect(find.text('Your campus companion'), findsOneWidget);
    expect(find.text('Student'), findsNothing);
  });

  testWidgets('Student login opens Student Chat and cannot open admin routes', (
    WidgetTester tester,
  ) async {
    AuthService.instance.signOut();
    await _pumpPastSplash(tester);

    await tester.enterText(find.byType(TextField).at(0), 'student@mail.com');
    await tester.enterText(find.byType(TextField).at(1), '123');
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Student'), findsOneWidget);
    expect(find.text('OASSIS'), findsWidgets);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byTooltip('Send'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'noreply question');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Ask OASSIS again'), findsOneWidget);
    await tester.tap(find.text('Ask OASSIS again'));
    await tester.pumpAndSettle();
    expect(find.text('Ask OASSIS again'), findsNothing);
    await tester.pump(const Duration(seconds: 5));

    Navigator.of(
      tester.element(find.text('Student')),
    ).pushNamed(AppRoutes.knowledgeBase);
    await tester.pumpAndSettle();

    expect(find.text('Student'), findsOneWidget);
    expect(find.text('Knowledge Base'), findsNothing);

    expect(find.text('Log out'), findsNothing);
    await _openMenu(tester);
    expect(find.text('student@mail.com'), findsOneWidget);
    await tester.tap(find.text('Change password'));
    await tester.pumpAndSettle();
    expect(find.text('Current password'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await _openMenu(tester);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Jo');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();
    expect(find.text('Profile saved.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Jo'), findsOneWidget);

    await _openMenu(tester);
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();

    expect(find.text('Your campus companion'), findsOneWidget);
  });

  testWidgets('A new Student can skip profile setup after activation', (
    WidgetTester tester,
  ) async {
    AuthService.instance.signOut();
    final issued = await AdminService.instance.issueActivationCode(
      'setup@mail.com',
    );
    await _pumpPastSplash(tester);
    final activate = find.text('New student? Activate account');
    await tester.ensureVisible(activate);
    await tester.pumpAndSettle();
    await tester.tap(activate);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'setup@mail.com');
    await tester.enterText(find.byType(TextField).at(1), issued.code);
    await tester.enterText(find.byType(TextField).at(2), 'new-password');
    await tester.ensureVisible(find.text('Activate account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activate account'));
    await tester.pumpAndSettle();

    expect(find.text('Set up your profile'), findsOneWidget);
    expect(find.text('Log out'), findsNothing);
    await tester.ensureVisible(find.text('Skip for now'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip for now'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Send'), findsOneWidget);
    AuthService.instance.signOut();
  });

  test('a Student changes the password, then resets a forgotten one', () async {
    final auth = AuthService.instance;
    Future<AuthFailure?> signIn(String password) async => (await auth.signIn(
      email: 'reset@mail.com',
      password: password,
    )).failure;
    final first = await AdminService.instance.issueActivationCode(
      'reset@mail.com',
    );
    await auth.activateStudent(
      email: 'reset@mail.com',
      activationCode: first.code,
      password: 'password-1',
    );
    expect(
      await auth.changePassword(
        currentPassword: 'wrong',
        newPassword: 'password-2',
      ),
      AuthFailure.invalidCredentials,
    );
    expect(
      await auth.changePassword(
        currentPassword: 'password-1',
        newPassword: 'password-2',
      ),
      isNull,
    );
    expect(await signIn('password-1'), AuthFailure.invalidCredentials);

    final reset = await AdminService.instance.issueActivationCode(
      'reset@mail.com',
      reset: true,
    );
    final result = await auth.activateStudent(
      email: 'reset@mail.com',
      activationCode: reset.code,
      password: 'password-3',
    );
    expect(result.isSuccess, isTrue);
    expect(await signIn('password-3'), isNull);
    auth.signOut();
  });

  testWidgets('A new Student can open activation from the login screen', (
    WidgetTester tester,
  ) async {
    AuthService.instance.signOut();
    await _pumpPastSplash(tester);

    await tester.enterText(find.byType(TextField).at(0), 'new@mail.com');
    final activate = find.text('New student? Activate account');
    await tester.ensureVisible(activate);
    await tester.pumpAndSettle();
    await tester.tap(activate);
    await tester.pumpAndSettle();
    expect(find.text('Activate Student Account'), findsOneWidget);
    expect(find.text('Activation code'), findsOneWidget);
    expect(find.text('new@mail.com'), findsOneWidget);
  });

  testWidgets('Admin login opens the Knowledge Base', (
    WidgetTester tester,
  ) async {
    AuthService.instance.signOut();
    await _pumpPastSplash(tester);

    await tester.enterText(find.byType(TextField).at(0), 'admin@mail.com');
    await tester.enterText(find.byType(TextField).at(1), '123');
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Add entry'), findsOneWidget);

    for (final tab in ['Unanswered', 'Logs', 'Students', 'Knowledge']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      expect(find.text('Log out'), findsNothing);
      for (final page in ['Official files', 'Import students']) {
        await _openMenu(tester);
        await tester.tap(find.textContaining(page));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(AppBar, page), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    }

    await _openMenu(tester);
    expect(find.text('admin@mail.com'), findsOneWidget);
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();

    expect(find.text('Your campus companion'), findsOneWidget);
  });

  testWidgets('Visitor cannot open an Admin route directly', (
    WidgetTester tester,
  ) async {
    AuthService.instance.signOut();
    await _pumpPastSplash(tester);

    Navigator.of(
      tester.element(find.text('Your campus companion')),
    ).pushNamed(AppRoutes.interactionLogs);
    await tester.pumpAndSettle();

    expect(find.text('Your campus companion'), findsOneWidget);
    expect(find.text('Interaction Logs'), findsNothing);
  });

  testWidgets('Admin can create, edit, publish, and delete an entry', (
    WidgetTester tester,
  ) async {
    // Tall enough for the full-screen editor without scrolling.
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AuthService.instance.signOut();
    await _pumpPastSplash(tester);

    await tester.enterText(find.byType(TextField).at(0), 'admin@mail.com');
    await tester.enterText(find.byType(TextField).at(1), '123');
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add entry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a title.'), findsOneWidget);
    expect(find.text('Enter the entry content.'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'Test entry');
    await tester.enterText(find.byType(TextFormField).at(1), 'Test guidance');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Test entry'), findsOneWidget);
    expect(find.text('Draft'), findsWidgets);

    final testEntryEdit = find.descendant(
      of: find.ancestor(
        of: find.text('Test entry'),
        matching: find.byType(Card),
      ),
      matching: find.text('Edit'),
    );
    await tester.ensureVisible(testEntryEdit);
    await tester.pumpAndSettle();
    await tester.tap(testEntryEdit);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Revised entry');
    final publishedChip = find.widgetWithText(ChoiceChip, 'Published');
    await tester.tap(publishedChip);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Publish this entry?'), findsOneWidget);
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(find.text('Revised entry'), findsOneWidget);

    final revisedEntryCard = find.ancestor(
      of: find.text('Revised entry'),
      matching: find.byType(Card),
    );
    final deleteRevisedEntry = find.descendant(
      of: revisedEntryCard,
      matching: find.text('Delete'),
    );
    await tester.ensureVisible(deleteRevisedEntry);
    await tester.pumpAndSettle();
    await tester.tap(deleteRevisedEntry);
    await tester.pumpAndSettle();
    expect(
      find.text(
        '“Revised entry” will be permanently removed from the knowledge base.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(find.text('Revised entry'), findsNothing);

    await tester.tap(find.text('Unanswered').last);
    await tester.pumpAndSettle();
    expect(
      find.text('Can I enroll if my Form 137 is still being processed?'),
      findsOneWidget,
    );
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Delete'), findsNothing);

    final answerIt = find.descendant(
      of: find.widgetWithText(
        Card,
        'Can I enroll if my Form 137 is still being processed?',
      ),
      matching: find.text('Answer it'),
    );
    await tester.ensureVisible(answerIt);
    await tester.pumpAndSettle();
    await tester.tap(answerIt);
    await tester.pumpAndSettle();
    expect(find.text('New entry'), findsOneWidget);
    expect(
      find.widgetWithText(
        TextFormField,
        'Can I enroll if my Form 137 is still being processed?',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('New entry'), findsNothing);

    await tester.tap(find.text('Logs').last);
    await tester.pumpAndSettle();
    expect(find.text('Enrollment requirements'), findsOneWidget);
    expect(find.textContaining('Visitor · anonymous'), findsOneWidget);
    expect(find.text('Contact:'), findsNothing);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Delete'), findsNothing);

    await tester.tap(find.text('Students').last);
    await tester.pumpAndSettle();
    expect(find.text('provisioned@mail.com'), findsOneWidget);
    Future<void> add(String studentId, String email) async {
      await tester.enterText(find.byType(TextField).at(0), studentId);
      await tester.enterText(find.byType(TextField).at(1), email);
      await tester.tap(find.text('Generate code'));
      await tester.pumpAndSettle();
    }

    await add('', 'widget@mail.com');
    expect(find.text('Enter the student ID and email.'), findsOneWidget);
    await add('0200-1', 'student@mail.com');
    expect(find.text('Student ID saved.'), findsOneWidget);
    await add('0200-1', 'student@mail.com');
    expect(
      find.text('This student already has an active account.'),
      findsOneWidget,
    );
    await add('0200-2', 'widget@mail.com');
    expect(find.text('Activation code'), findsOneWidget);
    expect(find.text('For widget@mail.com'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('widget@mail.com'), findsOneWidget);
  });
}
