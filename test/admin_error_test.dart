import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/screens/admin/knowledge_entry_editor.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('A failed save keeps the form and hides the raw error', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Object? failure = const PostgrestException(
      message: 'permission denied for table knowledge_entries',
      code: '42501',
    );
    bool? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => saved = await KnowledgeEntryEditor.open(
              context,
              onSave: (_) async {
                if (failure != null) throw failure;
              },
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Library hours');
    await tester.enterText(find.byType(TextFormField).at(1), 'Long answer');

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Could not save the entry. '
        'Your session no longer has access. Sign in again.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('permission denied'), findsNothing);
    expect(find.text('Long answer'), findsOneWidget);
    expect(saved, isNull);

    failure = null;
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved, isTrue);
  });
}
